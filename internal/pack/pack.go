// Package pack decides what is in a booster pack.
package pack

import (
	"math/rand/v2"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
)

// DrawWrapper decides which design a pack of the set comes in. Every one is as
// likely, and it says nothing about the cards.
func DrawWrapper(set *catalogue.Set, rng *rand.Rand) catalogue.Wrapper {
	return set.Wrappers[rng.IntN(len(set.Wrappers))]
}

// Draw fills a pack of the set, with its cards in the order they come out.
// Everything random comes from rng.
func Draw(set *catalogue.Set, rng *rand.Rand) []catalogue.Card {
	var drawn []catalogue.Card
	for _, slot := range set.Layout {
		cards := set.OfRarity(drawRarity(slot.Pools, rng))
		for _, i := range rng.Perm(len(cards))[:slot.Count] {
			drawn = append(drawn, cards[i])
		}
	}
	return drawn
}

func drawRarity(pools []catalogue.Pool, rng *rand.Rand) catalogue.Rarity {
	total := 0
	for _, p := range pools {
		total += p.Weight
	}
	n := rng.IntN(total)
	for _, p := range pools {
		if n < p.Weight {
			return p.Rarity
		}
		n -= p.Weight
	}
	panic("unreachable: n is below the total weight")
}
