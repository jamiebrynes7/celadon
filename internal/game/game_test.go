package game

import (
	"context"
	"errors"
	"fmt"
	"math/rand/v2"
	"path/filepath"
	"reflect"
	"sync"
	"testing"
	"testing/synctest"
	"time"
	_ "time/tzdata"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
)

type fixture struct {
	*Game
	t      *testing.T
	path   string
	db     *db.DB
	now    time.Time
	london *time.Location
	drawn  int
	// These take effect at the next start.
	coinsPerTask, packPrice int
	withoutTodoist          bool
	// luck is what decides the packs, or nil for a seeded source.
	luck rand.Source
	// only are the sets there are, or nil for all of them.
	only []*catalogue.Set
	// held counts the packs that hold made.
	held int
	// news is what the player was told.
	news []string
}

func (f *fixture) PackDrawn() { f.drawn++ }

func (f *fixture) TicketsCame(tickets int) {
	f.news = append(f.news, fmt.Sprintf("%d tickets", tickets))
}
func (f *fixture) PacksInReach(packs int) { f.news = append(f.news, fmt.Sprintf("%d packs", packs)) }

// newGame starts a new game at a time in London.
func newGame(t *testing.T, at string) *fixture {
	t.Helper()
	london, err := time.LoadLocation("Europe/London")
	if err != nil {
		t.Fatal(err)
	}
	f := &fixture{t: t, path: filepath.Join(t.TempDir(), "celadon.db"), london: london, coinsPerTask: 12, packPrice: 60}
	f.at(at)
	f.start()
	t.Cleanup(func() { _ = f.db.Close() })
	return f
}

func (f *fixture) start() {
	f.t.Helper()
	sets, err := catalogue.Sets()
	if err != nil {
		f.t.Fatal(err)
	}
	if f.only != nil {
		sets = f.only
	}
	if f.db, err = db.Connect(f.t.Context(), f.path); err != nil {
		f.t.Fatal(err)
	}
	luck := f.luck
	if luck == nil {
		luck = rand.NewPCG(1, 1)
	}
	f.Game = New(Config{DB: f.db, Sets: sets, Rand: luck, Now: func() time.Time { return f.now }, Location: f.london, CoinsPerTask: f.coinsPerTask, PackPrice: f.packPrice, HasTodoist: !f.withoutTodoist, Metrics: f, News: f})
	f.grant()
	if err := f.UnlockSets(f.t.Context()); err != nil {
		f.t.Fatal(err)
	}
}

func (f *fixture) grant() {
	f.t.Helper()
	if err := f.GrantDaily(f.t.Context()); err != nil {
		f.t.Fatal(err)
	}
}

func (f *fixture) restart() {
	f.t.Helper()
	if err := f.db.Close(); err != nil {
		f.t.Fatal(err)
	}
	f.start()
}

// at moves the clock, and runs the daily job if the game has started.
func (f *fixture) at(local string) {
	f.t.Helper()
	at, err := time.ParseInLocation("2006-01-02 15:04:05", local, f.london)
	if err != nil {
		f.t.Fatal(err)
	}
	f.now = at
	if f.Game != nil {
		f.grant()
	}
}

func (f *fixture) home() Home {
	f.t.Helper()
	home, err := f.Home(f.t.Context())
	if err != nil {
		f.t.Fatal(err)
	}
	return home
}

func (f *fixture) wantTickets(want int) {
	f.t.Helper()
	if got := f.home().Tickets; got != want {
		f.t.Errorf("at %s there are %d tickets, want %d", f.now.In(f.london), got, want)
	}
}

// wantDates checks which dates have had their ticket.
func (f *fixture) wantDates(want ...string) {
	f.t.Helper()
	if got := rows(f.t, f.path, "SELECT source_key FROM tickets WHERE source = 'daily' ORDER BY id"); !reflect.DeepEqual(got, want) {
		f.t.Errorf("at %s the tickets are of %v, want %v", f.now.In(f.london), got, want)
	}
}

func (f *fixture) wantWaiting(want int) {
	f.t.Helper()
	if got := len(f.home().Waiting); got != want {
		f.t.Errorf("%d packs wait, want %d", got, want)
	}
}

// take takes the pack in front of Base Set's lane for a ticket.
func (f *fixture) take() Pack {
	f.t.Helper()
	p, err := f.TakePack(f.t.Context(), f.home().Store.NextPurchase, "base1", WithTicket)
	if err != nil {
		f.t.Fatal(err)
	}
	return p
}

// open opens the pack with the ID, or one it takes for a ticket.
func (f *fixture) open(id ...int64) Opening {
	f.t.Helper()
	if len(id) == 0 {
		id = []int64{f.take().ID}
	}
	opening, err := f.Open(f.t.Context(), id[0])
	if err != nil {
		f.t.Fatal(err)
	}
	return opening
}

func TestOneTicketADay(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.wantTickets(1)
	f.wantTickets(1)
	f.at("2026-12-30 00:00:00")
	f.wantTickets(1)
	f.at("2026-12-30 04:59:59")
	f.wantTickets(1)
	f.at("2026-12-30 05:00:00")
	f.wantTickets(2)
	f.at("2026-12-31 04:59:59")
	f.wantTickets(2)
	f.at("2027-01-01 12:00:00")
	f.wantTickets(4)
}

func TestTicketsComeAtFiveAcrossClockChanges(t *testing.T) {
	for _, c := range []struct {
		name, start, before, after string
		day                        time.Duration
	}{
		// The clocks change at 01:00 UTC, so it's the day before that is shorter or longer.
		{"clocks go forward", "2027-03-27 05:00:00", "2027-03-28 04:59:59", "2027-03-28 05:00:00", 23 * time.Hour},
		{"summer", "2027-07-01 05:00:00", "2027-07-02 04:59:59", "2027-07-02 05:00:00", 24 * time.Hour},
		{"clocks go back", "2027-10-30 05:00:00", "2027-10-31 04:59:59", "2027-10-31 05:00:00", 25 * time.Hour},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := newGame(t, c.start)
			before := f.home()
			if got := before.NextTicketAt.Sub(f.now); got != c.day {
				t.Errorf("the next ticket comes in %s, want %s", got, c.day)
			}
			f.at(c.before)
			f.wantTickets(1)
			f.at(c.after)
			f.wantTickets(2)
			if !f.now.Equal(before.NextTicketAt) {
				t.Errorf("the ticket came at %s, not at the announced %s", f.now, before.NextTicketAt)
			}
		})
	}
}

func TestEveryDateOfAYearGivesOneTicket(t *testing.T) {
	f := newGame(t, "2027-01-01 05:00:00")
	f.wantTickets(1)
	for i := range 365 * 4 {
		f.now = f.now.Add(6 * time.Hour)
		f.grant()
		if (i+1)%4 == 0 {
			f.wantTickets(1 + (i+1)/4)
		}
	}
}

func TestMissedDaysAreGrantedAfterARestart(t *testing.T) {
	f := newGame(t, "2027-03-26 20:00:00")
	f.wantTickets(1)
	if err := f.db.Close(); err != nil {
		t.Fatal(err)
	}
	f.Game = nil
	f.at("2027-03-31 07:00:00")
	f.start()
	f.wantTickets(6)
	f.restart()
	f.wantTickets(6)
}

func TestBeforeFiveTheDayIsNotAMissedOne(t *testing.T) {
	f := newGame(t, "2026-12-26 20:00:00")
	f.now = time.Date(2026, 12, 29, 2, 0, 0, 0, f.london)
	f.restart()
	f.wantDates("2026-12-26", "2026-12-27", "2026-12-28")
	f.at("2026-12-29 05:00:00")
	f.wantDates("2026-12-26", "2026-12-27", "2026-12-28", "2026-12-29")
}

// The database has tickets that were granted at midnight, before their day began.
func TestTicketsGrantedAtMidnightStay(t *testing.T) {
	for _, c := range []struct{ name, start, next string }{
		{"started before 05:00", "2026-12-29 02:00:00", "2026-12-30 05:00:00"},
		{"started later in the day", "2026-12-29 14:00:00", "2026-12-30 05:00:00"},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := newGame(t, "2026-12-28 18:00:00")
			f.exec("INSERT INTO tickets (source, source_key, amount, created_at) VALUES ('daily', '2026-12-29', 1, 0)")
			next, err := time.ParseInLocation(time.DateTime, c.next, f.london)
			if err != nil {
				t.Fatal(err)
			}
			if f.now, err = time.ParseInLocation(time.DateTime, c.start, f.london); err != nil {
				t.Fatal(err)
			}
			f.restart()
			for ; f.now.Before(next); f.now = f.now.Add(time.Hour) {
				f.grant()
				f.wantDates("2026-12-28", "2026-12-29")
				if got := f.home().NextTicketAt; !got.Equal(next) {
					t.Fatalf("at %s the next ticket comes at %s, want %s", f.now, got, next)
				}
			}
			f.now = next
			f.grant()
			f.wantDates("2026-12-28", "2026-12-29", "2026-12-30")
		})
	}
}

func TestANewGameHasItsFirstTicketAtOnce(t *testing.T) {
	f := newGame(t, "2026-12-29 02:00:00")
	f.wantDates("2026-12-28")
	f.at("2026-12-29 05:00:00")
	f.wantDates("2026-12-28", "2026-12-29")
}

func TestALateTicketIsAnnouncedAsLate(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	due := f.home().NextTicketAt
	f.now = due.Add(time.Minute)
	if now := f.home(); now.Tickets != 1 || !now.NextTicketAt.Equal(due) {
		t.Errorf("before the job ran, there are %d tickets and the next comes at %s, want 1 and %s", now.Tickets, now.NextTicketAt, due)
	}
	f.grant()
	if now := f.home(); now.Tickets != 2 || !now.NextTicketAt.Equal(due.Add(24*time.Hour)) {
		t.Errorf("after it ran, there are %d tickets and the next comes at %s", now.Tickets, now.NextTicketAt)
	}
}

func TestRunDaily(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		// The fake clock starts at the year 2000, in winter.
		f := newGame(t, "2000-01-01 00:00:00")
		f.Game.now = time.Now
		ctx, cancel := context.WithCancel(t.Context())
		var job sync.WaitGroup
		job.Go(func() { f.RunDaily(ctx) })

		waiting := func(want int) {
			t.Helper()
			synctest.Wait()
			f.wantTickets(want)
		}
		// The first ticket is that of 31 December.
		waiting(1)
		time.Sleep(5*time.Hour - time.Second)
		waiting(1)
		time.Sleep(time.Second)
		waiting(2)
		time.Sleep(99 * 24 * time.Hour)
		waiting(101)

		cancel()
		job.Wait()
	})
}

func TestAClockSetBackTakesAndGivesNothing(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.wantTickets(1)
	f.at("2026-12-27 18:00:00")
	f.wantTickets(1)
}

func TestMissingDatesFillsGaps(t *testing.T) {
	got, err := missingDates([]string{"2026-12-29", "2027-01-01"}, time.Date(2027, 1, 2, 0, 0, 0, 0, time.UTC))
	if want := []string{"2026-12-30", "2026-12-31", "2027-01-02"}; err != nil || !reflect.DeepEqual(got, want) {
		t.Errorf("missing %v (%v), want %v", got, err, want)
	}
}

func TestWaitingPacksAreOldestFirst(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-31 18:00:00")
	want := []Pack{f.take(), f.take(), f.take()}
	if got := f.home().Waiting; !reflect.DeepEqual(got, want) {
		t.Errorf("%v wait, want %v", got, want)
	}
	// Any of them can be opened, and it's the one that opens.
	for _, i := range []int{1, 0, 2} {
		if o := f.open(want[i].ID); o.PackID != want[i].ID || o.Set.ID != want[i].Set.ID || o.Wrapper.ID != want[i].Wrapper.ID {
			t.Errorf("opened pack %d in %s, want %v", o.PackID, o.Wrapper.ID, want[i])
		}
	}
	f.wantWaiting(0)
}

func TestRepeatedOpenReturnsTheSamePack(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-30 18:00:00")
	f.take()
	first := f.open()
	f.restart()
	if again := f.open(first.PackID); !reflect.DeepEqual(again, first) {
		t.Errorf("the repeated request found\n%v, want\n%v", again, first)
	}
	f.wantWaiting(1)
	if f.drawn != 1 {
		t.Errorf("counted %d drawn packs, want 1", f.drawn)
	}
}

func TestSimultaneousOpens(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-30 18:00:00")
	f.take()
	id := f.take().ID
	var opened [8]Opening
	var wg sync.WaitGroup
	for i := range opened {
		wg.Go(func() {
			var err error
			if opened[i], err = f.Open(t.Context(), id); err != nil {
				t.Error(err)
			}
		})
	}
	wg.Wait()
	for _, o := range opened {
		if !reflect.DeepEqual(o, opened[0]) {
			t.Error("the same pack held different cards")
		}
	}
	f.wantWaiting(1)
	if f.drawn != 1 {
		t.Errorf("counted %d drawn packs, want 1", f.drawn)
	}
}

func TestProgress(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	opening := f.open()
	see := func(n, want int) {
		t.Helper()
		if err := f.MarkSeen(t.Context(), opening.PackID, n); err != nil {
			t.Fatal(err)
		}
		got := f.home().HalfOpen
		if len(got) != 1 {
			t.Fatalf("%d half-open packs, want 1", len(got))
		}
		if got[0].Seen != want || !reflect.DeepEqual(got[0].Cards, opening.Cards) || got[0].Wrapper.ID != opening.Wrapper.ID {
			t.Errorf("after seeing %d the opening is %v, want %d seen of %v", n, got[0], want, opening)
		}
	}
	see(0, 0)
	see(4, 4)
	see(2, 4)
	see(11, 11)

	for _, n := range []int{-1, 12} {
		if err := f.MarkSeen(t.Context(), opening.PackID, n); !errors.Is(err, ErrInvalid) {
			t.Errorf("seeing %d cards: %v", n, err)
		}
	}
}

func TestFinish(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	id := f.open().PackID
	finishedAt := func() int64 {
		t.Helper()
		if err := f.Finish(t.Context(), id); err != nil {
			t.Fatal(err)
		}
		row, err := f.db.GetOpening(t.Context(), id)
		if err != nil {
			t.Fatal(err)
		}
		return row.Opening.FinishedAt.Int64
	}
	first := finishedAt()
	if len(f.home().HalfOpen) != 0 {
		t.Error("a finished opening is still half-open")
	}
	f.at("2026-12-29 19:00:00")
	if again := finishedAt(); again != first {
		t.Errorf("finishing again moved it from %d to %d", first, again)
	}
	if o, err := f.GetOpening(t.Context(), id); err != nil || !o.Finished {
		t.Errorf("the opening is %v (%v), want it finished", o, err)
	}
}

func TestHalfOpenPacksAreOldestFirst(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	f.at("2026-12-31 18:00:00")
	var want, got []int64
	for range 3 {
		want = append(want, f.open().PackID)
		f.now = f.now.Add(time.Minute)
	}
	for _, o := range f.home().HalfOpen {
		got = append(got, o.PackID)
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("half-open are %v, want %v", got, want)
	}
}

func TestIsNew(t *testing.T) {
	f := newGame(t, "2027-01-01 12:00:00")
	f.at("2027-01-30 12:00:00")
	had := map[string]bool{}
	repeats := 0
	for range 30 {
		o := f.open()
		rows, err := f.db.ListOpeningCards(t.Context(), o.PackID)
		if err != nil {
			t.Fatal(err)
		}
		if len(rows) != 11 {
			t.Fatalf("%d cards saved, want 11", len(rows))
		}
		for i, row := range rows {
			if row.CardID != o.Cards[i].ID {
				t.Errorf("card %d is %s, but %s was shown", i, row.CardID, o.Cards[i].ID)
			}
			if (row.IsNew == 1) == had[row.CardID] {
				t.Errorf("%s has is_new %d, had it: %v", row.CardID, row.IsNew, had[row.CardID])
			}
			if had[row.CardID] {
				repeats++
			}
		}
		for _, row := range rows {
			had[row.CardID] = true
		}
	}
	if repeats == 0 {
		t.Error("30 packs held no card twice")
	}
}

func TestUnknownRequests(t *testing.T) {
	f := newGame(t, "2026-12-29 18:00:00")
	id := f.take().ID
	if _, err := f.Open(t.Context(), id+1); !errors.Is(err, ErrNotFound) {
		t.Errorf("a pack that was never taken: %v", err)
	}
	f.wantWaiting(1)

	// It is there, but not open.
	if _, err := f.GetOpening(t.Context(), id); !errors.Is(err, ErrNotFound) {
		t.Errorf("a waiting pack's cards: %v", err)
	}
	if err := f.MarkSeen(t.Context(), id, 1); !errors.Is(err, ErrNotFound) {
		t.Errorf("progress of a waiting pack: %v", err)
	}
	if err := f.Finish(t.Context(), id); !errors.Is(err, ErrNotFound) {
		t.Errorf("finishing a waiting pack: %v", err)
	}
}
