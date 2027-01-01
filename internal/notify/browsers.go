package notify

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/url"

	webpush "github.com/SherClockHolmes/webpush-go"
	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

// browsers is the way to the web game. It sends declarative web push messages,
// which iOS and Safari show by themselves, without a service worker: see
// docs/decisions/2026-12-30-no-service-worker.md.
type browsers struct {
	db   *db.DB
	push pusher
	// store is the page that a message leads to.
	store string
}

// newBrowsers makes the signing key if the database has none yet.
func newBrowsers(ctx context.Context, database *db.DB, client *http.Client, address *url.URL) (*browsers, error) {
	key, err := signingKey(ctx, database)
	if err != nil {
		return nil, err
	}
	return &browsers{
		db:    database,
		push:  newPusher(client, key, address.String()),
		store: address.JoinPath("/").String() + "?tab=store", // read in web/src/entrance.ts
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

func (b *browsers) recipients(ctx context.Context) ([]recipient, error) {
	rows, err := b.db.ListSubscriptions(ctx)
	recipients := make([]recipient, len(rows))
	for i, row := range rows {
		recipients[i] = browser{b, row}
	}
	return recipients, err
}

func (b *browsers) recipient(ctx context.Context, endpoint string) (recipient, error) {
	row, err := b.db.GetSubscription(ctx, endpoint)
	return browser{b, row}, err
}

// browser is a subscription, and what it takes to reach it.
type browser struct {
	*browsers
	row db.PushSubscription
}

func (b browser) id() string { return b.row.Endpoint }

func (b browser) forget(ctx context.Context) error {
	return b.db.DeleteSubscription(ctx, b.row.Endpoint)
}

func (b browser) send(ctx context.Context, m message) error {
	payload, err := b.payload(m)
	if err != nil {
		return err
	}
	return b.push.send(ctx, b.row, payload)
}

// payload writes a message in the format of
// https://webkit.org/blog/16535/meet-declarative-web-push/.
func (b *browsers) payload(m message) ([]byte, error) {
	type notification struct {
		Title    string `json:"title"`
		Body     string `json:"body"`
		Navigate string `json:"navigate"`
	}
	payload, err := json.Marshal(struct {
		WebPush      int          `json:"web_push"`
		Notification notification `json:"notification"`
	}{8030, notification{m.title, m.body, b.store}})
	return payload, oops.Wrapf(err, "write the message")
}
