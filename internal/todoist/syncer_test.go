package todoist

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/game"
)

const (
	me       = "2671355"
	taskName = "Buy a birthday present"
)

// eventID is the nth ID of the size that Todoist uses, 37 digits.
func eventID(n int) json.Number {
	return json.Number(fmt.Sprintf("217432155764186666348591399%010d", n))
}

type activity struct {
	id        json.Number // empty for none
	at        time.Time
	initiator string // empty for none
}

// fakeTodoist answers like Todoist does, two events to a page, the newest first.
type fakeTodoist struct {
	t      *testing.T
	events []activity
	// status is what it fails with, or 0.
	status int
	// failsAt is the page that fails, from 1, or 0.
	failsAt int
	reads   []time.Time
}

// done records completions by the user now, with the IDs eventID gives these numbers.
func (f *fakeTodoist) done(ns ...int) {
	for _, n := range ns {
		f.events = append(f.events, activity{id: eventID(n), at: time.Now(), initiator: me})
	}
}

// RoundTrip needs no network, so that synctest can move the clock.
func (f *fakeTodoist) RoundTrip(r *http.Request) (*http.Response, error) {
	rec := httptest.NewRecorder()
	f.serve(rec, r)
	return rec.Result(), nil
}

func (f *fakeTodoist) serve(w http.ResponseWriter, r *http.Request) {
	if r.Header.Get("Authorization") != "Bearer secret" {
		w.WriteHeader(http.StatusUnauthorized)
		return
	}
	if f.status != 0 {
		http.Error(w, taskName, f.status)
		return
	}
	q := r.URL.Query()
	switch r.URL.Path {
	case "/api/v1/user":
		_, _ = fmt.Fprintf(w, `{"id":%q,"full_name":"Someone"}`, me)
		return
	case "/api/v1/activities":
	default:
		f.t.Errorf("unexpected request %s", r.URL)
		return
	}
	if q.Get("object_event_types") != `["item:completed"]` || q.Get("initiator_id") != me || q.Has("initiator_id_null") || q.Get("limit") != "200" {
		f.t.Errorf("unexpected request %s", r.URL)
	}
	since, err := time.Parse(time.RFC3339, q.Get("date_from"))
	if err != nil {
		f.t.Error(err)
	}
	page := 1
	if cursor := q.Get("cursor"); cursor != "" {
		page, _ = strconv.Atoi(cursor)
	} else {
		f.reads = append(f.reads, since)
	}
	if page == f.failsAt {
		w.WriteHeader(http.StatusBadGateway)
		return
	}

	var found []map[string]any
	for i := len(f.events) - 1; i >= 0; i-- {
		e := f.events[i]
		if e.at.Before(since) {
			continue
		}
		event := map[string]any{
			"id": nil, "initiator_id": nil, "object_type": "item", "event_type": "completed", "object_id": "6XGgmFVcrG5RRjVr",
			"event_date": e.at.UTC().Format("2006-01-02T15:04:05.000000Z"), "extra_data": map[string]any{"content": taskName},
		}
		if e.id != "" {
			event["id"] = e.id
		}
		if e.initiator != "" {
			event["initiator_id"] = e.initiator
		}
		found = append(found, event)
	}
	from, to := min(2*(page-1), len(found)), min(2*page, len(found))
	answer := map[string]any{"results": found[from:to], "next_cursor": nil}
	if to < len(found) {
		answer["next_cursor"] = strconv.Itoa(page + 1)
	}
	_ = json.NewEncoder(w).Encode(answer)
}

type recorder struct {
	started, synced time.Time
	failures        int
}

func (r *recorder) TodoistStarted(at time.Time) { r.started = at }
func (r *recorder) TodoistSynced(at time.Time)  { r.synced = at }
func (r *recorder) TodoistSyncFailed()          { r.failures++ }

func (r *recorder) PackDrawn() {}

type fixture struct {
	t       *testing.T
	todoist *fakeTodoist
	game    *game.Game
	metrics *recorder
	*Syncer
	log *bytes.Buffer
}

// play runs a test in a bubble of its own, with a real game that nothing was synced to yet.
func play(t *testing.T, test func(f *fixture)) {
	synctest.Test(t, func(t *testing.T) {
		f := &fixture{t: t, todoist: &fakeTodoist{t: t}, metrics: &recorder{}, log: &bytes.Buffer{}}
		old := slog.Default()
		slog.SetDefault(slog.New(slog.NewTextHandler(f.log, &slog.HandlerOptions{Level: slog.LevelDebug})))
		t.Cleanup(func() { slog.SetDefault(old) })

		set, err := catalogue.Base1()
		if err != nil {
			t.Fatal(err)
		}
		database, err := db.Connect(t.Context(), filepath.Join(t.TempDir(), "celadon.db"))
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = database.Close() }()
		f.game = game.New(game.Config{
			DB: database, Sets: []*catalogue.Set{set}, Rand: rand.NewPCG(1, 1), Now: time.Now, Location: time.UTC, CoinsPerTask: 1, PackPrice: 5, HasTodoist: true, Metrics: f.metrics,
		})
		if err := f.game.UnlockSets(t.Context()); err != nil {
			t.Fatal(err)
		}
		f.connect("secret")
		test(f)
		if strings.Contains(f.log.String(), taskName) {
			t.Errorf("a task's name was logged: %s", f.log)
		}
	})
}

func (f *fixture) connect(token string) {
	client := NewClient("https://todoist.test", token, &http.Client{Transport: f.todoist})
	f.Syncer = NewSyncer(client, f.game, f.metrics)
}

// want checks how many completions were paid for. Each earns one coin.
func (f *fixture) want(paid int) {
	f.t.Helper()
	home, err := f.game.Home(f.t.Context())
	if err != nil {
		f.t.Fatal(err)
	}
	if home.Coins != paid {
		f.t.Errorf("%d completions were paid for, want %d", home.Coins, paid)
	}
}

func TestSync(t *testing.T) {
	play(t, func(f *fixture) {
		ctx := f.t.Context()
		f.todoist.done(1, 2, 3)
		time.Sleep(time.Hour)
		f.Sync(ctx)
		f.want(0)

		// 101 and 102 are of the same task, which was reopened or recurs.
		time.Sleep(time.Minute)
		f.todoist.done(101, 102, 103)
		f.Sync(ctx)
		f.want(3)
		f.Sync(ctx)
		f.want(3)
		f.todoist.done(104, 105, 106, 107)
		f.Sync(ctx)
		f.want(7)
		if f.metrics.failures != 0 || !f.metrics.synced.Equal(time.Now()) {
			f.t.Errorf("metrics are %+v", f.metrics)
		}
	})
}

func TestIDsAreKeptToTheLastDigit(t *testing.T) {
	play(t, func(f *fixture) {
		f.Sync(f.t.Context())
		now := time.Now()
		f.todoist.events = []activity{{"2174321557641866663485913999057240649", now, me}}
		f.Sync(f.t.Context())
		f.want(1)
		f.Sync(f.t.Context())
		f.want(1)
		f.todoist.events = append(f.todoist.events, activity{"2174321557641866663485913999057240648", now, me})
		f.Sync(f.t.Context())
		f.want(2)
	})
}

func TestAnIDThatIsNotAWholeNumberFailsTheRead(t *testing.T) {
	for _, id := range []json.Number{"2.174321557641867e36", "2174321557641867E21", "1.5"} {
		t.Run(id.String(), func(t *testing.T) {
			play(t, func(f *fixture) {
				f.Sync(f.t.Context())
				f.todoist.done(1)
				f.todoist.events = append(f.todoist.events, activity{id, time.Now(), me})
				f.Sync(f.t.Context())
				f.want(0)
				if f.metrics.failures != 1 {
					f.t.Errorf("%d failures, want 1", f.metrics.failures)
				}
			})
		})
	}
}

func TestOnlyTheUsersOwnCompletionsCount(t *testing.T) {
	play(t, func(f *fixture) {
		f.Sync(f.t.Context())
		now := time.Now()
		f.todoist.events = []activity{{eventID(1), now, me}, {eventID(2), now, "someone else"}, {eventID(3), now, ""}, {"", now, me}, {"", now, me}}
		f.Sync(f.t.Context())
		f.Sync(f.t.Context())
		f.want(2)
		if got := strings.Count(f.log.String(), "level=WARN"); got != 1 || !strings.Contains(f.log.String(), "count=2") {
			f.t.Errorf("want one warning about 2 completions without an ID, got %s", f.log)
		}
		// One that takes the place of another is new all the same.
		f.todoist.events = []activity{{eventID(1), now, me}, {eventID(3), now, ""}, {"", now, me}, {"", now.Add(time.Second), me}}
		f.Sync(f.t.Context())
		if got := strings.Count(f.log.String(), "level=WARN"); got != 2 || !strings.Contains(f.log.String(), "count=1") {
			f.t.Errorf("want a second warning, about 1 completion, got %s", f.log)
		}
	})
}

func TestAReadThatFailsHalfwaySavesNothing(t *testing.T) {
	play(t, func(f *fixture) {
		f.Sync(f.t.Context())
		first := time.Now()
		time.Sleep(time.Minute)
		f.todoist.done(1, 2, 3, 4, 5, 6)
		f.todoist.failsAt = 3
		f.Sync(f.t.Context())
		f.want(0)
		if at, err := f.game.CompletionsSyncedAt(f.t.Context()); err != nil || !at.Equal(first) || f.metrics.failures != 1 {
			f.t.Errorf("synced at %s, want %s, %d failures (%v)", at, first, f.metrics.failures, err)
		}
		f.todoist.failsAt = 0
		f.Sync(f.t.Context())
		f.want(6)
	})
}

func TestAnOutageIsCaughtUpWith(t *testing.T) {
	play(t, func(f *fixture) {
		f.Sync(f.t.Context())
		last := time.Now()
		f.todoist.status = http.StatusServiceUnavailable
		for day := range 30 {
			time.Sleep(24 * time.Hour)
			f.todoist.done(day)
			f.Sync(f.t.Context())
		}
		f.want(0)
		f.todoist.status = 0
		f.Sync(f.t.Context())
		f.want(30)
		if got, want := f.todoist.reads[len(f.todoist.reads)-1], last.Add(-lookBack); !got.Equal(want) {
			f.t.Errorf("read from %s, want %s", got, want)
		}
	})
}

func TestTheFirstSyncThatWorksIsTheStart(t *testing.T) {
	play(t, func(f *fixture) {
		f.connect("wrong")
		f.Sync(f.t.Context())
		if f.metrics.failures != 1 {
			f.t.Error("a wrong token isn't a failure")
		}
		f.todoist.done(1)
		time.Sleep(time.Hour)
		f.connect("secret")
		f.Sync(f.t.Context())
		f.todoist.done(2)
		f.Sync(f.t.Context())
		f.want(1)
	})
}

func TestRun(t *testing.T) {
	play(t, func(f *fixture) {
		run := func(d time.Duration) {
			ctx, cancel := context.WithTimeout(f.t.Context(), d)
			defer cancel()
			f.Run(ctx)
		}
		start := time.Now()
		f.todoist.status = http.StatusServiceUnavailable
		run(time.Minute)
		if !f.metrics.started.Equal(start) {
			f.t.Errorf("without a sync the last one is %s, want the start %s", f.metrics.started, start)
		}

		f.todoist.status = 0
		synced := time.Now()
		run(16 * time.Minute)
		if got := len(f.todoist.reads); got != 4 {
			f.t.Errorf("read %d times in 16 minutes, want 4", got)
		}

		// A restart doesn't make the last sync look newer than it is.
		f.todoist.status = http.StatusServiceUnavailable
		time.Sleep(time.Hour)
		run(time.Minute)
		if want := synced.Add(15 * time.Minute); !f.metrics.started.Equal(want) {
			f.t.Errorf("after a restart the last sync is %s, want %s", f.metrics.started, want)
		}
	})
}
