package game

import (
	"context"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
)

// ShelvedSet is a set in the collection, with how many of its cards the player has.
type ShelvedSet struct {
	Set   *catalogue.Set
	Owned int
	// CanOpen says whether the player may look into its binder, which they may
	// once the set is unlocked.
	CanOpen bool
}

// Pocket is a card's place in the binder of its set.
type Pocket struct {
	catalogue.Card
	// Pulls is nil if the card is missing.
	Pulls *Pulls
}

// Pulls says how the player came by a card, as far as they have seen.
type Pulls struct {
	Count int
	// FirstOpenedAt is when the first pack with it was opened, in the game's location.
	FirstOpenedAt time.Time
	// IsNew means that the first one was in the pack that was finished last.
	IsNew bool
}

// Collection returns every set, in the order of the store.
func (g *Game) Collection(ctx context.Context) ([]ShelvedSet, error) {
	cards, err := g.collect(ctx)
	if err != nil {
		return nil, err
	}
	progress, err := g.progress(ctx, g.db.Queries)
	if err != nil {
		return nil, err
	}
	var shelf []ShelvedSet
	for _, p := range progress {
		shelf = append(shelf, ShelvedSet{Set: p.Set, Owned: len(cards[p.Set.ID]), CanOpen: p.IsUnlocked})
	}
	return shelf, nil
}

// Binder returns a set with a pocket for each of its cards, in the order of their
// numbers. The cards of a locked set aren't told.
func (g *Game) Binder(ctx context.Context, setID string) (*catalogue.Set, []Pocket, error) {
	progress, err := g.progress(ctx, g.db.Queries)
	if err != nil {
		return nil, nil, err
	}
	set, ok := unlocked(progress).find(setID)
	if !ok {
		return nil, nil, ErrNotFound
	}
	cards, err := g.collect(ctx)
	if err != nil {
		return nil, nil, err
	}
	pockets := make([]Pocket, len(set.Cards))
	for i, c := range set.Cards {
		pockets[i] = Pocket{Card: c, Pulls: cards[setID][c.ID]}
	}
	return set, pockets, nil
}

// collect returns the cards that the player has and has seen, by set and card
// ID. Whatever is still face down in a half-open pack doesn't count, or the
// binder would give it away.
func (g *Game) collect(ctx context.Context) (map[string]map[string]*Pulls, error) {
	rows, err := g.db.ListVisibleCards(ctx)
	if err != nil {
		return nil, oops.Wrapf(err, "list visible cards")
	}

	cards := map[string]map[string]*Pulls{}
	for _, row := range rows {
		if cards[row.SetID] == nil {
			cards[row.SetID] = map[string]*Pulls{}
		}
		p := cards[row.SetID][row.CardID]
		if p == nil {
			// Whether its pack called it new isn't used, because that would tell of an
			// earlier copy that is still face down.
			p = &Pulls{FirstOpenedAt: time.Unix(row.OpenedAt, 0).In(g.location), IsNew: row.IsLastFinished == 1}
			cards[row.SetID][row.CardID] = p
		}
		p.Count++
	}
	return cards, nil
}
