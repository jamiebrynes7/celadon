// Package catalogue holds the sets Celadon knows: their cards, what goes into
// a pack, the wrappers and the foil. Each set has its own file and folder.
package catalogue

import "github.com/jamiebrynes7/celadon/internal/images"

// Sets loads every set that Celadon has, in the order that they unlock. That is
// the order they came out in, but a reprint is last. A new set goes to the end of
// what was released, because an unlocked set stays open.
func Sets() ([]*Set, error) {
	var sets []*Set
	for _, load := range []func() (*Set, error){Base1, Base2, Base3} {
		set, err := load()
		if err != nil {
			return nil, err
		}
		sets = append(sets, set)
	}
	return sets, nil
}

// Rarity's values are mirrored in web/src/api.ts, which tells holos by them.
type Rarity string

const (
	Common   Rarity = "Common"
	Uncommon Rarity = "Uncommon"
	Rare     Rarity = "Rare"
	RareHolo Rarity = "Rare Holo"
	// No set has these two yet.
	RareSecret  Rarity = "Rare Secret"
	RareShining Rarity = "Rare Shining"
	// BasicEnergy is our own label. The source leaves these without a rarity.
	BasicEnergy Rarity = "Basic Energy"
)

// IsHolo says whether cards of the rarity have foil.
func (r Rarity) IsHolo() bool { return r == RareHolo }

// Card is one card of a set. ID, such as base1-4, is what identifies it.
type Card struct {
	ID     string `json:"id"`
	Number string `json:"number"`
	Name   string `json:"name"`
	Rarity Rarity `json:"rarity"`
	// Type is the Pokémon's or Energy's type, or the kind of any other card.
	Type string `json:"type"`
}

// Slot is a run of cards in a pack that are all of one rarity, without
// repeats. Which rarity is drawn from Pools.
type Slot struct {
	Count int
	Pools []Pool
}

// Pool is a rarity a slot can have, as likely as its Weight among the slot's.
type Pool struct {
	Rarity Rarity
	Weight int
}

// Wrapper is one of the designs a set's packs come in.
type Wrapper struct {
	ID   string
	Name string
	// Tint is the light around the pack, as #rrggbb.
	Tint        string
	front, back images.Original
}

// Front and Back name the wrapper's images.
func (w Wrapper) Front() string { return w.front.Versions[0].Name }
func (w Wrapper) Back() string  { return w.back.Versions[0].Name }

// Set is everything that belongs to one set. Packs are stored with the IDs
// of the set, its cards and its wrappers, so a released one is never renamed or
// removed.
type Set struct {
	ID    string
	Name  string
	Cards []Card
	// Layout is what a pack holds, in the order the cards come out.
	Layout   []Slot
	Wrappers []Wrapper
	// Foil names the pattern of the set's holos, which the frontend draws.
	Foil string
	// CardBack names the image of the back of its cards.
	CardBack string
	// Colour is that of the set's binder, as #rrggbb, and Logo names the image
	// on its cover, if it has one.
	Colour, Logo string

	masks     map[string][]byte
	originals []images.Original
}

// OfRarity returns the set's cards of a rarity.
func (s *Set) OfRarity(r Rarity) []Card {
	var cards []Card
	for _, c := range s.Cards {
		if c.Rarity == r {
			cards = append(cards, c)
		}
	}
	return cards
}

// Needed returns the cards that open the next set once the player has them all.
func (s *Set) Needed() []Card { return append(s.OfRarity(Common), s.OfRarity(Uncommon)...) }

// Card finds a card by its ID.
func (s *Set) Card(id string) (Card, bool) {
	for _, c := range s.Cards {
		if c.ID == id {
			return c, true
		}
	}
	return Card{}, false
}

// Wrapper finds a wrapper by its ID.
func (s *Set) Wrapper(id string) (Wrapper, bool) {
	for _, w := range s.Wrappers {
		if w.ID == id {
			return w, true
		}
	}
	return Wrapper{}, false
}

// Masks returns a WebP per holo, by card ID, that is white where the foil shows.
func (s *Set) Masks() map[string][]byte { return s.masks }

// Originals lists every image there is, each once, although sets share the back
// of their cards. The ones a pack shows first are ahead of its set's cards.
func Originals(sets []*Set) []images.Original {
	var originals []images.Original
	seen := map[string]bool{}
	for _, s := range sets {
		for _, o := range s.originals {
			if name := o.Versions[0].Name; !seen[name] {
				seen[name] = true
				originals = append(originals, o)
			}
		}
	}
	return append(originals, symbolOriginals()...)
}

// LargeImage names a card's image for looking at it closely.
func LargeImage(c Card) string { return c.ID }

// SmallImage names a card's image for showing it among others.
func SmallImage(c Card) string { return c.ID + "-small" }
