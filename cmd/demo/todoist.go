package main

import (
	"bytes"
	"encoding/json"
	"io"
	nethttp "net/http"
	"sync"
	"time"
)

// madeUpTodoist answers the requests to Todoist itself, so that none leaves the demo.
type madeUpTodoist struct {
	mu        sync.Mutex
	isBroken  bool
	completed []completion
}

// completion looks as it does in Todoist's list of what happened.
type completion struct {
	ID        int       `json:"id"`
	EventDate time.Time `json:"event_date"`
}

func (t *madeUpTodoist) complete() {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.completed = append(t.completed, completion{ID: len(t.completed) + 1, EventDate: time.Now()})
}

func (t *madeUpTodoist) setBroken(isBroken bool) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.isBroken = isBroken
}

// RoundTrip makes it the transport of an HTTP client.
func (t *madeUpTodoist) RoundTrip(r *nethttp.Request) (*nethttp.Response, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	status, answer := nethttp.StatusOK, any(nil)
	switch {
	case t.isBroken:
		status = nethttp.StatusServiceUnavailable
	case r.URL.Path == "/api/v1/user":
		answer = map[string]string{"id": "1"}
	case r.URL.Path == "/api/v1/activities":
		answer = map[string]any{"results": append([]completion{}, t.completed...), "next_cursor": nil}
	default:
		status = nethttp.StatusNotFound
	}
	body, err := json.Marshal(answer)
	if err != nil {
		return nil, err
	}
	return &nethttp.Response{
		StatusCode: status, Status: nethttp.StatusText(status), Proto: r.Proto, ProtoMajor: r.ProtoMajor, ProtoMinor: r.ProtoMinor,
		Header: nethttp.Header{"Content-Type": {"application/json"}}, Body: io.NopCloser(bytes.NewReader(body)), ContentLength: int64(len(body)), Request: r,
	}, nil
}
