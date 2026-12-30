package game

import (
	"errors"
	"slices"
	"testing"

	"github.com/jamiebrynes7/celadon/internal/db"
)

func (f *fixture) binder() map[string]Pocket {
	f.t.Helper()
	set, pockets, err := f.Binder(f.t.Context(), "base1")
	if err != nil {
		f.t.Fatal(err)
	}
	if len(pockets) != len(set.Cards) {
		f.t.Fatalf("%d pockets for %d cards", len(pockets), len(set.Cards))
	}
	cards := map[string]Pocket{}
	owned := 0
	for i, p := range pockets {
		if p.Card != set.Cards[i] {
			f.t.Fatalf("pocket %d is for %+v, want %+v", i, p.Card, set.Cards[i])
		}
		if p.Pulls != nil {
			owned++
		}
		cards[p.ID] = p
	}
	shelf, err := f.Collection(f.t.Context())
	if err != nil {
		f.t.Fatal(err)
	}
	if len(shelf) != 3 || shelf[0].Owned != owned || shelf[1].Owned != 0 || !shelf[0].CanOpen {
		f.t.Errorf("the shelf is %+v, but the binder has %d cards", shelf, owned)
	}
	return cards
}

// pull saves a pack with these cards, opened at the fixture's time, as if they had been drawn.
func (f *fixture) pull(ids ...string) Opening {
	f.t.Helper()
	set, _ := f.sets.find("base1")
	o := Opening{PackID: f.take().ID, Set: set}
	err := f.db.WithTx(f.t.Context(), func(q *db.Queries) error {
		had, err := q.ListOwnedCards(f.t.Context())
		if err != nil {
			return err
		}
		for _, id := range ids {
			card, ok := set.Card(id)
			if !ok {
				f.t.Fatalf("no card %s", id)
			}
			isNew := true
			for _, h := range had {
				isNew = isNew && h != id
			}
			o.Cards = append(o.Cards, PulledCard{Card: card, IsNew: isNew})
		}
		return save(f.t.Context(), q, o, f.now)
	})
	if err != nil {
		f.t.Fatal(err)
	}
	return o
}

func (f *fixture) see(o Opening, n int) {
	f.t.Helper()
	if err := f.MarkSeen(f.t.Context(), o.PackID, n); err != nil {
		f.t.Fatal(err)
	}
}

func (f *fixture) wantOwned(cards map[string]Pocket, want map[string]int) {
	f.t.Helper()
	for id, p := range cards {
		count := 0
		if p.Pulls != nil {
			count = p.Pulls.Count
		}
		if count != want[id] {
			f.t.Errorf("%s was pulled %d times, want %d", id, count, want[id])
		}
	}
}

func TestBinderHasOnlyWhatWasTurnedOver(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2027-01-05 12:00:00")
	f.wantOwned(f.binder(), nil)

	a := f.pull("base1-4", "base1-5", "base1-6")
	f.wantOwned(f.binder(), nil)
	f.see(a, 1)
	f.wantOwned(f.binder(), map[string]int{"base1-4": 1})

	// A second copy that is still face down doesn't count either.
	b := f.pull("base1-7", "base1-4")
	f.see(b, 1)
	f.wantOwned(f.binder(), map[string]int{"base1-4": 1, "base1-7": 1})

	// Skipping to the end finishes a pack without its cards being seen one by one.
	f.finish(b)
	f.wantOwned(f.binder(), map[string]int{"base1-4": 2, "base1-7": 1})
	f.finish(a)
	f.wantOwned(f.binder(), map[string]int{"base1-4": 2, "base1-5": 1, "base1-6": 1, "base1-7": 1})
}

func TestBinderDatesAreThoseOfTheFirstPack(t *testing.T) {
	f := newGame(t, "2027-06-29 18:00:00")
	f.at("2027-07-01 00:30:00")
	a := f.pull("base1-4", "base1-5")
	f.see(a, 1)
	f.at("2027-07-03 12:00:00")
	f.finish(f.pull("base1-4", "base1-5"))

	first := func(id string) string { return f.binder()[id].Pulls.FirstOpenedAt.Format("2006-01-02 15:04") }
	// It was still June 30 in UTC.
	if got := first("base1-4"); got != "2027-07-01 00:30" {
		t.Errorf("the first copy is from %s", got)
	}
	if got := first("base1-5"); got != "2027-07-03 12:00" {
		t.Errorf("a card is from %s, which gives away that an earlier pack has one", got)
	}
	f.finish(a)
	if got := first("base1-5"); got != "2027-07-01 00:30" {
		t.Errorf("once the earlier pack is finished, its card is from %s", got)
	}
}

func TestBinderMarksWhatTheLastFinishedPackBrought(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2027-01-05 12:00:00")
	wantNew := func(want ...string) {
		t.Helper()
		cards := f.binder()
		for id, p := range cards {
			isWanted := false
			for _, w := range want {
				isWanted = isWanted || w == id
			}
			if isNew := p.Pulls != nil && p.Pulls.IsNew; isNew != isWanted {
				t.Errorf("%s is new: %v, want %v", id, isNew, isWanted)
			}
		}
	}

	a := f.pull("base1-4", "base1-5")
	f.see(a, 2)
	wantNew()
	f.finish(a)
	wantNew("base1-4", "base1-5")

	b := f.pull("base1-5", "base1-6")
	f.see(b, 2)
	wantNew("base1-4", "base1-5")
	f.at("2027-01-05 12:00:01")
	f.finish(b)
	wantNew("base1-6")

	// The first copy of base1-7 is still face down. Its second must look like any new card.
	hidden := f.pull("base1-7", "base1-8")
	f.at("2027-01-05 12:00:02")
	f.finish(f.pull("base1-7", "base1-4"))
	wantNew("base1-7")
	// Nor may a third copy change that.
	f.see(f.pull("base1-7"), 1)
	wantNew("base1-7")
	f.at("2027-01-05 12:00:03")
	f.finish(hidden)
	wantNew("base1-7", "base1-8")
}

func TestTheBinderOfALockedSetStaysShut(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	want := func(when string, open ...string) {
		t.Helper()
		shelf, err := f.Collection(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		for _, s := range shelf {
			isOpen := slices.Contains(open, s.Set.ID)
			if s.CanOpen != isOpen {
				t.Errorf("%s: %s can be opened: %v", when, s.Set.ID, s.CanOpen)
			}
			set, pockets, err := f.Binder(t.Context(), s.Set.ID)
			if isOpen && (err != nil || set != s.Set || len(pockets) != len(set.Cards)) {
				t.Errorf("%s: the binder of %s has %d pockets, error %v", when, s.Set.ID, len(pockets), err)
			}
			if !isOpen && (!errors.Is(err, ErrNotFound) || set != nil || pockets != nil) {
				t.Errorf("%s: the binder of %s is %v with %d pockets, error %v", when, s.Set.ID, set, len(pockets), err)
			}
		}
	}

	want("at first", "base1")
	last := f.hold("base1", f.needed("base1"), 64)
	want("with the last pack still open", "base1")
	f.finish(Opening{PackID: last})
	want("with every common and uncommon", "base1", "base2")
	f.collect("base2", f.needed("base2"))
	want("with those of Jungle too", "base1", "base2", "base3")
}

func TestBinderOfAnUnknownSet(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	if _, _, err := f.Binder(t.Context(), "base9"); !errors.Is(err, ErrNotFound) {
		t.Errorf("the error is %v", err)
	}
}
