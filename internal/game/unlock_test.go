package game

import (
	"database/sql"
	"errors"
	"fmt"
	"reflect"
	"slices"
	"testing"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
)

func cardIDs(cards []catalogue.Card) []string {
	var ids []string
	for _, c := range cards {
		ids = append(ids, c.ID)
	}
	return ids
}

// needed returns the commons and uncommons of a set.
func (f *fixture) needed(set string) []string {
	f.t.Helper()
	found, ok := f.sets.find(set)
	if !ok {
		f.t.Fatalf("no set %s", set)
	}
	return cardIDs(found.Needed())
}

// hold adds an open pack with these cards, of which some were turned over.
func (f *fixture) hold(set string, cards []string, seen int) int64 {
	f.t.Helper()
	f.held++
	var id int64
	if err := f.db.WithTx(f.t.Context(), func(q *db.Queries) error {
		found, _ := f.sets.find(set)
		row, err := q.InsertPack(f.t.Context(), db.InsertPackParams{Source: "daily", SourceKey: fmt.Sprint("held ", f.held), SetID: set, WrapperID: found.Wrappers[0].ID})
		if err != nil {
			return err
		}
		id = row.ID
		if err := q.InsertOpening(f.t.Context(), db.InsertOpeningParams{PackID: id, OpenedAt: f.now.Unix()}); err != nil {
			return err
		}
		for i, card := range cards {
			if err := q.InsertOpeningCard(f.t.Context(), db.InsertOpeningCardParams{PackID: id, Position: int64(i), CardID: card, IsNew: 1}); err != nil {
				return err
			}
		}
		return q.RaiseSeen(f.t.Context(), db.RaiseSeenParams{PackID: id, Seen: int64(seen)})
	}); err != nil {
		f.t.Fatal(err)
	}
	return id
}

// collect finishes a pack with these cards.
func (f *fixture) collect(set string, cards []string) {
	f.t.Helper()
	if err := f.Finish(f.t.Context(), f.hold(set, cards, 0)); err != nil {
		f.t.Fatal(err)
	}
}

func (f *fixture) lanes() []string {
	f.t.Helper()
	var ids []string
	for _, l := range f.home().Store.Lanes {
		ids = append(ids, l.Set.ID)
	}
	return ids
}

func (f *fixture) gifts() []string {
	f.t.Helper()
	var ids []string
	for _, p := range f.home().Waiting {
		if p.IsGift {
			ids = append(ids, p.Set.ID)
		}
	}
	return ids
}

// want checks which sets the store sells, and which ones gave a first pack that waits.
func (f *fixture) want(when string, lanes, gifts []string) {
	f.t.Helper()
	if got := f.lanes(); !slices.Equal(got, lanes) {
		f.t.Errorf("%s the store sells %v, want %v", when, got, lanes)
	}
	if got := f.gifts(); !slices.Equal(got, gifts) {
		f.t.Errorf("%s the gifts are %v, want %v", when, got, gifts)
	}
	unlocked := []string{}
	for _, p := range f.home().Sets {
		if p.IsUnlocked {
			unlocked = append(unlocked, p.Set.ID)
		}
	}
	if !slices.Equal(unlocked, lanes) {
		f.t.Errorf("%s %v are unlocked, want %v", when, unlocked, lanes)
	}
}

// r[verify store.lanes]
// r[verify store.purchase.locked]
func TestSetsUnlockOneAfterTheOther(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-31 18:00:00")
	f.want("at first", []string{"base1"}, nil)

	base1, _ := f.sets.find("base1")
	for _, r := range []catalogue.Rarity{catalogue.Rare, catalogue.RareHolo, catalogue.BasicEnergy} {
		f.collect("base1", cardIDs(base1.OfRarity(r)))
	}
	needed := f.needed("base1")
	f.collect("base1", needed[1:])
	f.want("one card short", []string{"base1"}, nil)
	if _, err := f.TakePack(t.Context(), 1, "base2", WithTicket); !errors.Is(err, ErrInvalid) {
		t.Errorf("a pack of a locked set: %v", err)
	}
	f.wantTickets(3)

	f.collect("base1", needed[:1])
	f.want("with all of Base Set", []string{"base1", "base2"}, []string{"base2"})
	p, err := f.TakePack(t.Context(), 1, "base2", WithTicket)
	if err != nil || p.Set.ID != "base2" || p.IsGift {
		t.Errorf("bought %+v (%v), want a pack of Jungle", p, err)
	}

	needed = f.needed("base2")
	f.collect("base2", needed[1:])
	f.want("one card short of Fossil", []string{"base1", "base2"}, []string{"base2"})
	f.collect("base2", needed[:1])
	f.want("with all of Jungle", []string{"base1", "base2", "base3"}, []string{"base2", "base3"})
}

func TestEveryNeededCardCounts(t *testing.T) {
	for _, set := range []string{"base1", "base2"} {
		f := newGame(t, "2026-12-29 18:00:00")
		if set == "base2" {
			f.collect("base1", f.needed("base1"))
		}
		before := f.lanes()
		needed := f.needed(set)
		for i, card := range needed {
			if got := f.lanes(); !slices.Equal(got, before) {
				t.Fatalf("%s unlocked the next set with %d of %d cards: %v", set, i, len(needed), got)
			}
			f.collect(set, []string{card})
		}
		if got := f.lanes(); len(got) != len(before)+1 {
			t.Errorf("all of %s leaves the store at %v", set, got)
		}
	}
}

func TestASetUnlocksOnceThePackIsFinished(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	needed := f.needed("base1")
	last := len(needed) - 5
	f.collect("base1", needed[:last])
	seen := func(want int) {
		t.Helper()
		if p := f.home().Sets[0]; p.Seen != want || p.Needed != 64 {
			t.Errorf("%d of %d cards seen, want %d of 64", p.Seen, p.Needed, want)
		}
	}
	seen(last)

	id := f.hold("base1", needed[last:], 0)
	f.want("with the pack open", []string{"base1"}, nil)
	seen(last)
	if err := f.MarkSeen(t.Context(), id, 2); err != nil {
		t.Fatal(err)
	}
	seen(last + 2)
	if err := f.MarkSeen(t.Context(), id, 5); err != nil {
		t.Fatal(err)
	}
	seen(64)
	f.want("with every card turned over", []string{"base1"}, nil)
	f.restart()
	f.want("after a restart in between", []string{"base1"}, nil)

	if err := f.Finish(t.Context(), id); err != nil {
		t.Fatal(err)
	}
	f.want("with the pack finished", []string{"base1", "base2"}, []string{"base2"})
	seen(64)
}

func TestTheFirstPackIsGivenOnce(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	id := f.hold("base1", f.needed("base1"), 0)
	for range 3 {
		if err := f.Finish(t.Context(), id); err != nil {
			t.Fatal(err)
		}
		f.restart()
	}
	f.collect("base1", f.needed("base1"))
	f.want("after repeats and restarts", []string{"base1", "base2"}, []string{"base2"})
	f.wantTickets(1)
	f.wantNext(1)

	gift := f.home().Waiting[0]
	f.finish(f.open(gift.ID))
	f.restart()
	f.want("once it was opened", []string{"base1", "base2"}, nil)
	f.wantWaiting(0)
}

func TestAGiftIsNoPurchase(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-31 18:00:00")
	f.buy(1, WithTicket)
	f.collect("base1", f.needed("base1"))
	f.wantNext(2)
	if lane := f.home().Store.Lanes[1]; lane.Set.ID != "base2" || lane.LastPurchase != 0 {
		t.Errorf("Jungle's lane is %+v, want one without purchases", lane)
	}
	f.buy(2, WithTicket)
	f.wantNext(3)
	f.wantTickets(1)
}

// A set may be added long after the one before it was complete.
func TestTheStartUnlocksWhatIsDue(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	all := f.sets
	f.only = all[:1]
	f.restart()
	f.collect("base1", cardIDs(all[0].Needed()))
	f.want("without another set", []string{"base1"}, nil)

	f.only = all[:2]
	f.restart()
	f.want("with Jungle", []string{"base1", "base2"}, []string{"base2"})
	f.collect("base2", cardIDs(all[1].Needed()))

	f.only = nil
	f.restart()
	f.want("with Fossil", []string{"base1", "base2", "base3"}, []string{"base2", "base3"})
	front := laneIDs(f.home().Store)
	f.restart()
	f.want("after another start", []string{"base1", "base2", "base3"}, []string{"base2", "base3"})
	if again := laneIDs(f.home().Store); !reflect.DeepEqual(again, front) {
		t.Errorf("a restart changed the lanes from %v to %v", front, again)
	}
}

// If the gift can't be given, the pack isn't finished either.
func TestFinishingAndUnlockingAreOne(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	id := f.hold("base1", f.needed("base1"), 0)
	f.exec("CREATE TRIGGER broken BEFORE INSERT ON packs BEGIN SELECT RAISE(ABORT, 'broken'); END")
	if err := f.Finish(t.Context(), id); err == nil {
		t.Fatal("finishing worked without the gift")
	}
	if row, err := f.db.GetOpening(t.Context(), id); err != nil || row.Opening.FinishedAt != (sql.NullInt64{}) {
		t.Errorf("the pack is %+v (%v), want it unfinished", row.Opening, err)
	}
	f.exec("DROP TRIGGER broken")
	f.finish(Opening{PackID: id})
	f.want("after another try", []string{"base1", "base2"}, []string{"base2"})
}

func TestAHoloAndItsRareAreCollectedApart(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	jungle, _ := f.sets.find("base2")
	holo := jungle.OfRarity(catalogue.RareHolo)[0]
	i := slices.IndexFunc(jungle.OfRarity(catalogue.Rare), func(c catalogue.Card) bool { return c.Name == holo.Name })
	rare := jungle.OfRarity(catalogue.Rare)[i]
	f.collect("base2", []string{holo.ID})
	if err := f.db.WithTx(t.Context(), func(q *db.Queries) error {
		pulled, err := appraise(t.Context(), q, []catalogue.Card{rare, holo})
		if err != nil {
			return err
		}
		if !pulled[0].IsNew || pulled[1].IsNew || pulled[1].Coins != 15 {
			t.Errorf("with the holo %s, the pack gives %+v", holo.Name, pulled)
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
}
