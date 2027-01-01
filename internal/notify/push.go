package notify

import (
	"context"
	"net/http"
	"sync"
	"time"

	webpush "github.com/SherClockHolmes/webpush-go"

	"github.com/jamiebrynes7/celadon/internal/db"
)

const (
	// keepFor is how long the push service keeps a message for a device that it
	// can't reach.
	keepFor = 24 * time.Hour
	// tokenAge is how long a token is used. It is valid for 12 hours.
	tokenAge = 2 * time.Hour
)

// pusher speaks web push, with declarative messages.
type pusher struct {
	client  *tokenKeeper
	key     db.GetPushKeyRow
	contact string
}

func newPusher(client *http.Client, key db.GetPushKeyRow, contact string) pusher {
	return pusher{client: &tokenKeeper{client: withoutRedirects(client), tokens: map[string]token{}}, key: key, contact: contact}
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
	return outcome(resp, err, http.StatusNotFound, http.StatusGone)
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
