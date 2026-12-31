// Package game holds the rules: what the player gets when, what the store has,
// and what becomes of a pack.
package game

import (
	"context"
	"database/sql"
	"errors"
	"math/rand/v2"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
)

var (
	// ErrNotFound means that there is no pack with the ID, or that it isn't open.
	ErrNotFound = errors.New("no such pack")
	// ErrInvalid means that the request can't be right.
	ErrInvalid = errors.New("invalid request")
	// ErrTooFewCoins means that the balance doesn't cover the price.
	ErrTooFewCoins = errors.New("too few coins")
	// ErrNoTicket means that there is no ticket to pay with.
	ErrNoTicket = errors.New("no ticket")
	// ErrTaken means that the number of a purchase was used for something else.
	ErrTaken = errors.New("the pack was taken")
)

// Metrics counts what happens in the game.
type Metrics interface {
	PackDrawn()
}

type Config struct {
	DB *db.DB
	// Sets are the ones there are packs of, in the order that they unlock.
	Sets []*catalogue.Set
	// Rand decides what is in packs, and on them. It must be safe for concurrent use.
	Rand rand.Source
	Now  func() time.Time
	// Location is the time zone that tickets and dates go by.
	Location *time.Location
	// CoinsPerTask is what a completed task earns, and PackPrice what a pack
	// costs. Changing them leaves coins that were earned or spent alone.
	CoinsPerTask int
	PackPrice    int
	// HasTodoist says whether anything calls SaveCompletions.
	HasTodoist bool
	Metrics    Metrics
	// News may be nil.
	News News
}

// sets are the ones there are packs of.
type sets []*catalogue.Set

func (s sets) find(id string) (*catalogue.Set, bool) {
	for _, set := range s {
		if set.ID == id {
			return set, true
		}
	}
	return nil, false
}

type Game struct {
	db           *db.DB
	sets         sets
	rand         rand.Source
	now          func() time.Time
	location     *time.Location
	coinsPerTask int
	packPrice    int
	hasTodoist   bool
	metrics      Metrics
	news         News
	startedAt    time.Time
}

func New(cfg Config) *Game {
	news := cfg.News
	if news == nil {
		news = noNews{}
	}
	return &Game{
		db: cfg.DB, sets: cfg.Sets, rand: cfg.Rand, now: cfg.Now, location: cfg.Location,
		coinsPerTask: cfg.CoinsPerTask, packPrice: cfg.PackPrice, hasTodoist: cfg.HasTodoist, metrics: cfg.Metrics, news: news, startedAt: cfg.Now(),
	}
}

// Start brings what the player has up to date. It runs before anything is served,
// so that the first look at home has everything.
func (g *Game) Start(ctx context.Context) error {
	if err := g.GrantDaily(ctx); err != nil {
		return oops.Wrapf(err, "grant daily tickets")
	}
	if err := g.UnlockSets(ctx); err != nil {
		return oops.Wrapf(err, "unlock sets")
	}
	return oops.Wrapf(g.PayOldDuplicates(ctx), "pay for old duplicates")
}

// Opening is an opened pack.
type Opening struct {
	PackID  int64
	Set     *catalogue.Set
	Wrapper catalogue.Wrapper
	// Cards are in the order they come out.
	Cards []PulledCard
	// Seen is how many of them were turned over.
	Seen     int
	Finished bool
}

// PulledCard is a card that came out of a pack.
type PulledCard struct {
	catalogue.Card
	// IsNew means that the player didn't have it before this pack.
	IsNew bool
	// Coins is what it gives as a duplicate, which is paid once the pack is finished.
	Coins int
}

// Home is what the player has, and what the store has, at one moment.
type Home struct {
	// NextTicketAt is in the past while the next ticket is late.
	NextTicketAt time.Time
	// Waiting are the packs that haven't been opened, the oldest first.
	Waiting []Pack
	// HalfOpen are the openings that aren't finished, the oldest first.
	HalfOpen []Opening
	Tickets  int
	Coins    int
	Store    Store
	// Sets has every set there is, also the ones that are still locked.
	Sets []SetProgress
}

func (g *Game) Home(ctx context.Context) (Home, error) {
	var home Home
	err := g.db.WithTx(ctx, func(q *db.Queries) error {
		var err error
		if home.NextTicketAt, err = g.nextTicketAt(ctx, q); err != nil {
			return err
		}
		if home.Waiting, err = g.waiting(ctx, q); err != nil {
			return err
		}
		if home.HalfOpen, err = g.halfOpen(ctx, q); err != nil {
			return err
		}
		tickets, err := q.CountTickets(ctx)
		if err != nil {
			return oops.Wrapf(err, "count tickets")
		}
		coins, err := q.GetBalance(ctx)
		if err != nil {
			return oops.Wrapf(err, "get balance")
		}
		home.Tickets, home.Coins = int(tickets), int(coins)
		if home.Sets, err = g.progress(ctx, q); err != nil {
			return err
		}
		home.Store, err = g.store(ctx, q, unlocked(home.Sets))
		return err
	})
	return home, err
}

func (g *Game) waiting(ctx context.Context, q *db.Queries) ([]Pack, error) {
	rows, err := q.ListWaitingPacks(ctx)
	if err != nil {
		return nil, oops.Wrapf(err, "list waiting packs")
	}
	var packs []Pack
	for _, row := range rows {
		p, err := g.loadPack(row)
		if err != nil {
			return nil, err
		}
		packs = append(packs, p)
	}
	return packs, nil
}

func (g *Game) halfOpen(ctx context.Context, q *db.Queries) ([]Opening, error) {
	rows, err := q.ListUnfinishedOpenings(ctx)
	if err != nil {
		return nil, oops.Wrapf(err, "list unfinished openings")
	}
	var openings []Opening
	for _, row := range rows {
		opening, err := g.load(ctx, q, row.Opening, row.Pack)
		if err != nil {
			return nil, err
		}
		openings = append(openings, opening)
	}
	return openings, nil
}

// Open opens a waiting pack and saves what was in it. One that is open already
// is returned as it is, so a request can be repeated.
func (g *Game) Open(ctx context.Context, packID int64) (Opening, error) {
	now := g.now()
	var opening Opening
	err := g.db.WithTx(ctx, func(q *db.Queries) error {
		row, err := q.GetOpening(ctx, packID)
		if err == nil {
			opening, err = g.load(ctx, q, row.Opening, row.Pack)
			return err
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return oops.Wrapf(err, "get opening")
		}

		found, err := q.GetPack(ctx, packID)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrNotFound
		}
		if err != nil {
			return oops.Wrapf(err, "get pack")
		}
		closed, err := g.loadPack(found)
		if err != nil {
			return err
		}

		drawn, err := g.draw(ctx, q, closed.Set)
		if err != nil {
			return err
		}
		cards, err := appraise(ctx, q, drawn)
		if err != nil {
			return err
		}
		opening = Opening{PackID: packID, Set: closed.Set, Wrapper: closed.Wrapper, Cards: cards}
		if err := save(ctx, q, opening, now); err != nil {
			return err
		}
		g.metrics.PackDrawn()
		return nil
	})
	if err != nil {
		return Opening{}, err
	}
	return opening, nil
}

// appraise tells the new cards of a pack from the duplicates, and what those earn.
func appraise(ctx context.Context, q *db.Queries, cards []catalogue.Card) ([]PulledCard, error) {
	owned, err := q.ListOwnedCards(ctx)
	if err != nil {
		return nil, oops.Wrapf(err, "list owned cards")
	}
	had := make(map[string]bool, len(owned))
	for _, id := range owned {
		had[id] = true
	}

	pulled := make([]PulledCard, len(cards))
	for i, c := range cards {
		if pulled[i], err = pull(c, !had[c.ID]); err != nil {
			return nil, err
		}
	}
	return pulled, nil
}

func pull(c catalogue.Card, isNew bool) (PulledCard, error) {
	if isNew {
		return PulledCard{Card: c, IsNew: true}, nil
	}
	value, err := duplicateValue(c)
	return PulledCard{Card: c, Coins: value}, err
}

func save(ctx context.Context, q *db.Queries, o Opening, now time.Time) error {
	if err := q.InsertOpening(ctx, db.InsertOpeningParams{PackID: o.PackID, OpenedAt: now.Unix()}); err != nil {
		return oops.Wrapf(err, "insert opening")
	}
	for i, c := range o.Cards {
		var isNew int64
		if c.IsNew {
			isNew = 1
		}
		if err := q.InsertOpeningCard(ctx, db.InsertOpeningCardParams{
			PackID: o.PackID, Position: int64(i), CardID: c.ID, IsNew: isNew,
		}); err != nil {
			return oops.Wrapf(err, "insert card %d", i)
		}
	}
	return nil
}

// GetOpening returns a pack that was opened before.
func (g *Game) GetOpening(ctx context.Context, packID int64) (Opening, error) {
	var opening Opening
	err := g.db.WithTx(ctx, func(q *db.Queries) error {
		var err error
		opening, err = g.find(ctx, q, packID)
		return err
	})
	return opening, err
}

// MarkSeen records that the first n cards were turned over. It never takes any back.
func (g *Game) MarkSeen(ctx context.Context, packID int64, n int) error {
	return g.db.WithTx(ctx, func(q *db.Queries) error {
		opening, err := g.find(ctx, q, packID)
		if err != nil {
			return err
		}
		if n < 0 || n > len(opening.Cards) {
			return oops.Wrapf(ErrInvalid, "can't have seen %d of %d cards", n, len(opening.Cards))
		}
		return oops.Wrapf(q.RaiseSeen(ctx, db.RaiseSeenParams{PackID: packID, Seen: int64(n)}), "save progress")
	})
}

// Finish records that the summary was reached, pays for the duplicates, and
// unlocks the next set if this was the last pack it took.
// Doing it again changes nothing.
func (g *Game) Finish(ctx context.Context, packID int64) error {
	return g.db.WithTx(ctx, func(q *db.Queries) error {
		opening, err := g.find(ctx, q, packID)
		if err != nil || opening.Finished {
			return err
		}
		finishedAt := sql.NullInt64{Int64: g.now().Unix(), Valid: true}
		if err := q.FinishOpening(ctx, db.FinishOpeningParams{PackID: packID, FinishedAt: finishedAt}); err != nil {
			return oops.Wrapf(err, "finish opening")
		}
		if _, _, err := g.payDuplicates(ctx, q); err != nil {
			return err
		}
		return g.unlockSets(ctx, q)
	})
}

func (g *Game) find(ctx context.Context, q *db.Queries, packID int64) (Opening, error) {
	row, err := q.GetOpening(ctx, packID)
	if errors.Is(err, sql.ErrNoRows) {
		return Opening{}, ErrNotFound
	}
	if err != nil {
		return Opening{}, oops.Wrapf(err, "get opening")
	}
	return g.load(ctx, q, row.Opening, row.Pack)
}

// load looks up what the stored IDs stand for.
func (g *Game) load(ctx context.Context, q *db.Queries, row db.Opening, from db.Pack) (Opening, error) {
	set, wrapper, err := g.design(from.SetID, from.WrapperID)
	if err != nil {
		return Opening{}, oops.Wrapf(err, "load pack %d", row.PackID)
	}
	cards, err := q.ListOpeningCards(ctx, row.PackID)
	if err != nil {
		return Opening{}, oops.Wrapf(err, "list cards of opening")
	}

	opening := Opening{PackID: row.PackID, Set: set, Wrapper: wrapper, Seen: int(row.Seen), Finished: row.FinishedAt.Valid}
	for _, c := range cards {
		card, ok := set.Card(c.CardID)
		if !ok {
			return Opening{}, oops.Errorf("pack %d has the unknown card %q", row.PackID, c.CardID)
		}
		pulled, err := pull(card, c.IsNew == 1)
		if err != nil {
			return Opening{}, err
		}
		if c.Paid.Valid {
			pulled.Coins = int(c.Paid.Int64)
		}
		opening.Cards = append(opening.Cards, pulled)
	}
	return opening, nil
}

// design looks up a set and one of its wrappers.
func (g *Game) design(setID, wrapperID string) (*catalogue.Set, catalogue.Wrapper, error) {
	set, ok := g.sets.find(setID)
	if !ok {
		return nil, catalogue.Wrapper{}, oops.Errorf("unknown set %q", setID)
	}
	wrapper, ok := set.Wrapper(wrapperID)
	if !ok {
		return nil, catalogue.Wrapper{}, oops.Errorf("%s has no wrapper %q", setID, wrapperID)
	}
	return set, wrapper, nil
}
