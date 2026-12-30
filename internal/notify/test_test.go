package notify

import (
	"context"
	"errors"
	"net/http"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"testing/synctest"
	"time"
)

const testWords = "A wild test appeared! Notifications find their way here. Nothing to catch this time"

type testResult struct {
	TestOutcome
	err  error
	took time.Duration
}

// test asks for a test in the background, and returns a channel with its result.
func (f *fixture) test(endpoint string) <-chan testResult {
	result, start := make(chan testResult, 1), time.Now()
	go func() {
		outcome, err := f.Test(endpoint)
		result <- testResult{outcome, err, time.Since(start)}
	}()
	synctest.Wait()
	return result
}

func (f *fixture) wantResult(got <-chan testResult, want testResult) {
	f.t.Helper()
	if r := <-got; r.TestOutcome != want.TestOutcome || !errors.Is(r.err, want.err) || r.took != want.took {
		f.t.Errorf("the test ended with %+v, want %+v", r, want)
	}
}

func TestATestReachesOnlyItsDevice(t *testing.T) {
	phone, tablet := newDevice(t, "phone"), newDevice(t, "tablet")
	run(t, []device{phone, tablet}, func(f *fixture) {
		result := f.test(phone.Endpoint)
		pass(testDelay - time.Millisecond)
		if f.service.count() != 0 {
			t.Error("it was sent too early")
		}
		pass(time.Millisecond)
		f.wantResult(result, testResult{TestOutcome: TestOutcome{IsTaken: true}, took: testDelay})
		f.wantTold(phone, testWords)
		f.wantTold(tablet)
		const want = `"navigate":"https://celadon.example.com/?tab=store"`
		if got := phone.decrypt(t, f.service.requests[0].body); !strings.Contains(got, want) {
			t.Errorf("%s doesn't lead to the store", got)
		}
		f.wantCounts(counts{sent: 1})
	})
}

func TestAFailedTestIsNotTriedAgain(t *testing.T) {
	for name, c := range map[string]struct {
		status int
		reason string
		err    error
		counts counts
		left   []string
	}{
		"refused":     {http.StatusBadRequest, "BadMood", nil, counts{failed: 1, dropped: 1}, []string{"phone"}},
		"busy":        {http.StatusServiceUnavailable, "BadMood", nil, counts{failed: 1, dropped: 1}, []string{"phone"}},
		"unreachable": {0, "", ErrNoAnswer, counts{failed: 1, dropped: 1}, []string{"phone"}},
		"no reason":   {http.StatusTemporaryRedirect, "", nil, counts{failed: 1, dropped: 1}, []string{"phone"}},
		"gone":        {http.StatusGone, "BadMood", nil, counts{}, nil},
		"not found":   {http.StatusNotFound, "BadMood", nil, counts{}, nil},
	} {
		t.Run(name, func(t *testing.T) {
			phone := newDevice(t, "phone")
			run(t, []device{phone}, func(f *fixture) {
				f.service.answers["phone"] = []int{c.status}
				f.wantResult(f.test(phone.Endpoint), testResult{TestOutcome: TestOutcome{Reason: c.reason}, err: c.err, took: testDelay})
				pass(24 * time.Hour)
				f.wantTold(phone, testWords)
				f.wantCounts(c.counts)
				if got := f.subscribed(); !reflect.DeepEqual(got, c.left) {
					t.Errorf("%v are subscribed, want %v", got, c.left)
				}
			})
		})
	}
}

func TestATestGoesOnlyToASavedDevice(t *testing.T) {
	phone, stranger := newDevice(t, "phone"), newDevice(t, "stranger")
	run(t, []device{phone}, func(f *fixture) {
		f.wantResult(f.test(stranger.Endpoint), testResult{err: ErrNotSubscribed})
		result := f.test(phone.Endpoint)
		if err := f.Unsubscribe(f.t.Context(), phone.Endpoint); err != nil {
			t.Fatal(err)
		}
		f.wantResult(result, testResult{err: ErrNotSubscribed, took: testDelay})
		if len(f.service.requests) != 0 {
			t.Errorf("there were %d requests", len(f.service.requests))
		}
	})
}

func TestADeviceHasOneTestAtATime(t *testing.T) {
	phone, tablet := newDevice(t, "phone"), newDevice(t, "tablet")
	run(t, []device{phone, tablet}, func(f *fixture) {
		first := f.test(phone.Endpoint)
		f.wantResult(f.test(phone.Endpoint), testResult{err: ErrTestUnderway})
		other := f.test(tablet.Endpoint)
		taken := testResult{TestOutcome: TestOutcome{IsTaken: true}, took: testDelay}
		f.wantResult(first, taken)
		f.wantResult(other, taken)
		f.wantTold(phone, testWords)
		f.wantResult(f.test(phone.Endpoint), taken)
		f.wantTold(phone, testWords, testWords)
	})
}

// While it waits, and while the push service doesn't answer.
func TestATestEndsWithTheServer(t *testing.T) {
	for _, after := range []time.Duration{time.Second, testDelay + time.Second} {
		phone, counted := newDevice(t, "phone"), &counter{}
		withStuckService(t, phone, counted, func(f *fixture, stop func()) {
			result := f.test(phone.Endpoint)
			pass(after)
			stop()
			f.wantResult(result, testResult{err: ErrStopped, took: after})
			f.wantResult(f.test(phone.Endpoint), testResult{err: ErrStopped})
			f.wantCounts(counts{})
		})
	}
}

func TestATestGivesUpOnASilentService(t *testing.T) {
	phone, counted := newDevice(t, "phone"), &counter{}
	withStuckService(t, phone, counted, func(f *fixture, _ func()) {
		f.wantResult(f.test(phone.Endpoint), testResult{err: ErrNoAnswer, took: TestTakesAtMost})
		f.wantCounts(counts{failed: 1, dropped: 1})
	})
}

// withStuckService runs a notifier whose push service never answers. stop ends it.
func withStuckService(t *testing.T, d device, counted *counter, test func(f *fixture, stop func())) {
	t.Helper()
	synctest.Test(t, func(t *testing.T) {
		database := connect(t, filepath.Join(t.TempDir(), "celadon.db"))
		defer func() { _ = database.Close() }()
		f := &fixture{Notifier: newNotifier(t, database, stuck{}, counted), t: t, counts: counted, db: database}
		if err := f.Subscribe(t.Context(), d.Subscription); err != nil {
			t.Fatal(err)
		}
		ctx, cancel := context.WithCancel(t.Context())
		done := make(chan struct{})
		go func() {
			defer close(done)
			f.Run(ctx)
		}()
		stop := func() {
			cancel()
			<-done
		}
		defer stop()
		test(f, stop)
	})
}
