package notify

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sync"
	"time"

	webpush "github.com/SherClockHolmes/webpush-go"
	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

const (
	// keepFor is how long the push service keeps a message for a device that it
	// can't reach.
	keepFor = 24 * time.Hour
	// tokenAge is how long a token is used. It is valid for 12 hours.
	tokenAge = 2 * time.Hour
	// maxReason is far more than an error's body needs.
	maxReason = 1 << 10
)

// refusedError is an answer from the push service other than success.
type refusedError struct {
	status int
	// reason is Apple's word for it, such as BadJwtToken, or empty if it gave none.
	reason string
}

func (e *refusedError) Error() string {
	reason := e.reason
	if reason == "" {
		reason = "no reason given"
	}
	return fmt.Sprintf("the push service answered %d (%s)", e.status, reason)
}

// isGone means that the subscription has ended.
func (e *refusedError) isGone() bool {
	return e.status == http.StatusNotFound || e.status == http.StatusGone
}

// isTemporary means that the same message may be taken later.
func (e *refusedError) isTemporary() bool {
	return e.status == http.StatusTooManyRequests || e.status >= 500
}

// pusher speaks web push.
type pusher struct {
	client  *tokenKeeper
	key     db.GetPushKeyRow
	contact string
}

func newPusher(client *http.Client, key db.GetPushKeyRow, contact string) pusher {
	// A push service has no reason to redirect, and the server only sends to its hosts.
	c := *client
	c.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	return pusher{client: &tokenKeeper{client: &c, tokens: map[string]token{}}, key: key, contact: contact}
}

// send hands a message to the push service. The error never has the endpoint in it.
//
// It sends no Topic, which would let a newer message replace one that waits at
// the push service: Apple refused ours with BadWebPushTopic, and others report
// that it refuses every topic.
func (p pusher) send(ctx context.Context, d db.PushSubscription, payload []byte) error {
	resp, err := webpush.SendNotificationWithContext(ctx, payload,
		&webpush.Subscription{Endpoint: d.Endpoint, Keys: webpush.Keys{P256dh: d.P256dh, Auth: d.Auth}},
		&webpush.Options{
			HTTPClient: p.client, Subscriber: p.contact, VAPIDPublicKey: p.key.PublicKey, VAPIDPrivateKey: p.key.PrivateKey,
			TTL: int(keepFor.Seconds()), Urgency: webpush.UrgencyHigh,
		})
	if err != nil {
		// A url.Error's text has the whole address.
		var withURL *url.Error
		if errors.As(err, &withURL) {
			err = withURL.Err
		}
		return oops.Wrapf(err, "reach the push service")
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		return nil
	}
	var body struct {
		Reason string `json:"reason"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, maxReason)).Decode(&body); err != nil {
		body.Reason = ""
	}
	return &refusedError{status: resp.StatusCode, reason: body.Reason}
}

// tokenKeeper uses a token again for every request to the same host. webpush
// signs a new one each time, but Apple allows no more than one per hour.
type tokenKeeper struct {
	client *http.Client
	mu     sync.Mutex
	tokens map[string]token // by host
}

type token struct {
	header string
	madeAt time.Time
}

func (t *tokenKeeper) Do(r *http.Request) (*http.Response, error) {
	t.mu.Lock()
	kept, ok := t.tokens[r.URL.Host]
	if !ok || time.Since(kept.madeAt) > tokenAge {
		kept = token{header: r.Header.Get("Authorization"), madeAt: time.Now()}
		t.tokens[r.URL.Host] = kept
	}
	t.mu.Unlock()
	r.Header.Set("Authorization", kept.header)
	return t.client.Do(r)
}

// nameOf tells devices apart in the log without giving the endpoint away.
func nameOf(endpoint string) string {
	sum := sha256.Sum256([]byte(endpoint))
	return hex.EncodeToString(sum[:4])
}
