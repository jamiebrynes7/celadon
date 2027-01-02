package game

import (
	"context"
	"database/sql"
	"errors"
	"log/slog"
	"math/rand/v2"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/pack"
)

// sourceUnlock is where the first pack of a set comes from, which is a gift. Its
// key is the set's ID, so a set never gives two.
const sourceUnlock = "unlock"

// SetProgress is how far the player is with a set. The store has only the ones
// that are unlocked.
type SetProgress struct {
	Set        *catalogue.Set
	IsUnlocked bool
	// Seen is how many of the Needed cards the player turned over. All of them, in
	// finished packs, unlock the next set.
	Seen, Needed int
}

// progress tells how far the player is with every set. Which ones are unlocked
// isn't stored, because it follows from the finished packs.
func (g *Game) progress(ctx context.Context, q *db.Queries) ([]SetProgress, error) {
	rows, err := q.ListSeenCards(ctx)
	if err != nil {
		return nil, oops.Wrapf(err, "list seen cards")
	}
	seen, finished := map[string]bool{}, map[string]bool{}
	for _, row := range rows {
		seen[row.CardID], finished[row.CardID] = true, row.IsFinished == 1
	}

	progress := make([]SetProgress, len(g.sets))
	isUnlocked := true
	for i, set := range g.sets {
		p := SetProgress{Set: set, IsUnlocked: isUnlocked}
		for _, c := range set.Needed() {
			p.Needed++
			if seen[c.ID] {
				p.Seen++
			}
			isUnlocked = isUnlocked && finished[c.ID]
		}
		progress[i] = p
	}
	return progress, nil
}

// unlocked returns the sets that the store sells, in the order of their lanes.
func unlocked(progress []SetProgress) sets {
	var open sets
	for _, p := range progress {
		if p.IsUnlocked {
			open = append(open, p.Set)
		}
	}
	return open
}

// UnlockSets opens the lane of every set that is unlocked and has none yet, and
// gives its first pack. It runs at the start too, for a set that was added after
// the one before it was complete. Doing it again changes nothing.
func (g *Game) UnlockSets(ctx context.Context) error {
	return g.db.WithTx(ctx, func(q *db.Queries) error { return g.unlockSets(ctx, q) })
}

func (g *Game) unlockSets(ctx context.Context, q *db.Queries) error {
	progress, err := g.progress(ctx, q)
	if err != nil {
		return err
	}
	lanes, err := lanesBySet(ctx, q)
	if err != nil {
		return err
	}
	for i, set := range unlocked(progress) {
		// r[impl store.front.stays]
		if _, ok := lanes[set.ID]; !ok {
			if err := g.drawFront(ctx, q, set); err != nil {
				return err
			}
		}
		// The first set was never locked.
		if i == 0 {
			continue
		}
		if err := g.giveFirst(ctx, q, set); err != nil {
			return err
		}
	}
	return nil
}

// giveFirst gives the first pack of a set, unless it was given before.
func (g *Game) giveFirst(ctx context.Context, q *db.Queries, set *catalogue.Set) error {
	_, err := q.GetPackBySource(ctx, db.GetPackBySourceParams{Source: sourceUnlock, SourceKey: set.ID})
	if err == nil {
		return nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return oops.Wrapf(err, "get the first pack of %s", set.ID)
	}
	wrapper := pack.DrawWrapper(set, rand.New(g.rand))
	if _, err := q.InsertPack(ctx, db.InsertPackParams{
		Source: sourceUnlock, SourceKey: set.ID, GrantedAt: g.now().Unix(), SetID: set.ID, WrapperID: wrapper.ID,
	}); err != nil {
		return oops.Wrapf(err, "give the first pack of %s", set.ID)
	}
	slog.InfoContext(ctx, "Unlocked set", "set", set.ID)
	return nil
}
