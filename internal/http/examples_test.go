package http

import (
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"image"
	"image/png"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"testing/synctest"
)

var update = flag.Bool("update", false, "write the examples of the API's answers anew")

// examplesDir is read by the iPhone app's tests too (ios/Kit/Tests/GameTests/AnswersTests.swift).
const examplesDir = "testdata/answers"

// examples collects answers, to be compared with the files.
type examples struct {
	files map[string][]byte
	// patterns are those of the routes that were asked.
	patterns map[string]bool
}

func (e *examples) add(t *testing.T, name string, body []byte) {
	t.Helper()
	var pretty bytes.Buffer
	if err := json.Indent(&pretty, bytes.TrimSpace(body), "", "  "); err != nil {
		t.Fatalf("%s: %v in %s", name, err, body)
	}
	pretty.WriteByte('\n')
	if _, isThere := e.files[name]; isThere {
		t.Fatalf("there are two examples %s", name)
	}
	e.files[name] = pretty.Bytes()
}

// ask keeps the answer to a request as an example. An answer without content has no name.
func (e *examples) ask(t *testing.T, s *testServer, name, method, path, body string, wantStatus int) []byte {
	t.Helper()
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	if _, pattern := s.Handler.(*http.ServeMux).Handler(r); pattern != "" {
		e.patterns[pattern] = true
	}
	rec := httptest.NewRecorder()
	s.ServeHTTP(rec, r)
	if rec.Code != wantStatus {
		t.Fatalf("%s %s: status %d, want %d, body %s", method, path, rec.Code, wantStatus, rec.Body)
	}
	if name != "" {
		e.add(t, name, rec.Body.Bytes())
	} else if rec.Body.Len() > 0 {
		t.Fatalf("%s %s has an answer, but its example has no name", method, path)
	}
	return rec.Body.Bytes()
}

// TestExamples keeps an example of every answer that an app can get in files, so
// that an app's tests notice when the API changes. After a change that is meant:
//
//	go test ./internal/http -run TestExamples -update
func TestExamples(t *testing.T) {
	e := &examples{files: map[string][]byte{}, patterns: map[string]bool{}}
	e.askForGame(t)
	e.askForNotifications(t)
	e.askForAppNotifications(t)
	e.fail(t)

	for pattern := range (&api{}).routes() {
		if !e.patterns[pattern] {
			t.Errorf("there is no example of what %s answers", pattern)
		}
	}
	e.compare(t)
}

func (e *examples) askForGame(t *testing.T) {
	e.ask(t, newTestServer(t, nil, nil, false), "home-without-todoist", http.MethodGet, "/api/home", "", http.StatusOK)

	s := handler(t)
	e.ask(t, s, "home-new", http.MethodGet, "/api/home", "", http.StatusOK)
	e.ask(t, s, "collection-new", http.MethodGet, "/api/collection", "", http.StatusOK)

	var original bytes.Buffer
	if err := png.Encode(&original, image.NewGray(image.Rect(0, 0, 600, 825))); err != nil {
		t.Fatal(err)
	}
	fillImages(t, s.store, original.Bytes())
	s.at(t, firstDay.AddDate(0, 0, 39))
	if err := s.game.SaveCompletions(t.Context(), s.now, nil); err != nil {
		t.Fatal(err)
	}

	// One with a holo, a duplicate and a new card.
	var opened openingResponse
	hasAll := func(p openingResponse) bool {
		has := func(is func(cardResponse) bool) bool { return slices.ContainsFunc(p.Cards, is) }
		return has(func(c cardResponse) bool { return c.Mask != "" }) && has(func(c cardResponse) bool { return c.Coins > 0 }) && has(func(c cardResponse) bool { return c.IsNew })
	}
	for opened = openNext(t, s); !hasAll(opened); opened = openNext(t, s) {
		call[any](t, s, http.MethodPut, openingPath(opened.ID)+"/finished", "", http.StatusNoContent)
	}
	e.ask(t, s, "opening", http.MethodPut, openingPath(opened.ID), "", http.StatusOK)
	e.ask(t, s, "", http.MethodPut, openingPath(opened.ID)+"/seen", `{"seen":4}`, http.StatusNoContent)
	e.ask(t, s, "purchase", http.MethodPut, purchasePath(getHome(t, s).Store.NextPurchase), withTicket, http.StatusOK)
	e.ask(t, s, "home", http.MethodGet, "/api/home", "", http.StatusOK)
	e.ask(t, s, "", http.MethodPut, openingPath(opened.ID)+"/finished", "", http.StatusNoContent)
	e.ask(t, s, "opening-finished", http.MethodGet, openingPath(opened.ID), "", http.StatusOK)
	e.ask(t, s, "collection", http.MethodGet, "/api/collection", "", http.StatusOK)
	e.ask(t, s, "binder", http.MethodGet, "/api/collection/base1", "", http.StatusOK)
}

func (e *examples) askForNotifications(t *testing.T) {
	e.ask(t, handler(t), "notification-key-none", http.MethodGet, keyPath, "", http.StatusOK)
	e.ask(t, handler(t), "error-no-notifications", http.MethodPut, subscriptionPath, subscription, http.StatusNotFound)
	// The test message waits for 10 seconds.
	synctest.Test(t, func(t *testing.T) {
		s := handlerWith(t, &url.URL{Scheme: "https", Host: "celadon.example.com"})
		key := e.ask(t, s, "notification-key", http.MethodGet, keyPath, "", http.StatusOK)
		var got keyResponse
		if err := json.Unmarshal(key, &got); err != nil {
			t.Fatal(err)
		}
		// Every server makes its own.
		e.files["notification-key"] = bytes.ReplaceAll(e.files["notification-key"], []byte(got.PublicKey), bytes.Repeat([]byte("B"), len(got.PublicKey)))
		e.ask(t, s, "", http.MethodPut, subscriptionPath, subscription, http.StatusNoContent)
		e.ask(t, s, "notification-test-taken", http.MethodPost, testPath, subscription, http.StatusOK)
		s.push.reason = "BadWebPushTopic"
		e.ask(t, s, "notification-test-refused", http.MethodPost, testPath, subscription, http.StatusOK)
		e.ask(t, s, "", http.MethodDelete, subscriptionPath, subscription, http.StatusNoContent)
	})
}

func (e *examples) askForAppNotifications(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s := handlerForApp(t)
		e.ask(t, s, "notification-key-app", http.MethodGet, keyPath, "", http.StatusOK)
		e.ask(t, s, "", http.MethodPut, devicePath, appDevice, http.StatusNoContent)
		e.ask(t, s, "notification-test-device-taken", http.MethodPost, deviceTestPath, appDevice, http.StatusOK)
		s.push.reason = "BadDeviceToken"
		e.ask(t, s, "notification-test-device-refused", http.MethodPost, deviceTestPath, appDevice, http.StatusOK)
		e.ask(t, s, "", http.MethodDelete, devicePath, appDevice, http.StatusNoContent)
	})
}

// fail has the refusals, some of which take a broken server.
func (e *examples) fail(t *testing.T) {
	add := func(name string, err error) {
		rec := httptest.NewRecorder()
		fail(rec, httptest.NewRequest(http.MethodGet, "/", nil), err)
		e.add(t, "error-"+strings.ReplaceAll(name, "_", "-"), rec.Body.Bytes())
	}
	for _, refusal := range refusals {
		name := refusal.code
		if name == "" {
			name = strings.ReplaceAll(refusal.err.Error(), " ", "-")
		}
		add(name, refusal.err)
	}
	add("internal", errors.New("something else"))
}

func (e *examples) compare(t *testing.T) {
	const how = "if that is meant, run: go test ./internal/http -run TestExamples -update"
	path := func(name string) string { return filepath.Join(examplesDir, name+".json") }
	if *update {
		if err := errors.Join(os.RemoveAll(examplesDir), os.MkdirAll(examplesDir, 0o755)); err != nil {
			t.Fatal(err)
		}
	}
	for name, want := range e.files {
		if *update {
			if err := os.WriteFile(path(name), want, 0o644); err != nil {
				t.Fatal(err)
			}
		}
		if got, err := os.ReadFile(path(name)); err != nil || !bytes.Equal(got, want) {
			t.Errorf("the example %s is out of date (%v); %s", name, err, how)
		}
	}
	files, err := filepath.Glob(path("*"))
	if err != nil {
		t.Fatal(err)
	}
	for _, file := range files {
		if name := strings.TrimSuffix(filepath.Base(file), ".json"); e.files[name] == nil {
			t.Errorf("nothing answers like the example %s any more; %s", name, how)
		}
	}
}
