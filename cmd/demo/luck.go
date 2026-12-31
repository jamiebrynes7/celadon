package main

import (
	"math/rand/v2"
	"sync"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/pack"
)

// luck decides everything random in the game. After the same seed it is always
// the same.
type luck struct {
	mu     sync.Mutex
	source *rand.PCG
}

func newLuck(seed uint64) *luck { return &luck{source: rand.NewPCG(seed, 0)} }

func (l *luck) Uint64() uint64 {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.source.Uint64()
}

func (l *luck) seed(seed uint64) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.source.Seed(seed, 0)
}

// wish says whether a pack has the cards that a situation needs. isNew tells the
// ones that the player doesn't have yet.
type wish func(cards []catalogue.Card, isNew func(catalogue.Card) bool) bool

func anything([]catalogue.Card, func(catalogue.Card) bool) bool { return true }

// surprises has a new holo, duplicates and other new cards.
func surprises(cards []catalogue.Card, isNew func(catalogue.Card) bool) bool {
	fresh := 0
	for _, c := range cards {
		if isNew(c) {
			fresh++
		}
	}
	last := cards[len(cards)-1]
	return last.Rarity.IsHolo() && isNew(last) && fresh >= 4 && len(cards)-fresh >= 3
}

// has wants the card with this ID.
func has(id string) wish {
	return func(cards []catalogue.Card, _ func(catalogue.Card) bool) bool {
		for _, c := range cards {
			if c.ID == id {
				return true
			}
		}
		return false
	}
}

// draw looks for a seed that grants the wish, and returns it with the cards. Each
// number looks among others, so that no two packs are alike.
func draw(set *catalogue.Set, number int, wish wish, isNew func(catalogue.Card) bool) (uint64, []catalogue.Card, error) {
	const tries = 100_000
	for i := range tries {
		seed := uint64(number*tries + i)
		if cards := pack.Draw(set, rand.New(newLuck(seed))); wish(cards, isNew) {
			return seed, cards, nil
		}
	}
	return 0, nil, oops.Errorf("none of %d packs of %s has the cards that are wanted", tries, set.ID)
}
