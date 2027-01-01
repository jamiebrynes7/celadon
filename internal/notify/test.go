package notify

import (
	"context"
	"database/sql"
	"errors"
	"time"

	"github.com/samber/oops"
)

const (
	// testDelay gives the player time to close Celadon.
	testDelay = 10 * time.Second
	// testPatience is how long sending a test may take.
	testPatience = 15 * time.Second
	// TestTakesAtMost is how long Test takes, but for the database. The page waits
	// for the outcome, so the HTTP server's write timeout has to be longer.
	TestTakesAtMost = testDelay + testPatience
)

var (
	// ErrNotSubscribed means that no such device is saved.
	ErrNotSubscribed = errors.New("not subscribed")
	// ErrTestUnderway means that the device's last test isn't over yet.
	ErrTestUnderway = errors.New("a test is underway")
	// ErrNoAnswer means that the push service gave no answer. It may have taken the
	// test all the same.
	ErrNoAnswer = errors.New("no answer from the push service")
	// ErrStopped means that the server shut down before the test was over.
	ErrStopped = errors.New("the server is shutting down")
)

// TestOutcome is the push service's answer to a test.
type TestOutcome struct {
	IsTaken bool
	// Reason is the push service's word for why it didn't take it, if it gave one.
	Reason string
}

// Test sends a message to a browser that is subscribed. See test.
func (n *Notifier) Test(endpoint string) (TestOutcome, error) { return n.test(n.browsers, endpoint) }

// TestAppDevice sends a message to the app on a phone that is saved. See test.
func (n *Notifier) TestAppDevice(token string) (TestOutcome, error) {
	return n.test(n.phones, appDeviceID(token))
}

// test sends a message to one saved device after testDelay, and never tries it
// again. It takes no context, because it has to go on when the page or the app
// that asked for it is closed. Only the end of Run stops it.
func (n *Notifier) test(w way, id string) (TestOutcome, error) {
	if _, isUnderway := n.testing.LoadOrStore(id, true); isUnderway {
		return TestOutcome{}, ErrTestUnderway
	}
	defer n.testing.Delete(id)

	if _, err := n.saved(w, id); err != nil {
		return TestOutcome{}, err
	}
	select {
	case <-n.running.Done():
		return TestOutcome{}, ErrStopped
	case <-time.After(testDelay):
	}
	// Read anew, as the device may have been switched off meanwhile.
	device, err := n.saved(w, id)
	if err != nil {
		return TestOutcome{}, err
	}

	m := message{kind: aboutTest, title: "A wild test appeared!", body: "Notifications find their way here. Nothing to catch this time"}
	ctx, cancel := context.WithTimeout(n.running, testPatience)
	defer cancel()
	_, err = n.sendTo(ctx, device, m, true)
	var refused *refusedError
	switch {
	case err == nil:
		return TestOutcome{IsTaken: true}, nil
	case errors.As(err, &refused):
		return TestOutcome{Reason: refused.reason}, nil
	case n.running.Err() != nil:
		return TestOutcome{}, ErrStopped
	}
	return TestOutcome{}, ErrNoAnswer
}

// saved returns the device with this ID.
func (n *Notifier) saved(w way, id string) (recipient, error) {
	d, err := w.recipient(n.running, id)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		return nil, ErrNotSubscribed
	case n.running.Err() != nil:
		return nil, ErrStopped
	}
	return d, oops.Wrapf(err, "get the device")
}
