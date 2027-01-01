// Package notify tells the player's devices what came while they were away. Two
// ways lead to them: web push to browsers, and Apple's push service to the
// iPhone app. Each works without the other.
package notify

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"sync"
	"time"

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
	// Address is where the player reaches Celadon, without a path, or nil to send
	// nothing to browsers. It must be https, because the push service also gets it
	// as the sender's contact.
	Address *url.URL
	// Apple is nil to send nothing to the iPhone app.
	Apple   *Apple
	Client  *http.Client
	Metrics Metrics
}

// Notifier sends messages to every saved device. Its methods for news only
// leave a message for Run, so they never wait for the push service.
type Notifier struct {
	// browsers and phones are nil if the server sends nothing that way. The methods
	// about their devices are only for while they aren't.
	browsers *browsers
	phones   *phones
	// ways has those of the two that there are.
	ways    []way
	metrics Metrics
	boxes   map[kind]*mailbox
	// running ends together with Run. Tests go by it, as they are asked for by
	// requests, whose own contexts end when the page is closed.
	running context.Context
	stop    context.CancelFunc
	// testing has the IDs of the devices with a test underway.
	testing sync.Map
}

func New(ctx context.Context, cfg Config) (*Notifier, error) {
	running, stop := context.WithCancel(context.Background())
	n := &Notifier{
		metrics: cfg.Metrics,
		boxes:   map[kind]*mailbox{aboutTickets: newMailbox(), aboutCoins: newMailbox()},
		running: running,
		stop:    stop,
	}
	if cfg.Address != nil {
		var err error
		if n.browsers, err = newBrowsers(ctx, cfg.DB, cfg.Client, cfg.Address); err != nil {
			stop()
			return nil, err
		}
		n.ways = append(n.ways, n.browsers)
	}
	if cfg.Apple != nil {
		n.phones = newPhones(cfg.DB, cfg.Client, *cfg.Apple)
		n.ways = append(n.ways, n.phones)
	}
	return n, nil
}

// SendsToBrowsers and SendsToApp may be asked of a nil Notifier, which sends nothing.
func (n *Notifier) SendsToBrowsers() bool { return n != nil && n.browsers != nil }
func (n *Notifier) SendsToApp() bool      { return n != nil && n.phones != nil }

// PublicKey is what browsers subscribe with.
func (n *Notifier) PublicKey() string { return n.browsers.push.key.PublicKey }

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
	// left are the IDs of those to try again, or nil until the devices were tried once.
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
	// Read anew each time, as a device may have been switched off meanwhile.
	recipients, err := n.recipients(ctx)
	if err != nil {
		if ctx.Err() == nil {
			slog.ErrorContext(ctx, "List devices", "kind", d.kind, "isLastAttempt", isLast, "error", err)
		}
		return !isLast
	}
	before := d.left
	d.left = map[string]bool{}
	for _, r := range recipients {
		if before != nil && !before[r.id()] {
			continue
		}
		if again, _ := n.sendTo(ctx, r, d.message, isLast); again {
			d.left[r.id()] = true
		}
	}
	return len(d.left) > 0
}

// recipients returns all or none, so that no attempt leaves one out unnoticed.
func (n *Notifier) recipients(ctx context.Context) ([]recipient, error) {
	var all []recipient
	for _, w := range n.ways {
		recipients, err := w.recipients(ctx)
		if err != nil {
			return nil, err
		}
		all = append(all, recipients...)
	}
	return all, nil
}

// sendTo makes one attempt at one device. It returns whether to try again, and
// the error of recipient.send, which it has logged and counted.
func (n *Notifier) sendTo(ctx context.Context, r recipient, m message, isLast bool) (again bool, err error) {
	log := slog.With("kind", m.kind, "device", nameOf(r.id()))
	err = r.send(ctx, m)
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
	case isRefused && refused.isGone:
		log.InfoContext(ctx, "The device is gone", "status", refused.status, "reason", refused.reason)
		if err := r.forget(ctx); err != nil {
			log.ErrorContext(ctx, "Forget device", "error", err)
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
