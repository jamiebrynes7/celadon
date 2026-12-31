package game

import (
	"context"
	"math/rand/v2"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/pack"
)

// MaxWithoutHolo is how many packs in a row can be without a holo. The one after
// them has one for certain.
const MaxWithoutHolo = 9

// draw decides what is in a pack that is being opened.
func (g *Game) draw(ctx context.Context, q *db.Queries, set *catalogue.Set) ([]catalogue.Card, error) {
	isDue, err := g.isHoloDue(ctx, q)
	if err != nil {
		return nil, err
	}
	rng := rand.New(g.rand)
	if isDue {
		return pack.DrawWithHolo(set, rng), nil
	}
	return pack.Draw(set, rng), nil
}

// isHoloDue says whether the last packs, of any set, were all without a holo.
// Half-open ones count, so telling the player would give their cards away.
func (g *Game) isHoloDue(ctx context.Context, q *db.Queries) (bool, error) {
	rows, err := q.ListLastOpenedCards(ctx, MaxWithoutHolo)
	if err != nil {
		return false, oops.Wrapf(err, "list last opened cards")
	}
	packs := map[int64]bool{}
	for _, row := range rows {
		set, ok := g.sets.find(row.SetID)
		if !ok {
			return false, oops.Errorf("pack %d is of the unknown set %q", row.PackID, row.SetID)
		}
		card, ok := set.Card(row.CardID)
		if !ok {
			return false, oops.Errorf("pack %d has the unknown card %q", row.PackID, row.CardID)
		}
		if card.Rarity.IsHolo() {
			return false, nil
		}
		packs[row.PackID] = true
	}
	return len(packs) == MaxWithoutHolo, nil
}
