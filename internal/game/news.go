package game

import (
	"context"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

// News hears of what comes while the player may be away. It is told only once
// that is saved, and must return at once. The player may only see the latest
// of a kind.
type News interface {
	// TicketsCame tells how many daily tickets were granted together.
	TicketsCame(tickets int)
	// PacksInReach tells how many packs the coins buy, now that they buy more.
	PacksInReach(packs int)
}

// noNews is for a game that nobody listens to.
type noNews struct{}

func (noNews) TicketsCame(int)  {}
func (noNews) PacksInReach(int) {}

// earnAway runs earn in a transaction, and tells the news if the coins it adds
// lift the balance past another multiple of a pack's price. It is for coins that
// arrive while the player may be away. Those from duplicates are earned in front
// of them, so they only count towards the balance.
func (g *Game) earnAway(ctx context.Context, earn func(q *db.Queries) error) error {
	var before, after int
	err := g.db.WithTx(ctx, func(q *db.Queries) error {
		var err error
		if before, err = g.packsInReach(ctx, q); err != nil {
			return err
		}
		if err := earn(q); err != nil {
			return err
		}
		after, err = g.packsInReach(ctx, q)
		return err
	})
	if err != nil {
		return err
	}
	if after > before {
		g.news.PacksInReach(after)
	}
	return nil
}

// packsInReach returns how many packs the balance buys.
func (g *Game) packsInReach(ctx context.Context, q *db.Queries) (int, error) {
	coins, err := q.GetBalance(ctx)
	if err != nil {
		return 0, oops.Wrapf(err, "get balance")
	}
	return int(coins) / g.packPrice, nil
}
