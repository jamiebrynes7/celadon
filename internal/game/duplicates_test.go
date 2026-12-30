package game

import (
	"database/sql"
	"reflect"
	"testing"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
)

func total(o Opening) int {
	sum := 0
	for _, c := range o.Cards {
		sum += c.Coins
	}
	return sum
}

// unpay makes the database as it was before duplicates earned coins.
func (f *fixture) unpay() { f.exec("DELETE FROM coins WHERE source = 'duplicate'") }

func (f *fixture) exec(query string) {
	f.t.Helper()
	execIn(f.t, f.path, query)
}

func execIn(t *testing.T, path, query string) {
	t.Helper()
	file, err := sql.Open("sqlite", path)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = file.Close() }()
	if _, err := file.ExecContext(t.Context(), query); err != nil {
		t.Fatal(err)
	}
}

// play takes a pack for a ticket, opens it and finishes it.
func (f *fixture) play() Opening {
	f.t.Helper()
	o := f.open()
	f.finish(o)
	o.Finished = true
	return o
}

func (f *fixture) finish(o Opening) {
	f.t.Helper()
	if err := f.Finish(f.t.Context(), o.PackID); err != nil {
		f.t.Fatal(err)
	}
}

func (f *fixture) payOld() {
	f.t.Helper()
	if err := f.PayOldDuplicates(f.t.Context()); err != nil {
		f.t.Fatal(err)
	}
}

func TestDuplicatesEarnCoinsByRarity(t *testing.T) {
	want := map[catalogue.Rarity]int{"Common": 1, "Basic Energy": 1, "Uncommon": 2, "Rare": 5, "Rare Holo": 15}
	f := newGame(t, "2027-01-01 12:00:00")
	f.at("2027-03-01 12:00:00")
	had := map[string]bool{}
	paid := map[catalogue.Rarity]bool{}
	balance := 0
	for range 60 {
		o := f.play()
		for _, c := range o.Cards {
			coins := 0
			if had[c.ID] {
				coins = want[c.Rarity]
				paid[c.Rarity] = true
			}
			if c.IsNew == had[c.ID] || c.Coins != coins {
				t.Errorf("%s (%s) is new: %v, and gives %d coins, want %v and %d", c.ID, c.Rarity, c.IsNew, c.Coins, !had[c.ID], coins)
			}
		}
		for _, c := range o.Cards {
			had[c.ID] = true
		}
		balance += total(o)
		f.wantCoins(balance)
	}
	if len(paid) != len(want) {
		t.Errorf("only %v came twice in 60 packs", paid)
	}
}

func TestEveryRarityHasAValue(t *testing.T) {
	set, err := catalogue.Base1()
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range set.Cards {
		if _, err := duplicateValue(c); err != nil {
			t.Error(err)
		}
	}
	for _, rarity := range []catalogue.Rarity{"Rare Secret", "Rare Shining"} {
		if got, err := duplicateValue(catalogue.Card{Rarity: rarity}); err != nil || got != 30 {
			t.Errorf("a %s card gives %d (%v), want 30", rarity, got, err)
		}
	}
	if _, err := duplicateValue(catalogue.Card{ID: "x-1", Rarity: "Amazing Rare"}); err == nil {
		t.Error("an unknown rarity has a value")
	}
}

func TestDuplicatesArePaidOnce(t *testing.T) {
	f := newGame(t, "2027-01-01 12:00:00")
	f.at("2027-01-20 12:00:00")
	var opened []Opening
	balance := 0
	for range 20 {
		o := f.play()
		opened = append(opened, o)
		balance += total(o)
	}
	f.restart()
	f.payOld()
	for _, o := range opened {
		f.finish(o)
		if again := f.open(o.PackID); !reflect.DeepEqual(again, o) {
			t.Errorf("opened again, the pack is\n%v, want\n%v", again, o)
		}
	}
	f.wantCoins(balance)
}

func TestDuplicatesArePaidOnceTheirPackIsFinished(t *testing.T) {
	f := newGame(t, "2027-01-01 12:00:00")
	f.at("2027-01-21 12:00:00")
	balance := 0
	for range 20 {
		balance += total(f.play())
	}
	o := f.open()
	if total(o) == 0 {
		t.Fatal("the last pack holds no duplicate")
	}
	if err := f.MarkSeen(t.Context(), o.PackID, 11); err != nil {
		t.Fatal(err)
	}
	f.payOld()
	f.wantCoins(balance)
	if again := f.open(o.PackID); !reflect.DeepEqual(again.Cards, o.Cards) {
		t.Errorf("carried on with, the cards are\n%v, want\n%v", again.Cards, o.Cards)
	}
	f.finish(o)
	f.wantCoins(balance + total(o))
}

func TestOldDuplicatesArePaidAtTheStart(t *testing.T) {
	f := newGame(t, "2027-01-01 12:00:00")
	f.at("2027-01-20 12:00:00")
	f.complete(1)
	var opened []Opening
	balance := 12
	for range 20 {
		o := f.play()
		opened = append(opened, o)
		balance += total(o)
	}
	if balance == 12 {
		t.Fatal("20 packs held no duplicate")
	}
	f.unpay()
	f.wantCoins(12)

	f.now = f.now.AddDate(0, 0, 1)
	for range 2 {
		f.payOld()
		f.wantCoins(balance)
	}
	for _, o := range opened {
		got, err := f.GetOpening(t.Context(), o.PackID)
		if err != nil || !reflect.DeepEqual(got.Cards, o.Cards) {
			t.Errorf("pack %d has\n%v (%v), want\n%v", o.PackID, got.Cards, err, o.Cards)
		}
	}
}

func TestPaidDuplicatesKeepTheirAmounts(t *testing.T) {
	f := newGame(t, "2027-01-01 12:00:00")
	f.at("2027-01-20 12:00:00")
	var last Opening
	balance, duplicates := 0, 0
	for range 20 {
		last = f.play()
		balance += total(last)
		for _, c := range last.Cards {
			if !c.IsNew {
				duplicates++
			}
		}
	}
	// As if duplicates had been worth 3 coins more.
	f.exec("UPDATE coins SET amount = amount + 3 WHERE source = 'duplicate'")
	for i := range last.Cards {
		if !last.Cards[i].IsNew {
			last.Cards[i].Coins += 3
		}
	}
	f.payOld()
	f.finish(last)
	f.wantCoins(balance + 3*duplicates)
	if got := f.open(last.PackID); !reflect.DeepEqual(got, last) {
		t.Errorf("the pack is\n%v, want\n%v", got, last)
	}
}
