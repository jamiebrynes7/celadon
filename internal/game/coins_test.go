package game

import (
	"strconv"
	"testing"
	"time"
)

// complete syncs now, with one completion now for each ID.
func (f *fixture) complete(ids ...int64) {
	f.t.Helper()
	var completions []Completion
	for _, id := range ids {
		completions = append(completions, Completion{ID: strconv.FormatInt(id, 10), At: f.now})
	}
	f.sync(completions...)
}

func (f *fixture) sync(completions ...Completion) {
	f.t.Helper()
	if err := f.SaveCompletions(f.t.Context(), f.now, completions); err != nil {
		f.t.Fatal(err)
	}
}

func (f *fixture) wantCoins(want int) {
	f.t.Helper()
	if got := f.home().Coins; got != want {
		f.t.Errorf("%d coins, want %d", got, want)
	}
}

func TestTasksEarnCoins(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.wantCoins(0)
	f.complete(1, 2, 3)
	f.wantCoins(36)
	// The balance carries over to the next day.
	f.at("2026-12-30 09:00:00")
	f.wantCoins(36)
	f.complete(4, 5, 6)
	f.wantCoins(72)
	// Coins alone bring no ticket: these are the two daily ones.
	f.wantTickets(2)
}

func TestACompletionIsPaidOnce(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.complete(1, 2, 2, 3)
	f.complete(1, 2, 3, 4)
	f.wantCoins(48)
}

func TestCompletionsFromBeforeTheFirstSyncEarnNothing(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	before := Completion{ID: "1", At: f.now.Add(-time.Second)}
	f.sync(before, Completion{ID: "2", At: f.now})
	f.wantCoins(12)
	// Also not when a much later sync looks further back.
	f.at("2026-12-31 18:00:00")
	f.restart()
	f.sync(before, Completion{ID: "3", At: f.now.Add(-24 * time.Hour)})
	f.wantCoins(24)
}
