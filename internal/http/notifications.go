package http

import (
	"net/http"

	"github.com/jamiebrynes7/celadon/internal/notify"
)

// keyResponse has what a browser subscribes with. It is left out while the
// server sends no notifications.
type keyResponse struct {
	PublicKey string `json:"publicKey,omitempty"`
}

// subscriptionRequest is what a browser's PushSubscription looks like as JSON.
type subscriptionRequest struct {
	Endpoint string `json:"endpoint"`
	Keys     struct {
		P256dh string `json:"p256dh"`
		Auth   string `json:"auth"`
	} `json:"keys"`
}

// testResponse is what the push service made of a test.
type testResponse struct {
	IsTaken bool   `json:"isTaken"`
	Reason  string `json:"reason,omitempty"`
}

func (a *api) notificationKey(w http.ResponseWriter, r *http.Request) {
	var resp keyResponse
	if a.notifier != nil {
		resp.PublicKey = a.notifier.PublicKey()
	}
	write(w, r, http.StatusOK, resp)
}

func (a *api) subscribe(w http.ResponseWriter, r *http.Request) {
	a.withSubscription(w, r, func(s subscriptionRequest) error {
		return a.notifier.Subscribe(r.Context(), notify.Subscription{Endpoint: s.Endpoint, P256dh: s.Keys.P256dh, Auth: s.Keys.Auth})
	})
}

// unsubscribe only needs the endpoint. It is in the body, because it is secret
// and addresses are logged.
func (a *api) unsubscribe(w http.ResponseWriter, r *http.Request) {
	a.withSubscription(w, r, func(s subscriptionRequest) error {
		return a.notifier.Unsubscribe(r.Context(), s.Endpoint)
	})
}

// testNotification answers once the push service has. The test goes on if the
// page is closed before. Like unsubscribe, it only needs the endpoint.
func (a *api) testNotification(w http.ResponseWriter, r *http.Request) {
	s, ok := a.readSubscription(w, r)
	if !ok {
		return
	}
	outcome, err := a.notifier.Test(s.Endpoint)
	if err != nil {
		fail(w, r, err)
		return
	}
	write(w, r, http.StatusOK, testResponse(outcome))
}

// withSubscription answers without content if do works.
func (a *api) withSubscription(w http.ResponseWriter, r *http.Request, do func(subscriptionRequest) error) {
	s, ok := a.readSubscription(w, r)
	if !ok {
		return
	}
	if err := do(s); err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// readSubscription has answered the request itself if it isn't ok.
func (a *api) readSubscription(w http.ResponseWriter, r *http.Request) (s subscriptionRequest, ok bool) {
	if a.notifier == nil {
		write(w, r, http.StatusNotFound, errorResponse{"no_notifications"})
		return s, false
	}
	if err := read(w, r, &s); err != nil {
		fail(w, r, err)
		return s, false
	}
	return s, true
}
