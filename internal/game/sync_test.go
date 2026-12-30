package game

import (
	"testing"
	"time"
)

func TestTodoistSync(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	var synced time.Time
	want := func(at string, isStale bool) {
		t.Helper()
		f.at(at)
		got, ok, err := f.TodoistSync(t.Context())
		if err != nil || !ok || got.IsStale != isStale || !got.SyncedAt.Equal(synced) {
			t.Errorf("at %s the sync is %+v (%v), want one of %s, stale %t", at, got, err, synced, isStale)
		}
	}
	// The first one gets a moment.
	want("2026-12-29 18:00:00", false)
	want("2026-12-29 18:02:00", false)
	want("2026-12-29 18:02:01", true)
	f.sync()
	synced = f.now
	want("2026-12-29 18:02:01", false)
	want("2026-12-29 19:02:01", false)
	want("2026-12-29 19:02:02", true)
	// A restart doesn't hide that the last one is old.
	f.restart()
	want("2026-12-29 19:02:02", true)
}

func TestWithoutTodoist(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.complete(1, 2, 3, 4, 5)
	f.withoutTodoist = true
	f.restart()
	if status, ok, err := f.TodoistSync(t.Context()); ok || err != nil {
		t.Errorf("the sync is %+v (%v), want none", status, err)
	}
	f.buy(1, WithCoins)
	f.wantCoins(0)
}
