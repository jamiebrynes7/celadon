package http

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"testing/synctest"
	"time"

	"github.com/jamiebrynes7/celadon/internal/metrics"
	"github.com/jamiebrynes7/celadon/internal/notify"
)

const (
	keyPath          = "/api/notifications/key"
	subscriptionPath = "/api/notifications/subscription"
	testPath         = "/api/notifications/test"
	// What Safari sends, with the example keys of RFC 8291.
	subscription = `{"endpoint":"https://web.push.apple.com/QAbc","expirationTime":null,"keys":{"p256dh":"BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4","auth":"BTBZMqHH6r4Tts7J_aSIgg"}}`
)

// pushService takes every message without a topic, or refuses it if there is a
// reason. The one in internal/notify checks the messages.
type pushService struct {
	reason string
	isDown bool
	mu     sync.Mutex
	sentTo []string
}

func (p *pushService) count() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return len(p.sentTo)
}

func (p *pushService) RoundTrip(r *http.Request) (*http.Response, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.sentTo = append(p.sentTo, r.URL.String())
	if p.isDown {
		return nil, errors.New("no route to host")
	}
	status, body, reason := http.StatusCreated, "", p.reason
	if _, hasTopic := r.Header["Topic"]; hasTopic {
		reason = "BadWebPushTopic"
	}
	if reason != "" {
		status, body = http.StatusBadRequest, `{"reason":"`+reason+`"}`
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
}

func TestTestNotification(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		h := handlerWith(t, &url.URL{Scheme: "https", Host: "celadon.example.com"})
		const endpoint = `{"endpoint":"https://web.push.apple.com/QAbc"}`
		if e := call[errorResponse](t, h, http.MethodPost, testPath, endpoint, http.StatusNotFound); e.Error != "not_subscribed" {
			t.Errorf("a device that isn't saved gets %q", e.Error)
		}
		call[errorResponse](t, h, http.MethodPost, testPath, "", http.StatusBadRequest)
		if h.push.count() != 0 {
			t.Errorf("sent to %v", h.push.sentTo)
		}

		call[any](t, h, http.MethodPut, subscriptionPath, subscription, http.StatusNoContent)
		before := getHome(t, h)
		start := time.Now()
		if got := call[testResponse](t, h, http.MethodPost, testPath, endpoint, http.StatusOK); got != (testResponse{IsTaken: true}) {
			t.Errorf("the answer is %+v", got)
		}
		if took := time.Since(start); took != 10*time.Second {
			t.Errorf("it took %s", took)
		}
		h.push.reason = "BadWebPushTopic"
		if got := call[testResponse](t, h, http.MethodPost, testPath, endpoint, http.StatusOK); got != (testResponse{Reason: "BadWebPushTopic"}) {
			t.Errorf("the answer to a refused test is %+v", got)
		}
		h.push.isDown = true
		if e := call[errorResponse](t, h, http.MethodPost, testPath, endpoint, http.StatusBadGateway); e.Error != "no_answer" {
			t.Errorf("without an answer it says %q", e.Error)
		}
		if after := getHome(t, h); after.Tickets != before.Tickets || after.Coins != before.Coins {
			t.Errorf("tests changed %d tickets and %d coins to %d and %d", before.Tickets, before.Coins, after.Tickets, after.Coins)
		}
	})
}

func TestThePageGetsTheOutcomeInTime(t *testing.T) {
	if timeout := New("", Deps{Metrics: metrics.New(nil)}).httpServer.WriteTimeout; timeout < notify.TestTakesAtMost+time.Second {
		t.Errorf("the server cuts the connection after %s, and a test takes up to %s", timeout, notify.TestTakesAtMost)
	}
}

func TestATestGoesOnWithoutItsPage(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		h := handlerWith(t, &url.URL{Scheme: "https", Host: "celadon.example.com"})
		call[any](t, h, http.MethodPut, subscriptionPath, subscription, http.StatusNoContent)
		// A connection that is cut ends the request's context.
		ctx, cut := context.WithCancel(t.Context())
		request := httptest.NewRequestWithContext(ctx, http.MethodPost, testPath, strings.NewReader(subscription))
		go h.ServeHTTP(httptest.NewRecorder(), request)
		time.Sleep(time.Second)
		cut()
		time.Sleep(9*time.Second - time.Millisecond)
		synctest.Wait()
		if h.push.count() != 0 {
			t.Error("it was sent too early")
		}
		if e := call[errorResponse](t, h, http.MethodPost, testPath, subscription, http.StatusConflict); e.Error != "test_underway" {
			t.Errorf("a second test gets %q", e.Error)
		}
		time.Sleep(time.Millisecond)
		synctest.Wait()
		if h.push.count() != 1 {
			t.Errorf("sent %d tests, want 1", h.push.count())
		}
	})
}

func TestSubscriptions(t *testing.T) {
	h := handlerWith(t, &url.URL{Scheme: "https", Host: "celadon.example.com"})
	want := func(devices int) {
		t.Helper()
		if rows, err := h.db.ListSubscriptions(t.Context()); err != nil || len(rows) != devices {
			t.Errorf("%d devices are subscribed (%v), want %d", len(rows), err, devices)
		}
	}
	if key := call[keyResponse](t, h, http.MethodGet, keyPath, "", http.StatusOK).PublicKey; len(key) != 87 {
		t.Errorf("the public key is %q", key)
	}
	call[any](t, h, http.MethodPut, subscriptionPath, subscription, http.StatusNoContent)
	call[any](t, h, http.MethodPut, subscriptionPath, subscription, http.StatusNoContent)
	want(1)
	for _, body := range []string{
		"", `{"endpoint":"https://web.push.apple.com/QAbc"}`,
		strings.Replace(subscription, "web.push.apple.com", "example.com", 1),
		strings.Replace(subscription, "QAbc", strings.Repeat("Q", maxBody), 1),
	} {
		call[errorResponse](t, h, http.MethodPut, subscriptionPath, body, http.StatusBadRequest)
	}
	want(1)
	call[any](t, h, http.MethodDelete, subscriptionPath, `{"endpoint":"https://web.push.apple.com/QAbc"}`, http.StatusNoContent)
	call[any](t, h, http.MethodDelete, subscriptionPath, `{"endpoint":"https://web.push.apple.com/QAbc"}`, http.StatusNoContent)
	want(0)
}

func TestWithoutNotifications(t *testing.T) {
	h := handler(t)
	if body := do(h, http.MethodGet, keyPath, nil).Body.String(); body != "{}\n" {
		t.Errorf("the key is %s", body)
	}
	call[errorResponse](t, h, http.MethodPut, subscriptionPath, subscription, http.StatusNotFound)
	call[errorResponse](t, h, http.MethodDelete, subscriptionPath, subscription, http.StatusNotFound)
	call[errorResponse](t, h, http.MethodPost, testPath, subscription, http.StatusNotFound)
}
