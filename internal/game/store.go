package game

import (
	"context"
	"database/sql"
	"errors"
	"log/slog"
	"math/rand/v2"
	"strconv"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/pack"
)

// sourceStore is where a pack comes from that was taken off its peg. Its key is
// the number of the purchase, as it is for the coins or the ticket that paid.
const sourceStore = "store"

// Payment is a way to pay for a pack. Its values are mirrored in web/src/api.ts.
type Payment string

const (
	WithTicket Payment = "ticket"
	WithCoins  Payment = "coins"
)

// Pack is a pack from the outside: a set and a wrapper. What is in it is an Opening.
type Pack struct {
	ID      int64
	Set     *catalogue.Set
	Wrapper catalogue.Wrapper
	// IsGift means that it is the first one of its set, which came when the set was unlocked.
	IsGift bool
}

// Lane is an unlocked set's place in the store, with the pack in front.
type Lane struct {
	Set     *catalogue.Set
	Wrapper catalogue.Wrapper
	// LastPurchase is the number of the last purchase from this lane, or 0. It
	// tells one front pack from the next, which may have the same wrapper.
	LastPurchase int64
}

// Store is what the store has. Every purchase changes it, and with it
// NextPurchase, so that number stands for the packs that were in front.
type Store struct {
	// NextPurchase is the number to take the next pack with.
	NextPurchase int64
	// CoinPrice is what a pack costs without a ticket.
	CoinPrice int
	Lanes     []Lane
}

// drawFront decides which pack comes to the front of a set's lane.
func (g *Game) drawFront(ctx context.Context, q *db.Queries, set *catalogue.Set) error {
	// r[impl store.front.stays]
	wrapper := pack.DrawWrapper(set, rand.New(g.rand))
	return oops.Wrapf(q.SetLane(ctx, db.SetLaneParams{SetID: set.ID, WrapperID: wrapper.ID}), "put a pack in front of %s", set.ID)
}

// lanesBySet returns the lanes by the ID of their set.
func lanesBySet(ctx context.Context, q *db.Queries) (map[string]db.ListLanesRow, error) {
	rows, err := q.ListLanes(ctx)
	if err != nil {
		return nil, oops.Wrapf(err, "list lanes")
	}
	lanes := make(map[string]db.ListLanesRow, len(rows))
	for _, row := range rows {
		lanes[row.SetID] = row
	}
	return lanes, nil
}

func (g *Game) store(ctx context.Context, q *db.Queries, open sets) (Store, error) {
	last, err := q.GetLastPurchase(ctx)
	if err != nil {
		return Store{}, oops.Wrapf(err, "get the last purchase")
	}
	lanes, err := lanesBySet(ctx, q)
	if err != nil {
		return Store{}, err
	}
	// r[impl store.purchase.number]
	store := Store{NextPurchase: last + 1, CoinPrice: g.packPrice}
	// r[impl store.lanes]
	for _, set := range open {
		lane := lanes[set.ID]
		_, wrapper, err := g.design(set.ID, lane.WrapperID)
		if err != nil {
			return Store{}, oops.Wrapf(err, "find the pack in front")
		}
		// r[impl store.front.identity]
		store.Lanes = append(store.Lanes, Lane{Set: set, Wrapper: wrapper, LastPurchase: lane.LastPurchase})
	}
	return store, nil
}

// TakePack takes the pack in front of a set's lane, as the purchase with this
// number, which must be the next one.
//
// A number that was used returns the pack it took, which may be open by now, so
// a request can be repeated. That is the pack the player saw, as the number
// stands for what was in front. If it took a pack of another set, the error is
// ErrTaken.
func (g *Game) TakePack(ctx context.Context, number int64, setID string, payment Payment) (Pack, error) {
	// r[impl store.purchase.locked]
	set, ok := g.sets.find(setID)
	if !ok {
		return Pack{}, oops.Wrapf(ErrInvalid, "unknown set %q", setID)
	}
	var taken Pack
	isNew := false
	// r[impl store.purchase.atomic]
	err := g.db.WithTx(ctx, func(q *db.Queries) error {
		last, err := q.GetLastPurchase(ctx)
		if err != nil {
			return oops.Wrapf(err, "get the last purchase")
		}
		// r[impl store.purchase.skipped]
		if number < 1 || number > last+1 {
			return oops.Wrapf(ErrInvalid, "purchase %d isn't the next one, %d", number, last+1)
		}
		key := strconv.FormatInt(number, 10)
		// r[impl store.purchase.repeat]
		if number <= last {
			taken, err = g.takenBefore(ctx, q, key, set)
			return err
		}

		progress, err := g.progress(ctx, q)
		if err != nil {
			return err
		}
		// r[impl store.purchase.locked]
		if _, ok := unlocked(progress).find(set.ID); !ok {
			return oops.Wrapf(ErrInvalid, "%s is still locked", set.ID)
		}

		now := g.now().Unix()
		if err := g.pay(ctx, q, payment, key, now); err != nil {
			return err
		}
		lanes, err := lanesBySet(ctx, q)
		if err != nil {
			return err
		}
		// r[impl store.front.is-sold]
		row, err := q.InsertPack(ctx, db.InsertPackParams{Source: sourceStore, SourceKey: key, GrantedAt: now, SetID: set.ID, WrapperID: lanes[set.ID].WrapperID})
		if err != nil {
			return oops.Wrapf(err, "add the pack of purchase %d", number)
		}
		if taken, err = g.loadPack(row); err != nil {
			return err
		}
		isNew = true
		return g.drawFront(ctx, q, set)
	})
	if err != nil {
		return Pack{}, err
	}
	if isNew {
		slog.InfoContext(ctx, "Sold pack", "purchase", number, "set", set.ID, "payment", payment)
	}
	return taken, nil
}

func (g *Game) takenBefore(ctx context.Context, q *db.Queries, key string, set *catalogue.Set) (Pack, error) {
	row, err := q.GetPackBySource(ctx, db.GetPackBySourceParams{Source: sourceStore, SourceKey: key})
	// r[impl store.purchase.taken]
	// r[impl store.purchase.taken-by-ticket]
	// Packs from before there were tickets may have become one, and then they are gone.
	if errors.Is(err, sql.ErrNoRows) || err == nil && row.SetID != set.ID {
		return Pack{}, ErrTaken
	}
	if err != nil {
		return Pack{}, oops.Wrapf(err, "get the pack of purchase %s", key)
	}
	return g.loadPack(row)
}

// pay takes what a pack costs, as the purchase with this key.
func (g *Game) pay(ctx context.Context, q *db.Queries, payment Payment, key string, now int64) error {
	// r[impl store.purchase.price]
	// r[impl store.purchase.unaffordable]
	switch payment {
	case WithTicket:
		tickets, err := q.CountTickets(ctx)
		if err != nil {
			return oops.Wrapf(err, "count tickets")
		}
		if tickets < 1 {
			return ErrNoTicket
		}
		return oops.Wrapf(q.InsertTicket(ctx, db.InsertTicketParams{Source: ticketForPack, SourceKey: key, Amount: -1, CreatedAt: now}), "use a ticket")
	case WithCoins:
		coins, err := q.GetBalance(ctx)
		if err != nil {
			return oops.Wrapf(err, "get balance")
		}
		if coins < int64(g.packPrice) {
			return ErrTooFewCoins
		}
		// r[impl store.price.past]
		return oops.Wrapf(q.SpendCoins(ctx, db.SpendCoinsParams{Source: coinsForPack, SourceKey: key, Amount: -int64(g.packPrice), CreatedAt: now}), "spend coins")
	}
	return oops.Wrapf(ErrInvalid, "can't pay with %q", payment)
}

func (g *Game) loadPack(row db.Pack) (Pack, error) {
	set, wrapper, err := g.design(row.SetID, row.WrapperID)
	return Pack{ID: row.ID, Set: set, Wrapper: wrapper, IsGift: row.Source == sourceUnlock}, oops.Wrapf(err, "load pack %d", row.ID)
}
