package game

import (
	"context"
	"log/slog"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
)

// duplicateValue is what a card earns if the player had it already.
func duplicateValue(c catalogue.Card) (int, error) {
	switch c.Rarity {
	case catalogue.Common, catalogue.BasicEnergy:
		return 1, nil
	case catalogue.Uncommon:
		return 2, nil
	case catalogue.Rare:
		return 5, nil
	case catalogue.RareHolo:
		return 15, nil
	case catalogue.RareSecret, catalogue.RareShining:
		return 30, nil
	}
	return 0, oops.Errorf("a duplicate of %s has no value, because its rarity is %q", c.ID, c.Rarity)
}

// payDuplicates pays for every duplicate of a finished pack that wasn't paid yet.
func (g *Game) payDuplicates(ctx context.Context, q *db.Queries) (cards, coins int, err error) {
	rows, err := q.ListUnpaidDuplicates(ctx)
	if err != nil {
		return 0, 0, oops.Wrapf(err, "list unpaid duplicates")
	}
	for _, row := range rows {
		set, ok := g.sets.find(row.SetID)
		if !ok {
			return 0, 0, oops.Errorf("pack %d is of the unknown set %q", row.PackID, row.SetID)
		}
		card, ok := set.Card(row.CardID)
		if !ok {
			return 0, 0, oops.Errorf("pack %d has the unknown card %q", row.PackID, row.CardID)
		}
		value, err := duplicateValue(card)
		if err != nil {
			return 0, 0, err
		}
		if err := q.PayDuplicate(ctx, db.PayDuplicateParams{
			PackID: row.PackID, Position: row.Position, Amount: int64(value), CreatedAt: row.FinishedAt.Int64,
		}); err != nil {
			return 0, 0, oops.Wrapf(err, "pay for card %d of pack %d", row.Position, row.PackID)
		}
		coins += value
	}
	return len(rows), coins, nil
}

// PayOldDuplicates pays for the duplicates of packs that were finished before
// duplicates earned anything. Doing it again changes nothing.
func (g *Game) PayOldDuplicates(ctx context.Context) error {
	var cards, coins int
	err := g.db.WithTx(ctx, func(q *db.Queries) error {
		var err error
		cards, coins, err = g.payDuplicates(ctx, q)
		return err
	})
	if err == nil && cards > 0 {
		slog.InfoContext(ctx, "Paid for old duplicates", "cards", cards, "coins", coins)
	}
	return err
}
