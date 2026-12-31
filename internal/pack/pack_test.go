package pack

import (
	"math"
	"math/rand/v2"
	"reflect"
	"testing"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
)

const packs = 60_000

func all(t *testing.T) []*catalogue.Set {
	t.Helper()
	sets, err := catalogue.Sets()
	if err != nil {
		t.Fatal(err)
	}
	return sets
}

func seeded(seed uint64) *rand.Rand { return rand.New(rand.NewPCG(seed, 0)) }

const c, u, energy = catalogue.Common, catalogue.Uncommon, catalogue.BasicEnergy

// layouts are the first ten cards of each set's packs. The eleventh is a rare or a holo.
var layouts = map[string][]catalogue.Rarity{
	"base1": {c, c, c, c, c, energy, energy, u, u, u},
	"base2": {c, c, c, c, c, c, c, u, u, u},
	"base3": {c, c, c, c, c, c, c, u, u, u},
}

func TestDrawFollowsTheLayout(t *testing.T) {
	for _, set := range all(t) {
		layout, rng := layouts[set.ID], seeded(1)
		for range packs {
			p := Draw(set, rng)
			if len(p) != 11 {
				t.Fatalf("a pack of %s has %d cards", set.ID, len(p))
			}
			seen := map[string]bool{}
			for i, card := range p {
				if i < len(layout) && card.Rarity != layout[i] {
					t.Fatalf("card %d of %s is %s, want %s", i+1, set.ID, card.Rarity, layout[i])
				}
				if seen[card.ID] {
					t.Fatalf("%s is in one pack twice", card.ID)
				}
				seen[card.ID] = true
			}
			if last := p[10].Rarity; last != catalogue.Rare && last != catalogue.RareHolo {
				t.Fatalf("the rare slot of %s holds a %s", set.ID, last)
			}
		}
	}
}

func TestDrawOdds(t *testing.T) {
	for _, set := range all(t) {
		rng := seeded(2)
		cards, wrappers, rares := map[string]int{}, map[string]int{}, map[catalogue.Rarity]int{}
		for range packs {
			p := Draw(set, rng)
			wrappers[DrawWrapper(set, rng).ID]++
			rares[p[10].Rarity]++
			for _, card := range p {
				cards[card.ID]++
			}
		}

		// Five standard deviations, so that only wrong odds fail.
		near := func(what string, got int, p float64) {
			t.Helper()
			want := p * packs
			if math.Abs(float64(got)-want) > 5*math.Sqrt(want*(1-p)) {
				t.Errorf("%s in %d of %d packs of %s, want about %.0f", what, got, packs, set.ID, want)
			}
		}

		near("a holo", rares[catalogue.RareHolo], 1.0/3)
		if len(wrappers) != 3 {
			t.Errorf("%s came in %d wrappers, want 3", set.ID, len(wrappers))
		}
		for id, n := range wrappers {
			near("the "+id+" wrapper", n, 1.0/3)
		}
		perPack := map[catalogue.Rarity]float64{catalogue.Rare: 2.0 / 3, catalogue.RareHolo: 1.0 / 3}
		for _, r := range layouts[set.ID] {
			perPack[r]++
		}
		for _, card := range set.Cards {
			near(card.ID, cards[card.ID], perPack[card.Rarity]/float64(len(set.OfRarity(card.Rarity))))
		}
	}
}

func TestDrawWithHolo(t *testing.T) {
	const packs = packs / 4
	for _, set := range all(t) {
		layout, rng, holos := layouts[set.ID], seeded(4), map[string]int{}
		for range packs {
			p := DrawWithHolo(set, rng)
			if len(p) != 11 {
				t.Fatalf("a pack of %s has %d cards", set.ID, len(p))
			}
			for i, card := range p[:10] {
				if card.Rarity != layout[i] {
					t.Fatalf("card %d of %s is %s, want %s", i+1, set.ID, card.Rarity, layout[i])
				}
			}
			if p[10].Rarity != catalogue.RareHolo {
				t.Fatalf("the last card of %s is a %s, want a holo", set.ID, p[10].Rarity)
			}
			holos[p[10].ID]++
		}

		pool := set.OfRarity(catalogue.RareHolo)
		share := 1 / float64(len(pool))
		want := share * packs
		for _, card := range pool {
			// Five standard deviations, so that only wrong odds fail.
			if got := holos[card.ID]; math.Abs(float64(got)-want) > 5*math.Sqrt(want*(1-share)) {
				t.Errorf("%s is in %d of %d packs, want about %.0f", card.ID, got, packs, want)
			}
		}
	}
}

func TestDrawDependsOnlyOnTheRandomness(t *testing.T) {
	set := all(t)[0]
	if a, b := Draw(set, seeded(3)), Draw(set, seeded(3)); !reflect.DeepEqual(a, b) {
		t.Errorf("the same seed drew %v and %v", a, b)
	}
}
