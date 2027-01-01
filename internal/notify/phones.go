package notify

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

// appleHosts are where messages go, by the environment of the build that a
// token belongs to.
var appleHosts = map[string]string{
	"sandbox":    "api.sandbox.push.apple.com",
	"production": "api.push.apple.com",
}

const (
	// appleTokenAge is how long a signed token is used. Apple refuses one after an
	// hour, and a new one within 20 minutes of the last.
	appleTokenAge = 40 * time.Minute
	// maxDeviceToken is in bytes. Apple's have 32 today, but it says not to rely on it.
	maxDeviceToken = 256
)

// Apple is what the server needs to send to the iPhone app.
type Apple struct {
	// Key signs for the team. ParseAppleKey reads it.
	Key           *ecdsa.PrivateKey
	KeyID, TeamID string
	// AppID is the app's bundle ID.
	AppID string
}

// ParseAppleKey reads a .p8 file from Apple. The error says nothing of its content.
func ParseAppleKey(file []byte) (*ecdsa.PrivateKey, error) {
	block, _ := pem.Decode(file)
	if block == nil {
		return nil, oops.Errorf("it isn't a .p8 key from Apple")
	}
	parsed, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	key, isECDSA := parsed.(*ecdsa.PrivateKey)
	if err != nil || !isECDSA || key.Curve != elliptic.P256() {
		return nil, oops.Errorf("it isn't a .p8 key from Apple")
	}
	return key, nil
}

// phones is the way to the iPhone app, by
// https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns.
type phones struct {
	db     *db.DB
	client *http.Client
	apple  Apple

	// mu guards the token that is in use, which both hosts take.
	mu     sync.Mutex
	signed string
	madeAt time.Time
}

func newPhones(database *db.DB, client *http.Client, apple Apple) *phones {
	return &phones{db: database, client: withoutRedirects(client), apple: apple}
}

func (p *phones) recipients(ctx context.Context) ([]recipient, error) {
	rows, err := p.db.ListAppDevices(ctx)
	recipients := make([]recipient, len(rows))
	for i, row := range rows {
		recipients[i] = phone{p, row}
	}
	return recipients, err
}

func (p *phones) recipient(ctx context.Context, token string) (recipient, error) {
	row, err := p.db.GetAppDevice(ctx, token)
	return phone{p, row}, err
}

// authorization signs a token, or returns the one that is in use.
func (p *phones) authorization() (string, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	// By the clock on the wall, as Apple does. The other one may stand still while
	// the computer sleeps. It is often set back a little, which is no reason for a
	// new token.
	now := time.Now().Round(0)
	if age := now.Sub(p.madeAt); p.signed == "" || age < -time.Minute || age >= appleTokenAge {
		t := jwt.NewWithClaims(jwt.SigningMethodES256, jwt.MapClaims{"iss": p.apple.TeamID, "iat": now.Unix()})
		t.Header["kid"] = p.apple.KeyID
		signed, err := t.SignedString(p.apple.Key)
		if err != nil {
			return "", oops.Wrapf(err, "sign the token for Apple")
		}
		p.signed, p.madeAt = signed, now
	}
	return "bearer " + p.signed, nil
}

// phone is an app on a phone, and what it takes to reach it.
type phone struct {
	*phones
	row db.AppDevice
}

func (p phone) id() string { return p.row.Token }

func (p phone) forget(ctx context.Context) error { return p.db.DeleteAppDevice(ctx, p.row.Token) }

func (p phone) send(ctx context.Context, m message) error {
	payload, err := applePayload(m)
	if err != nil {
		return err
	}
	authorization, err := p.authorization()
	if err != nil {
		return err
	}
	r, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://"+appleHosts[p.row.Environment]+"/3/device/"+p.row.Token, bytes.NewReader(payload))
	if err != nil {
		return outcome(nil, err)
	}
	for name, value := range map[string]string{
		"authorization":   authorization,
		"apns-topic":      p.apple.AppID,
		"apns-push-type":  "alert",
		"apns-priority":   "10",
		"apns-expiration": strconv.FormatInt(time.Now().Add(keepFor).Unix(), 10),
	} {
		r.Header.Set(name, value)
	}
	if m.kind != aboutTest {
		// A newer message about the same takes the place of this one on the phone.
		r.Header.Set("apns-collapse-id", string(m.kind))
	}
	resp, err := p.client.Do(r)
	// Unlike web push's, this 404 is about the address and not the device.
	return outcome(resp, err, http.StatusGone)
}

func applePayload(m message) ([]byte, error) {
	type alert struct {
		Title string `json:"title"`
		Body  string `json:"body"`
	}
	type aps struct {
		Alert alert  `json:"alert"`
		Sound string `json:"sound"`
	}
	payload, err := json.Marshal(struct {
		APS aps `json:"aps"`
		// Tab is where a tap leads, which ios/App/Notifications.swift reads.
		Tab string `json:"tab"`
	}{aps{alert{m.title, m.body}, "default"}, "store"})
	return payload, oops.Wrapf(err, "write the message")
}

// ErrInvalidAppDevice means that this can't be a phone with the app.
var ErrInvalidAppDevice = errors.New("invalid device")

// AppDevice is the app on a phone, as iOS names it to the app.
type AppDevice struct {
	// Token is in hex.
	Token string
	// Environment is sandbox for an app that is signed for development, and
	// production for others.
	Environment string
}

// SaveAppDevice saves a phone. Doing it again keeps one, with the newest environment.
func (n *Notifier) SaveAppDevice(ctx context.Context, d AppDevice) error {
	// Both become part of an address at Apple. The errors don't repeat them, because
	// the token is secret.
	token, err := hex.DecodeString(d.Token)
	if err != nil || len(token) == 0 || len(token) > maxDeviceToken {
		return oops.Wrapf(ErrInvalidAppDevice, "the token isn't 1 to %d bytes in hex", maxDeviceToken)
	}
	if appleHosts[d.Environment] == "" {
		return oops.Wrapf(ErrInvalidAppDevice, "the environment isn't sandbox or production")
	}
	return oops.Wrapf(n.phones.db.SaveAppDevice(ctx, db.SaveAppDeviceParams{
		Token: appDeviceID(d.Token), Environment: d.Environment, CreatedAt: time.Now().Unix(),
	}), "save the app's device")
}

// RemoveAppDevice forgets a phone, if it is known.
func (n *Notifier) RemoveAppDevice(ctx context.Context, token string) error {
	return oops.Wrapf(n.phones.db.DeleteAppDevice(ctx, appDeviceID(token)), "delete the app's device")
}

// appDeviceID is how a token is saved, so that a phone isn't there twice.
func appDeviceID(token string) string { return strings.ToLower(token) }
