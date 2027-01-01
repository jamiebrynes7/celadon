// Package notify tells the player's devices what came while they were away. It
// sends declarative web push messages, which iOS and Safari show by themselves,
// without a service worker: see docs/decisions/2026-12-30-no-service-worker.md.
package notify

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"sync"
	"time"

	webpush "github.com/SherClockHolmes/webpush-go"
	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

// kind is what a message is about. Tickets and coins have a mailbox each, and a
// newer message replaces one that waits to be tried again. A test has none.
type kind string

const (
	aboutTickets kind = "tickets"
	aboutCoins   kind = "coins"
	aboutTest    kind = "test"
)

type message struct {
	kind        kind
	title, body string
}

// retries are the waits after failed attempts that may work later.
var retries = []time.Duration{time.Minute, 5 * time.Minute, 15 * time.Minute, 30 * time.Minute}

// Metrics counts per device.
type Metrics interface {
	NotificationSent()
	NotificationFailed()
	NotificationDropped()
}

type Config struct {
	DB *db.DB
	// Address is where the player reaches Celadon, without a path. It must be
	// https, because the push service also gets it as the sender's contact.
	Address *url.URL
	Client  *http.Client
	Metrics Metrics
}

// Notifier sends messages to every subscribed device. Its methods for news
// only leave a message for Run, so they never wait for the push service.
type Notifier struct {
	db      *db.DB
	push    pusher
	store   string
	metrics Metrics
	boxes   map[kind]*mailbox
	// running ends together with Run. Tests go by it, as they are asked for by
	// requests, whose own contexts end when the page is closed.
	running context.Context
	stop    context.CancelFunc
	// testing has the endpoints of the devices with a test underway.
	testing sync.Map
}

// New makes the signing key if the database has none yet.
func New(ctx context.Context, cfg Config) (*Notifier, error) {
	key, err := signingKey(ctx, cfg.DB)
	if err != nil {
		return nil, err
	}
	running, stop := context.WithCancel(context.Background())
	return &Notifier{
		db:      cfg.DB,
		push:    newPusher(cfg.Client, key, cfg.Address.String()),
		store:   cfg.Address.JoinPath("/").String() + "?tab=store", // read in web/src/entrance.ts
		metrics: cfg.Metrics,
		boxes:   map[kind]*mailbox{aboutTickets: newMailbox(), aboutCoins: newMailbox()},
		running: running,
		stop:    stop,
	}, nil
}

func signingKey(ctx context.Context, database *db.DB) (db.GetPushKeyRow, error) {
	key, err := database.GetPushKey(ctx)
	if err == nil {
		return key, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return key, oops.Wrapf(err, "get the signing key")
	}
	if key.PrivateKey, key.PublicKey, err = webpush.GenerateVAPIDKeys(); err != nil {
		return key, oops.Wrapf(err, "make the signing key")
	}
	slog.InfoContext(ctx, "Made the key that signs notifications")
	return key, oops.Wrapf(database.InsertPushKey(ctx, db.InsertPushKeyParams(key)), "save the signing key")
}

// PublicKey is what devices subscribe with.
func (n *Notifier) PublicKey() string { return n.push.key.PublicKey }

func (n *Notifier) TicketsCame(tickets int) {
	m := message{kind: aboutTickets, title: "A wild ticket appeared!", body: "Use it to catch a pack in the store"}
	if tickets > 1 {
		m.title, m.body = fmt.Sprintf("%d wild tickets appeared!", tickets), "Use them to catch packs in the store"
	}
	n.boxes[m.kind].put(m)
}

func (n *Notifier) PacksInReach(packs int) {
	m := message{kind: aboutCoins, title: "Your coins are super effective!", body: "You can now buy a pack"}
	if packs > 1 {
		m.body = fmt.Sprintf("You can now buy %d packs", packs)
	}
	n.boxes[m.kind].put(m)
}

// Run sends messages until ctx ends. Those that still wait then are lost, tests
// included. It can't be run again.
func (n *Notifier) Run(ctx context.Context) {
	defer n.stop()
	var kinds sync.WaitGroup
	for _, box := range n.boxes {
		kinds.Go(func() { n.deliver(ctx, box) })
	}
	kinds.Wait()
}

// delivery is a message on its way to the devices.
type delivery struct {
	message
	attempts int
	// left are the endpoints to try again, or nil until the devices were tried once.
	left map[string]bool
}

// deliver sends the messages of one kind. While one is waiting to be tried
// again, a newer one takes its place.
func (n *Notifier) deliver(ctx context.Context, box *mailbox) {
	var waiting *delivery
	for {
		var retry <-chan time.Time
		if waiting != nil {
			retry = time.After(retries[waiting.attempts-1])
		}
		select {
		case <-ctx.Done():
			return
		case m := <-box.messages:
			if waiting != nil {
				slog.InfoContext(ctx, "A newer notification takes the place of one that waited", "kind", m.kind)
			}
			waiting = &delivery{message: m}
		case <-retry:
		}
		if again := n.attempt(ctx, waiting); !again {
			waiting = nil
		}
	}
}

// attempt tries every device that d still has to reach, and returns whether to
// try again later.
func (n *Notifier) attempt(ctx context.Context, d *delivery) (again bool) {
	d.attempts++
	isLast := d.attempts > len(retries)
	payload, err := n.payload(d.message)
	if err != nil {
		slog.ErrorContext(ctx, "Write notification", "kind", d.kind, "error", err)
		return false
	}
	// Read anew each time, as a device may have been switched off meanwhile.
	devices, err := n.db.ListSubscriptions(ctx)
	if err != nil {
		if ctx.Err() == nil {
			slog.ErrorContext(ctx, "List subscriptions", "kind", d.kind, "isLastAttempt", isLast, "error", err)
		}
		return !isLast
	}
	before := d.left
	d.left = map[string]bool{}
	for _, device := range devices {
		if before != nil && !before[device.Endpoint] {
			continue
		}
		if again, _ := n.sendTo(ctx, device, d.kind, payload, isLast); again {
			d.left[device.Endpoint] = true
		}
	}
	return len(d.left) > 0
}

// sendTo makes one attempt at one device. It returns whether to try again, and
// the error of push.send, which it has logged and counted.
func (n *Notifier) sendTo(ctx context.Context, d db.PushSubscription, k kind, payload []byte, isLast bool) (again bool, err error) {
	log := slog.With("kind", k, "device", nameOf(d.Endpoint))
	err = n.push.send(ctx, d, payload)
	var refused *refusedError
	isRefused := errors.As(err, &refused)
	switch {
	case err == nil:
		n.metrics.NotificationSent()
		log.InfoContext(ctx, "Sent notification")
		return false, nil
	case errors.Is(ctx.Err(), context.Canceled):
		// The server is shutting down. A deadline is a failure like others.
		return false, err
	case isRefused && refused.isGone():
		log.InfoContext(ctx, "The device is no longer subscribed", "status", refused.status, "reason", refused.reason)
		if err := n.db.DeleteSubscription(ctx, d.Endpoint); err != nil {
			log.ErrorContext(ctx, "Delete subscription", "error", err)
		}
		return false, err
	}

	n.metrics.NotificationFailed()
	if isLast || isRefused && !refused.isTemporary() {
		n.metrics.NotificationDropped()
		log.ErrorContext(ctx, "Dropped notification", "error", err)
		return false, err
	}
	log.WarnContext(ctx, "Sending notification failed, it is tried again", "error", err)
	return true, err
}

// payload writes a message in the format of
// https://webkit.org/blog/16535/meet-declarative-web-push/.
func (n *Notifier) payload(m message) ([]byte, error) {
	type notification struct {
		Title    string `json:"title"`
		Body     string `json:"body"`
		Navigate string `json:"navigate"`
	}
	return json.Marshal(struct {
		WebPush      int          `json:"web_push"`
		Notification notification `json:"notification"`
	}{8030, notification{m.title, m.body, n.store}})
}
