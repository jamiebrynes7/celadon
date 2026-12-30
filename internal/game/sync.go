package game

import (
	"context"
	"database/sql"
	"errors"
	"time"

	"github.com/samber/oops"
)

const (
	// staleAfter is how old the last sync may be, which is far more than the time between two.
	staleAfter = time.Hour
	// firstSyncGrace is how long after the start the very first sync may take.
	firstSyncGrace = 2 * time.Minute
)

// SyncStatus is how reading Todoist is going.
type SyncStatus struct {
	// SyncedAt is when Todoist was last read, or zero if it never was.
	SyncedAt time.Time
	// IsStale means that the sync has stopped working, so coins may be missing.
	IsStale bool
}

// TodoistSync returns how reading Todoist is going, and false if nothing reads it.
func (g *Game) TodoistSync(ctx context.Context) (SyncStatus, bool, error) {
	if !g.hasTodoist {
		return SyncStatus{}, false, nil
	}
	at, err := g.CompletionsSyncedAt(ctx)
	if err != nil {
		return SyncStatus{}, false, err
	}
	if at.IsZero() {
		return SyncStatus{IsStale: g.now().Sub(g.startedAt) > firstSyncGrace}, true, nil
	}
	return SyncStatus{SyncedAt: at, IsStale: g.now().Sub(at) > staleAfter}, true, nil
}

// CompletionsSyncedAt returns the time of the last SaveCompletions, or zero if there was none.
func (g *Game) CompletionsSyncedAt(ctx context.Context) (time.Time, error) {
	sync, err := g.db.GetTodoistSync(ctx)
	if errors.Is(err, sql.ErrNoRows) {
		return time.Time{}, nil
	}
	if err != nil {
		return time.Time{}, oops.Wrapf(err, "get the last sync")
	}
	if !sync.LastSyncedAt.Valid {
		return time.Time{}, nil
	}
	return time.Unix(sync.LastSyncedAt.Int64, 0), nil
}
