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

	"github.com/samber/oops"
)

// way is one of the two ways to the player's devices: web push to browsers, and
// Apple's own service to the iPhone app.
type way interface {
	// recipients returns all that are saved.
	recipients(ctx context.Context) ([]recipient, error)
	// recipient returns the one with this ID, or sql.ErrNoRows.
	recipient(ctx context.Context, id string) (recipient, error)
}

// recipient is a saved device, whichever way leads to it.
type recipient interface {
	// id is its endpoint or its token, which is secret.
	id() string
	// send hands a message to the push service. The error never has the ID in it,
	// and is a refusedError if the service answered.
	send(ctx context.Context, m message) error
	forget(ctx context.Context) error
}

// nameOf tells devices apart in the log without giving the ID away.
func nameOf(id string) string {
	sum := sha256.Sum256([]byte(id))
	return hex.EncodeToString(sum[:4])
}

// maxReason is far more than an error's body needs.
const maxReason = 1 << 10

// refusedError is an answer from the push service other than success.
type refusedError struct {
	status int
	// reason is Apple's word for it, such as BadJwtToken, or empty if it gave none.
	reason string
	// isGone means that the service will never again take a message for the device.
	isGone bool
}

func (e *refusedError) Error() string {
	reason := e.reason
	if reason == "" {
		reason = "no reason given"
	}
	return fmt.Sprintf("the push service answered %d (%s)", e.status, reason)
}

// isTemporary means that the same message may be taken later.
func (e *refusedError) isTemporary() bool {
	return e.status == http.StatusTooManyRequests || e.status >= 500
}

// outcome reads what the push service made of a request, and closes the answer.
// goneStatuses are those that mean that the device is gone.
func outcome(resp *http.Response, err error, goneStatuses ...int) error {
	if err != nil {
		// A url.Error's text has the whole address, and with it the device's ID.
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
	refused := &refusedError{status: resp.StatusCode}
	for _, status := range goneStatuses {
		refused.isGone = refused.isGone || resp.StatusCode == status
	}
	var body struct {
		Reason string `json:"reason"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, maxReason)).Decode(&body); err == nil {
		refused.reason = body.Reason
	}
	return refused
}

// withoutRedirects returns a client that stays at the push service's hosts,
// which have no reason to redirect.
func withoutRedirects(client *http.Client) *http.Client {
	c := *client
	c.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	return &c
}
