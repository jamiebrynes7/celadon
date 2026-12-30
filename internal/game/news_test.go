package game

import (
	"context"
	"reflect"
	"testing"

	"github.com/jamiebrynes7/celadon/internal/db"
)

// wantNews checks what the player was told since the last check.
func (f *fixture) wantNews(want ...string) {
	f.t.Helper()
	if got := f.news; !reflect.DeepEqual(got, want) {
		f.t.Errorf("at %s the news was %q, want %q", f.now.In(f.london), got, want)
	}
	f.news = nil
}

func TestTicketsAreNews(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.wantNews("1 tickets")
	f.restart()
	f.at("2026-12-30 04:59:59")
	f.wantNews()
	f.at("2026-12-30 05:00:00")
	f.wantNews("1 tickets")
	// The server was down for three days, and grants at its start.
	f.now = f.now.AddDate(0, 0, 3)
	f.restart()
	f.wantNews("3 tickets")
}

func TestCoinsForAnotherPackAreNews(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.news = nil
	f.complete(1, 2, 3, 4)
	f.wantNews()
	f.complete(5)
	f.wantCoins(60)
	f.wantNews("1 packs")
	// Reading the same tasks again earns nothing.
	f.complete(4, 5)
	f.wantNews()
	f.complete(6, 7, 8, 9)
	f.wantNews()
	// 72 coins at once pass two multiples, but are one piece of news.
	f.complete(10, 11, 12, 13, 14, 15)
	f.wantCoins(180)
	f.wantNews("3 packs")
	// Spending is none, and earning the coins again is.
	f.buy(1, WithCoins)
	f.wantNews()
	f.complete(16, 17, 18, 19, 20)
	f.wantNews("3 packs")
}

func TestCoinsFromDuplicatesAreNoNews(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.complete(1, 2, 3, 4)
	f.at("2027-02-28 18:00:00")
	f.news = nil
	for f.home().Coins < 60 {
		f.finish(f.open())
	}
	f.wantNews()
	// They count towards the balance.
	for id := int64(5); f.home().Coins < 120; id++ {
		f.wantNews()
		f.complete(id)
	}
	f.wantNews("2 packs")
}

func TestOnlyWhatIsSavedIsNews(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.news = nil
	err := f.earnAway(t.Context(), func(q *db.Queries) error {
		if err := q.EarnCoins(t.Context(), db.EarnCoinsParams{Source: "test", SourceKey: "1", Amount: 60}); err != nil {
			return err
		}
		return context.Canceled
	})
	if err == nil {
		t.Error("earning worked")
	}
	f.wantCoins(0)
	f.wantNews()
}
