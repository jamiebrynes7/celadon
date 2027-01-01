package http

import (
	"net/http"

	"github.com/jamiebrynes7/celadon/internal/notify"
)

// keyResponse tells what the server sends notifications to. Each field is left
// out if it sends none that way.
type keyResponse struct {
	// PublicKey is what a browser subscribes with.
	PublicKey  string `json:"publicKey,omitempty"`
	SendsToApp bool   `json:"sendsToApp,omitempty"`
}

// subscriptionRequest is what a browser's PushSubscription looks like as JSON.
type subscriptionRequest struct {
	Endpoint string `json:"endpoint"`
	Keys     struct {
		P256dh string `json:"p256dh"`
		Auth   string `json:"auth"`
	} `json:"keys"`
}

// deviceRequest is the iPhone app on a phone.
type deviceRequest struct {
	Token       string `json:"token"`
	Environment string `json:"environment"`
}

// testResponse is what the push service made of a test.
type testResponse struct {
	IsTaken bool   `json:"isTaken"`
	Reason  string `json:"reason,omitempty"`
}

func (a *api) notificationKey(w http.ResponseWriter, r *http.Request) {
	resp := keyResponse{SendsToApp: a.notifier.SendsToApp()}
	if a.notifier.SendsToBrowsers() {
		resp.PublicKey = a.notifier.PublicKey()
	}
	write(w, r, http.StatusOK, resp)
}

func (a *api) subscribe(w http.ResponseWriter, r *http.Request) {
	change(w, r, a.notifier.SendsToBrowsers(), func(s subscriptionRequest) error {
		return a.notifier.Subscribe(r.Context(), notify.Subscription{Endpoint: s.Endpoint, P256dh: s.Keys.P256dh, Auth: s.Keys.Auth})
	})
}

// unsubscribe only needs the endpoint. It is in the body, because it is secret
// and addresses are logged.
func (a *api) unsubscribe(w http.ResponseWriter, r *http.Request) {
	change(w, r, a.notifier.SendsToBrowsers(), func(s subscriptionRequest) error {
		return a.notifier.Unsubscribe(r.Context(), s.Endpoint)
	})
}

// testNotification only needs the endpoint too.
func (a *api) testNotification(w http.ResponseWriter, r *http.Request) {
	test(w, r, a.notifier.SendsToBrowsers(), func(s subscriptionRequest) (notify.TestOutcome, error) {
		return a.notifier.Test(s.Endpoint)
	})
}

func (a *api) saveDevice(w http.ResponseWriter, r *http.Request) {
	change(w, r, a.notifier.SendsToApp(), func(d deviceRequest) error {
		return a.notifier.SaveAppDevice(r.Context(), notify.AppDevice(d))
	})
}

// removeDevice only needs the token, which is as secret as an endpoint.
func (a *api) removeDevice(w http.ResponseWriter, r *http.Request) {
	change(w, r, a.notifier.SendsToApp(), func(d deviceRequest) error {
		return a.notifier.RemoveAppDevice(r.Context(), d.Token)
	})
}

// testDevice only needs the token too.
func (a *api) testDevice(w http.ResponseWriter, r *http.Request) {
	test(w, r, a.notifier.SendsToApp(), func(d deviceRequest) (notify.TestOutcome, error) {
		return a.notifier.TestAppDevice(d.Token)
	})
}

// change answers without content if do works. sends is whether the server sends
// anything to this kind of device.
func change[T any](w http.ResponseWriter, r *http.Request, sends bool, do func(T) error) {
	device, ok := readDevice[T](w, r, sends)
	if !ok {
		return
	}
	if err := do(device); err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// test answers once the push service has. The test goes on if the page or the
// app is closed before.
func test[T any](w http.ResponseWriter, r *http.Request, sends bool, do func(T) (notify.TestOutcome, error)) {
	device, ok := readDevice[T](w, r, sends)
	if !ok {
		return
	}
	outcome, err := do(device)
	if err != nil {
		fail(w, r, err)
		return
	}
	write(w, r, http.StatusOK, testResponse(outcome))
}

// readDevice has answered the request itself if it isn't ok.
func readDevice[T any](w http.ResponseWriter, r *http.Request, sends bool) (device T, ok bool) {
	if !sends {
		write(w, r, http.StatusNotFound, errorResponse{"no_notifications"})
		return device, false
	}
	if err := read(w, r, &device); err != nil {
		fail(w, r, err)
		return device, false
	}
	return device, true
}
