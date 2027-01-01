package notify

import (
	"context"
	"crypto/ecdh"
	"encoding/base64"
	"errors"
	"net/url"
	"strings"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

// ErrInvalid means that this can't be a device's subscription.
var ErrInvalid = errors.New("invalid subscription")

// pushHost has every endpoint under it. The server sends requests to whatever
// it saves, so it must not save any other address.
const pushHost = "push.apple.com"

// Subscription is what a browser gives a page that may notify its player. P256dh
// and Auth are the browser's keys, in base64url.
type Subscription struct {
	Endpoint, P256dh, Auth string
}

// Subscribe saves a device. Doing it again changes nothing.
func (n *Notifier) Subscribe(ctx context.Context, s Subscription) error {
	if err := s.validate(); err != nil {
		return err
	}
	return oops.Wrapf(n.browsers.db.SaveSubscription(ctx, db.SaveSubscriptionParams{
		Endpoint: s.Endpoint, P256dh: s.P256dh, Auth: s.Auth, CreatedAt: time.Now().Unix(),
	}), "save subscription")
}

// Unsubscribe forgets a device, if it is known.
func (n *Notifier) Unsubscribe(ctx context.Context, endpoint string) error {
	return oops.Wrapf(n.browsers.db.DeleteSubscription(ctx, endpoint), "delete subscription")
}

// validate's errors don't repeat what is wrong, because it is secret.
func (s Subscription) validate() error {
	u, err := url.Parse(s.Endpoint)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Port() != "" || !strings.HasSuffix(strings.ToLower(u.Hostname()), "."+pushHost) {
		return oops.Wrapf(ErrInvalid, "the endpoint isn't an https address under %s", pushHost)
	}
	point, err := base64.RawURLEncoding.DecodeString(s.P256dh)
	if err == nil {
		_, err = ecdh.P256().NewPublicKey(point)
	}
	if err != nil {
		return oops.Wrapf(ErrInvalid, "p256dh isn't a public key")
	}
	if auth, err := base64.RawURLEncoding.DecodeString(s.Auth); err != nil || len(auth) != 16 {
		return oops.Wrapf(ErrInvalid, "auth isn't 16 bytes")
	}
	return nil
}
