package game

import (
	"fmt"
	"math"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
)

// unlucky is randomness that always picks the last choice, which is never a
// holo. So a pack has one only if it was due.
type unlucky struct{}

func (unlucky) Uint64() uint64 { return math.MaxUint64 }

const (
	dryCard  = "base1-58"
	holoCard = "base1-4"
)

// newUnluckyGame starts a game with 30 tickets.
func newUnluckyGame(t *testing.T) *fixture {
	t.Helper()
	f := newGame(t, "2026-12-01 18:00:00")
	f.at("2026-12-30 18:00:00")
	f.luck = unlucky{}
	f.restart()
	return f
}

// holdDry adds open packs without a holo.
func (f *fixture) holdDry(packs int) {
	f.t.Helper()
	for range packs {
		f.hold("base1", []string{dryCard}, 0)
	}
}

func hasHolo(o Opening) bool {
	return slices.ContainsFunc(o.Cards, func(c PulledCard) bool { return c.Rarity == catalogue.RareHolo })
}

// wantHoloAfter opens packs until one has a holo.
func (f *fixture) wantHoloAfter(dry int) {
	f.t.Helper()
	for i := range dry {
		if hasHolo(f.open()) {
			f.t.Fatalf("a holo came after %d packs, want it after %d", i, dry)
		}
	}
	if !hasHolo(f.open()) {
		f.t.Fatalf("no holo came after %d packs", dry)
	}
}

func TestTheTenthPackHasAHolo(t *testing.T) {
	f := newUnluckyGame(t)
	f.wantHoloAfter(9)
	// A guaranteed one starts the count over too.
	f.wantHoloAfter(9)
}

func TestAnyHoloStartsTheCountOver(t *testing.T) {
	f := newUnluckyGame(t)
	f.holdDry(8)
	f.hold("base1", []string{dryCard, holoCard}, 0)
	f.wantHoloAfter(9)
}

func TestTheStreakRunsAcrossSets(t *testing.T) {
	f := newUnluckyGame(t)
	jungle, _ := f.sets.find("base2")
	f.holdDry(5)
	for range 3 {
		f.hold("base2", []string{jungle.OfRarity(catalogue.Rare)[0].ID}, 0)
	}
	f.wantHoloAfter(1)

	f.holdDry(5)
	f.hold("base2", []string{jungle.OfRarity(catalogue.RareHolo)[0].ID}, 0)
	f.wantHoloAfter(9)
}

func TestTheStreakGoesByWhenPacksWereOpened(t *testing.T) {
	f := newUnluckyGame(t)
	early := f.take()
	f.hold("base1", []string{holoCard}, 0)
	f.now = f.now.Add(time.Minute)
	f.holdDry(8)
	f.now = f.now.Add(time.Minute)
	if hasHolo(f.open(early.ID)) {
		t.Fatal("a holo came after 8 packs")
	}
	f.wantHoloAfter(0)
}

func TestPacksFromBeforeTheGuaranteeCount(t *testing.T) {
	var old strings.Builder
	for i := 1; i <= 9; i++ {
		fmt.Fprintf(&old, `
INSERT INTO packs (id, source, source_key, granted_at) VALUES (%[1]d, 'daily', '2026-12-%02[1]d', %[1]d);
INSERT INTO openings (pack_id, set_id, wrapper_id, opened_at, seen, finished_at) VALUES (%[1]d, 'base1', 'charizard', %[1]d, 11, %[1]d);
INSERT INTO opening_cards (pack_id, position, card_id, is_new) VALUES (%[1]d, 0, '%[2]s', 0);`, i, dryCard)
	}
	f, _ := updateGame(t, "2026-12-29 18:00:00", old.String())
	f.luck = unlucky{}
	f.restart()
	f.wantHoloAfter(0)
	f.wantHoloAfter(9)
}

func TestRepeatedOpenAroundTheGuarantee(t *testing.T) {
	f := newUnluckyGame(t)
	f.holdDry(8)
	ninth := f.open()
	// A holo is due by now, but not in a pack that is open already.
	if again := f.open(ninth.PackID); !reflect.DeepEqual(again, ninth) {
		t.Errorf("the ninth pack held\n%v, then\n%v", ninth, again)
	}
	tenth := f.open()
	if !hasHolo(tenth) {
		t.Error("the tenth pack has no holo")
	}
	if again := f.open(tenth.PackID); !reflect.DeepEqual(again, tenth) {
		t.Errorf("the tenth pack held\n%v, then\n%v", tenth, again)
	}
	f.wantHoloAfter(9)
}
