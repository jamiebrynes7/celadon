package game

import (
	"context"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

const (
	// What coins were earned or spent on.
	// Those of duplicates are named in the queries, along with their keys.
	coinsFromTodoist = "todoist"
	coinsForPack     = "pack"
)

// Completion is a Todoist task that was completed once.
type Completion struct {
	// ID is unique per completion, not per task.
	ID string
	At time.Time
}

// SaveCompletions takes in what a read of Todoist at readAt found, and pays
// for it. Completions that are known already, or from before the first read,
// earn nothing.
func (g *Game) SaveCompletions(ctx context.Context, readAt time.Time, completions []Completion) error {
	return g.earnAway(ctx, func(q *db.Queries) error {
		startedAt, err := q.SaveTodoistSync(ctx, readAt.Unix())
		if err != nil {
			return oops.Wrapf(err, "save the time of the sync")
		}
		for _, c := range completions {
			if c.At.Unix() < startedAt {
				continue
			}
			if err := q.EarnCoins(ctx, db.EarnCoinsParams{
				Source: coinsFromTodoist, SourceKey: c.ID, Amount: int64(g.coinsPerTask), CreatedAt: c.At.Unix(),
			}); err != nil {
				return oops.Wrapf(err, "pay for completion %s", c.ID)
			}
		}
		return nil
	})
}
