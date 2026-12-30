package catalogue

import (
	"regexp"
	"slices"
	"strconv"
	"testing"

	"github.com/jamiebrynes7/celadon/internal/images"
)

func all(t *testing.T) []*Set {
	t.Helper()
	sets, err := Sets()
	if err != nil {
		t.Fatal(err)
	}
	return sets
}

func TestSetsAreInTheOrderTheyUnlock(t *testing.T) {
	var ids []string
	for _, set := range all(t) {
		ids = append(ids, set.ID+" "+set.Name)
	}
	if want := []string{"base1 Base Set", "base2 Jungle", "base3 Fossil"}; !slices.Equal(ids, want) {
		t.Errorf("the sets are %v, want %v", ids, want)
	}
}

func TestRarities(t *testing.T) {
	want := map[string]map[Rarity]int{
		"base1": {Common: 32, Uncommon: 32, Rare: 16, RareHolo: 16, BasicEnergy: 6},
		"base2": {Common: 16, Uncommon: 16, Rare: 16, RareHolo: 16},
		"base3": {Common: 16, Uncommon: 16, Rare: 15, RareHolo: 15},
	}
	for _, set := range all(t) {
		total := 0
		for rarity, n := range want[set.ID] {
			if got := len(set.OfRarity(rarity)); got != n {
				t.Errorf("%s has %d cards of rarity %s, want %d", set.ID, got, rarity, n)
			}
			total += n
		}
		if len(set.Cards) != total {
			t.Errorf("%s has %d cards, want %d", set.ID, len(set.Cards), total)
		}
	}
}

func TestNeededAreTheCommonsAndUncommons(t *testing.T) {
	for _, set := range all(t) {
		needed := set.Needed()
		if want := len(set.OfRarity(Common)) + len(set.OfRarity(Uncommon)); len(needed) != want {
			t.Errorf("%s needs %d cards, want %d", set.ID, len(needed), want)
		}
		for _, c := range needed {
			if c.Rarity != Common && c.Rarity != Uncommon {
				t.Errorf("%s needs %s, a %s", set.ID, c.ID, c.Rarity)
			}
		}
	}
}

func TestCardsAreComplete(t *testing.T) {
	seen := map[string]bool{}
	for _, set := range all(t) {
		for _, c := range set.Cards {
			if c.ID != set.ID+"-"+c.Number || c.Name == "" || c.Type == "" {
				t.Errorf("incomplete card %+v", c)
			}
			if seen[c.ID] {
				t.Errorf("%s appears twice", c.ID)
			}
			seen[c.ID] = true
		}
	}
}

// The binder has its pockets in the order of the cards.
func TestCardsAreInNumberOrder(t *testing.T) {
	for _, set := range all(t) {
		for i, c := range set.Cards {
			if c.Number != strconv.Itoa(i+1) {
				t.Fatalf("card %d of %s has the number %s", i+1, set.ID, c.Number)
			}
		}
	}
}

func TestSetsHaveABinder(t *testing.T) {
	for i, set := range all(t) {
		if !regexp.MustCompile(`^#[0-9a-f]{6}$`).MatchString(set.Colour) {
			t.Errorf("the binder of %s has the colour %q", set.ID, set.Colour)
		}
		if i > 0 && Symbols()[set.ID] == "" {
			t.Errorf("%s has no icon", set.ID)
		}
	}
}

func TestHolosHaveMasks(t *testing.T) {
	for _, set := range all(t) {
		holos := set.OfRarity(RareHolo)
		if len(set.Masks()) != len(holos) {
			t.Errorf("%s has %d masks for %d holos", set.ID, len(set.Masks()), len(holos))
		}
		for _, c := range holos {
			if !images.IsWebP(set.Masks()[c.ID]) {
				t.Errorf("%s has no usable mask", c.ID)
			}
		}
	}
}

// Every holo of Jungle and Fossil also comes as a rare of the same name.
func TestAHoloAndItsRareAreTwoCards(t *testing.T) {
	for _, set := range all(t)[1:] {
		for _, holo := range set.OfRarity(RareHolo) {
			i := slices.IndexFunc(set.OfRarity(Rare), func(c Card) bool { return c.Name == holo.Name })
			if i < 0 {
				t.Errorf("%s has no rare %s", set.ID, holo.Name)
				continue
			}
			rare := set.OfRarity(Rare)[i]
			if LargeImage(rare) == LargeImage(holo) || SmallImage(rare) == SmallImage(holo) {
				t.Errorf("%s and %s share a picture", rare.ID, holo.ID)
			}
			if set.Masks()[rare.ID] != nil {
				t.Errorf("%s has a mask, but is no holo", rare.ID)
			}
		}
	}
}

func TestEveryImageIsListedOnce(t *testing.T) {
	sets, names := all(t), map[string]bool{}
	for _, o := range Originals(sets) {
		for _, v := range o.Versions {
			if names[v.Name] {
				t.Errorf("two images are named %s", v.Name)
			}
			names[v.Name] = true
		}
	}

	want := map[string]bool{}
	for _, set := range sets {
		want[set.CardBack] = true
		if set.Logo != "" {
			want[set.Logo] = true
		}
		for _, w := range set.Wrappers {
			want[w.Front()], want[w.Back()] = true, true
		}
		for _, c := range set.Cards {
			want[LargeImage(c)], want[SmallImage(c)] = true, true
		}
	}
	for _, name := range Symbols() {
		want[name] = true
	}
	for name := range want {
		if !names[name] {
			t.Errorf("nothing provides %s", name)
		}
	}
	if len(names) != len(want) {
		t.Errorf("%d images are listed, want %d", len(names), len(want))
	}
}
