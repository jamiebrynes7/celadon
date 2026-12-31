package todoist

import (
	"context"
	"log/slog"
	"sync"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/game"
)

const (
	// syncInterval is the wait after one sync finishes before the next. Todoist
	// limits how often it may be read. It must stay well under the hour after
	// which the game calls a sync stale.
	syncInterval = 5 * time.Minute
	// lookBack is how long before the last sync each one starts, for tasks that
	// were completed offline and reach Todoist late.
	lookBack = 7 * 24 * time.Hour
)

// Store keeps the completions.
type Store interface {
	// CompletionsSyncedAt is the readAt of the last SaveCompletions, or zero.
	CompletionsSyncedAt(ctx context.Context) (time.Time, error)
	SaveCompletions(ctx context.Context, readAt time.Time, completions []game.Completion) error
}

// Metrics records the sync's health.
type Metrics interface {
	TodoistStarted(lastSync time.Time)
	TodoistSynced(at time.Time)
	TodoistSyncFailed()
}

// Syncer copies completed tasks from Todoist into the game. A sync that
// fails or panics is recorded and tried again, so it can't take the game down.
type Syncer struct {
	client  *Client
	store   Store
	metrics Metrics
	// mu is held during a sync, because the client can only do one at a time.
	mu sync.Mutex
}

func NewSyncer(client *Client, store Store, m Metrics) *Syncer {
	return &Syncer{client: client, store: store, metrics: m}
}

// Run syncs now and then a full interval after each sync finishes, until ctx
// ends.
func (s *Syncer) Run(ctx context.Context) {
	last, err := s.store.CompletionsSyncedAt(ctx)
	if err != nil {
		slog.ErrorContext(ctx, "Get the last Todoist sync", "error", err)
	}
	if last.IsZero() {
		last = time.Now()
	}
	s.metrics.TodoistStarted(last)
	for {
		s.Sync(ctx)
		select {
		case <-ctx.Done():
			return
		case <-time.After(syncInterval):
		}
	}
}

// Sync runs one sync and records how it went. It waits for one that is under way.
func (s *Syncer) Sync(ctx context.Context) {
	s.mu.Lock()
	defer s.mu.Unlock()
	readAt := time.Now()
	err := s.sync(ctx, readAt)
	switch {
	case err != nil && ctx.Err() != nil:
		slog.WarnContext(ctx, "Todoist sync cancelled", "error", err)
	case err != nil:
		s.metrics.TodoistSyncFailed()
		slog.ErrorContext(ctx, "Todoist sync failed", "error", err)
	default:
		s.metrics.TodoistSynced(readAt)
	}
}

func (s *Syncer) sync(ctx context.Context, readAt time.Time) (err error) {
	defer func() {
		if r := recover(); r != nil {
			err = oops.Errorf("panic: %v", r)
		}
	}()

	last, err := s.store.CompletionsSyncedAt(ctx)
	if err != nil {
		return err
	}
	// Nothing from before the first sync counts, so it only looks from now on.
	since := readAt
	if !last.IsZero() {
		since = last.Add(-lookBack)
	}
	completions, err := s.client.Completions(ctx, since)
	if err != nil {
		return err
	}
	return s.store.SaveCompletions(ctx, readAt, completions)
}
