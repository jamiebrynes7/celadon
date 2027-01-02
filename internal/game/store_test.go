package game

import (
	"errors"
	"reflect"
	"sync"
	"testing"
)

// front is the pack in front of a set's lane.
func (f *fixture) front(set string) string {
	f.t.Helper()
	for _, l := range f.home().Store.Lanes {
		if l.Set.ID == set {
			return l.Wrapper.ID
		}
	}
	f.t.Fatalf("no lane of %s", set)
	return ""
}

func (f *fixture) wantNext(want int64) {
	f.t.Helper()
	if got := f.home().Store.NextPurchase; got != want {
		f.t.Errorf("the next purchase is %d, want %d", got, want)
	}
}

// buy takes the pack in front of Base Set's lane as the purchase with the number.
func (f *fixture) buy(number int64, payment Payment) Pack {
	f.t.Helper()
	p, err := f.TakePack(f.t.Context(), number, "base1", payment)
	if err != nil {
		f.t.Fatal(err)
	}
	return p
}

// r[verify store.front.stays]
func TestTheStoreStaysAsItIs(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.collect("base1", f.needed("base1"))
	before := f.home().Store
	if len(before.Lanes) != 2 || before.NextPurchase != 1 || before.CoinPrice != 60 {
		t.Fatalf("the store is %+v", before)
	}
	for range 10 {
		f.restart()
		if again := f.home().Store; !reflect.DeepEqual(laneIDs(again), laneIDs(before)) {
			t.Fatalf("after a restart the lanes are %v, were %v", laneIDs(again), laneIDs(before))
		}
	}
}

func laneIDs(s Store) []string {
	var ids []string
	for _, l := range s.Lanes {
		ids = append(ids, l.Set.ID+" "+l.Wrapper.ID)
	}
	return ids
}

// r[verify store.front.is-sold]
func TestThePackInFrontIsTheOneYouGet(t *testing.T) {
	f := newGame(t, "2026-01-01 18:00:00")
	f.at("2026-04-10 18:00:00")
	f.collect("base1", f.needed("base1"))
	next := map[string]map[string]int{"base1": {}, "base2": {}}
	for i := range 100 {
		set, other := "base1", "base2"
		if i%3 == 0 {
			set, other = other, set
		}
		front, beside := f.front(set), f.front(other)
		p, err := f.TakePack(t.Context(), int64(i+1), set, WithTicket)
		if err != nil {
			t.Fatal(err)
		}
		if p.Set.ID != set || p.Wrapper.ID != front {
			t.Errorf("got %s %s, but %s %s was in front", p.Set.ID, p.Wrapper.ID, set, front)
		}
		if f.front(other) != beside {
			t.Error("taking a pack changed another lane")
		}
		next[set][f.front(set)]++
	}
	// Each wrapper comes about 22 times in Base Set and 11 times in Jungle.
	for set, least := range map[string]int{"base1": 10, "base2": 4} {
		found, _ := f.sets.find(set)
		for _, w := range found.Wrappers {
			if next[set][w.ID] < least {
				t.Errorf("%s came %d times in 100", w.ID, next[set][w.ID])
			}
		}
	}
	f.wantTickets(0)
	// And the first pack of Jungle, which was a gift.
	f.wantWaiting(101)
}

// r[verify store.front.identity]
func TestALaneKnowsItsLastPurchase(t *testing.T) {
	f := newGame(t, "2026-01-01 18:00:00")
	f.at("2026-01-10 18:00:00")
	f.collect("base1", f.needed("base1"))
	want := map[string]int64{"base1": 0, "base2": 0}
	for i, set := range []string{"", "base1", "base1", "base2", "base1"} {
		if set != "" {
			if _, err := f.TakePack(t.Context(), int64(i), set, WithTicket); err != nil {
				t.Fatal(err)
			}
			want[set] = int64(i)
		}
		for _, l := range f.home().Store.Lanes {
			if l.LastPurchase != want[l.Set.ID] {
				t.Errorf("after purchase %d the last one of %s is %d, want %d", i, l.Set.ID, l.LastPurchase, want[l.Set.ID])
			}
		}
	}
}

// r[verify store.purchase.price]
// r[verify store.purchase.unaffordable]
func TestPayingWithATicket(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.complete(1, 2, 3, 4, 5)
	f.buy(1, WithTicket)
	f.wantTickets(0)
	f.wantCoins(60)

	front := f.front("base1")
	if _, err := f.TakePack(t.Context(), 2, "base1", WithTicket); !errors.Is(err, ErrNoTicket) {
		t.Errorf("without a ticket: %v", err)
	}
	f.wantNext(2)
	f.wantWaiting(1)
	if f.front("base1") != front {
		t.Error("a purchase that was refused changed the lane")
	}
}

// r[verify store.purchase.price]
// r[verify store.purchase.unaffordable]
func TestPayingWithCoins(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.complete(1, 2, 3, 4)
	if _, err := f.TakePack(t.Context(), 1, "base1", WithCoins); !errors.Is(err, ErrTooFewCoins) {
		t.Errorf("48 coins buy a pack (%v)", err)
	}
	f.wantCoins(48)
	f.wantWaiting(0)

	f.complete(5, 6)
	f.buy(1, WithCoins)
	f.wantCoins(12)
	f.wantTickets(1)
	f.wantWaiting(1)
}

// r[verify store.purchase.atomic]
func TestAPurchaseIsSavedAsAWholeOrNotAtAll(t *testing.T) {
	for _, payment := range []Payment{WithTicket, WithCoins} {
		f := newGame(t, "2026-12-29 18:00:00")
		f.complete(1, 2, 3, 4, 5)
		front := f.front("base1")
		// The next pack in front is saved last.
		f.exec("CREATE TRIGGER broken BEFORE UPDATE ON lanes BEGIN SELECT RAISE(ABORT, 'broken'); END")
		if _, err := f.TakePack(t.Context(), 1, "base1", payment); err == nil {
			t.Fatal("a purchase worked without a next pack")
		}
		f.wantTickets(1)
		f.wantCoins(60)
		f.wantWaiting(0)
		f.wantNext(1)
		if f.front("base1") != front {
			t.Error("a purchase that failed changed the lane")
		}
		f.exec("DROP TRIGGER broken")
		f.buy(1, payment)
	}
}

// r[verify store.purchase.number]
func TestPurchasesShareOneNumber(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2027-01-10 18:00:00")
	f.packPrice = 1
	f.restart()
	f.complete(1)
	// Two digits, because the numbers are stored as text.
	for number := range int64(12) {
		f.wantNext(number + 1)
		f.buy(number+1, []Payment{WithTicket, WithCoins}[number%2])
	}
	f.wantNext(13)
	f.wantTickets(7)
	f.wantCoins(6)
}

// r[verify store.purchase.repeat]
func TestARepeatedPurchaseGivesTheSamePack(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-30 18:00:00")
	f.complete(1, 2, 3, 4, 5)
	first := f.buy(1, WithTicket)
	second := f.buy(2, WithCoins)
	want := laneIDs(f.home().Store)
	for range 3 {
		if again := f.buy(1, WithTicket); !reflect.DeepEqual(again, first) {
			t.Errorf("asked again, purchase 1 gave %v, not %v", again, first)
		}
		// Even though there are too few coins for another.
		if again := f.buy(2, WithCoins); !reflect.DeepEqual(again, second) {
			t.Errorf("asked again, purchase 2 gave %v, not %v", again, second)
		}
	}
	f.open(first.ID)
	f.buy(1, WithTicket)
	f.wantTickets(1)
	f.wantCoins(0)
	f.wantWaiting(1)
	f.wantNext(3)
	if got := laneIDs(f.home().Store); !reflect.DeepEqual(got, want) {
		t.Errorf("repeating changed the lanes from %v to %v", want, got)
	}
}

// r[verify store.purchase.taken]
func TestAUsedNumberTakesNoPackOfAnotherSet(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-30 18:00:00")
	f.buy(1, WithTicket)
	// Another device still shows the store as it was before that.
	if p, err := f.TakePack(t.Context(), 1, "base2", WithTicket); !errors.Is(err, ErrTaken) {
		t.Errorf("the used number gave %v (%v)", p, err)
	}
	f.wantTickets(1)
	f.wantWaiting(1)
}

// r[verify store.purchase.skipped]
// r[verify store.purchase.locked]
func TestRequestsThatCantBeRight(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	for _, c := range []struct {
		number  int64
		set     string
		payment Payment
	}{
		{-1, "base1", WithTicket}, {0, "base1", WithTicket}, {2, "base1", WithTicket}, {99, "base1", WithTicket},
		{1, "base99", WithTicket}, {1, "", WithTicket}, {1, "base1", "promise"}, {1, "base1", ""},
	} {
		if _, err := f.TakePack(t.Context(), c.number, c.set, c.payment); !errors.Is(err, ErrInvalid) {
			t.Errorf("%+v gives %v", c, err)
		}
	}
	f.wantTickets(1)
	f.wantWaiting(0)
}

// r[verify store.purchase.simultaneous]
func TestSimultaneousPurchases(t *testing.T) {
	// With more than one connection to the database, a single try goes well most of the time.
	for range 20 {
		f := newGame(t, "2026-12-29 18:00:00")
		f.at("2026-12-31 18:00:00")
		f.complete(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
		var got [8]Pack
		var all sync.WaitGroup
		for i := range got {
			all.Go(func() {
				var err error
				if got[i], err = f.TakePack(t.Context(), 1, "base1", []Payment{WithTicket, WithCoins}[i%2]); err != nil {
					t.Error(err)
				}
			})
		}
		all.Wait()
		for _, p := range got {
			if !reflect.DeepEqual(p, got[0]) {
				t.Errorf("one purchase gave %v and %v", p, got[0])
			}
		}
		f.wantWaiting(1)
		f.wantNext(2)
		if h := f.home(); (h.Tickets != 2 || h.Coins != 120) && (h.Tickets != 3 || h.Coins != 60) {
			t.Errorf("%d tickets and %d coins are left, so it wasn't paid once", h.Tickets, h.Coins)
		}
	}
}

// r[verify store.price.past]
func TestNewPricesLeaveOldOnesAlone(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.complete(1, 2, 3, 4, 5, 6)
	f.buy(1, WithCoins)
	f.wantCoins(12)

	f.coinsPerTask, f.packPrice = 20, 30
	f.restart()
	f.complete(1, 2, 3, 4, 5, 6)
	f.wantCoins(12)
	f.complete(7)
	f.buy(2, WithCoins)
	f.wantCoins(2)
}
