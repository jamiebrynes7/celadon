package main

import (
	"context"
	"database/sql"
	"slices"
	"strconv"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/game"
)

const (
	// perPack is how many cards collect puts into a pack.
	perPack = 11
	// historyDays is how long ago the first pack was opened. There is one per day, so no more packs than this.
	historyDays = 60
	// sourceDemo is where tickets and coins come from that a situation gives.
	sourceDemo = "demo"
)

// player writes what a player has into a new database, for a situation to be
// put together from. After the first error it does nothing more, and err has it.
type player struct {
	ctx  context.Context
	q    *db.Queries
	sets []*catalogue.Set
	now  time.Time
	err  error

	packs  int
	bySet  map[string]int
	bought int
	owned  map[string]bool
	// withoutHolo is how many packs there have been since the last with a holo.
	withoutHolo int
	// hasTodoist means that the server reads it.
	hasTodoist bool
	// seeds has what decides the cards of the waiting packs, by their ID.
	seeds map[int64]uint64
	// plain is how many of the waiting packs have no holo.
	plain int
}

func newPlayer(ctx context.Context, q *db.Queries, sets []*catalogue.Set, now time.Time) *player {
	return &player{ctx: ctx, q: q, sets: sets, now: now, hasTodoist: true, bySet: map[string]int{}, owned: map[string]bool{}, seeds: map[int64]uint64{}}
}

func (p *player) check(err error, doing string) bool {
	if p.err == nil {
		p.err = oops.Wrapf(err, "%s", doing)
	}
	return p.err == nil
}

// withoutTodoist has the server read no Todoist, as one without a token.
func (p *player) withoutTodoist() { p.hasTodoist = false }

// tickets sets how many there are. The game itself grants the first, for today.
func (p *player) tickets(n int) {
	if p.err != nil {
		return
	}
	p.check(p.q.InsertTicket(p.ctx, db.InsertTicketParams{Source: sourceDemo, SourceKey: "start", Amount: int64(n - 1), CreatedAt: p.now.Unix()}), "give tickets")
}

// coins gives this many. What the duplicates of finished packs earn is on top.
func (p *player) coins(n int) {
	if p.err != nil {
		return
	}
	p.check(p.q.EarnCoins(p.ctx, db.EarnCoinsParams{Source: sourceDemo, SourceKey: "start", Amount: int64(n), CreatedAt: p.now.Unix()}), "give coins")
}

// waiting gives a pack that is still closed. The cards that come out are those of
// the wish. These packs come last, because what is opened after them could break it.
func (p *player) waiting(setID string, wish wish) {
	set := p.set(setID)
	if p.err != nil {
		return
	}
	seed, cards, err := draw(set, p.packs, wish, p.isNew)
	if !p.check(err, "find the cards of a waiting pack") {
		return
	}
	if id := p.take(set); p.err == nil {
		p.seeds[id] = seed
	}
	if !hasHolo(cards) {
		p.plain++
	}
	// After too many packs without a holo, the game puts one in by itself, whatever the wish.
	// The waiting packs can be opened in any order, so the last may come after all other plain ones.
	before := p.withoutHolo + p.plain
	if p.plain == len(p.seeds) {
		before--
	}
	if before >= game.MaxWithoutHolo {
		p.check(oops.Errorf("%d packs without a holo may come before it, and the game allows %d. Open one with a holo, or let fewer wait", before, game.MaxWithoutHolo-1), "keep a waiting pack's wish")
	}
}

// opened gives a pack with this many cards turned over. With all of them it is finished.
func (p *player) opened(setID string, seen int, wish wish) {
	set := p.set(setID)
	if p.err != nil {
		return
	}
	_, cards, err := draw(set, p.packs, wish, p.isNew)
	if p.check(err, "find the cards of an opened pack") {
		p.open(set, cards, seen)
	}
}

// collected gives exactly these cards, in as many finished packs as it takes.
func (p *player) collected(setID string, cards []catalogue.Card) {
	set := p.set(setID)
	for len(cards) > 0 && p.err == nil {
		n := min(perPack, len(cards))
		p.open(set, cards[:n], n)
		cards = cards[n:]
	}
}

func (p *player) open(set *catalogue.Set, cards []catalogue.Card, seen int) {
	if len(p.seeds) > 0 {
		p.check(oops.Errorf("a pack waits already, and those come last"), "open a pack")
		return
	}
	at := p.now.AddDate(0, 0, p.packs-historyDays)
	id := p.take(set)
	if p.err != nil || !p.check(p.q.InsertOpening(p.ctx, db.InsertOpeningParams{PackID: id, OpenedAt: at.Unix()}), "open a pack") {
		return
	}
	for i, c := range cards {
		var isNew int64
		if p.isNew(c) {
			isNew = 1
		}
		if !p.check(p.q.InsertOpeningCard(p.ctx, db.InsertOpeningCardParams{PackID: id, Position: int64(i), CardID: c.ID, IsNew: isNew}), "add a card") {
			return
		}
	}
	p.withoutHolo++
	for _, c := range cards {
		p.owned[c.ID] = true
	}
	if hasHolo(cards) {
		p.withoutHolo = 0
	}
	if !p.check(p.q.RaiseSeen(p.ctx, db.RaiseSeenParams{PackID: id, Seen: int64(seen)}), "turn cards over") || seen < len(cards) {
		return
	}
	finishedAt := sql.NullInt64{Int64: at.Add(time.Minute).Unix(), Valid: true}
	p.check(p.q.FinishOpening(p.ctx, db.FinishOpeningParams{PackID: id, FinishedAt: finishedAt}), "finish a pack")
}

// take gives a closed pack, in the set's next wrapper. The first pack of every
// set but the first is a gift, as in the game.
func (p *player) take(set *catalogue.Set) int64 {
	if p.packs >= historyDays {
		p.check(oops.Errorf("there are more than %d packs", historyDays), "add a pack")
		return 0
	}
	params := db.InsertPackParams{
		Source: "store", GrantedAt: p.now.AddDate(0, 0, p.packs-historyDays).Unix(),
		SetID: set.ID, WrapperID: set.Wrappers[p.bySet[set.ID]%len(set.Wrappers)].ID,
	}
	if p.bySet[set.ID] == 0 && set != p.sets[0] {
		params.Source, params.SourceKey = "unlock", set.ID
	} else {
		p.bought++
		params.SourceKey = strconv.Itoa(p.bought)
	}
	row, err := p.q.InsertPack(p.ctx, params)
	p.check(err, "add a pack")
	p.packs++
	p.bySet[set.ID]++
	return row.ID
}

func hasHolo(cards []catalogue.Card) bool {
	return slices.ContainsFunc(cards, func(c catalogue.Card) bool { return c.Rarity.IsHolo() })
}

func (p *player) isNew(c catalogue.Card) bool { return !p.owned[c.ID] }

func (p *player) set(id string) *catalogue.Set {
	for _, s := range p.sets {
		if s.ID == id {
			return s
		}
	}
	p.check(oops.Errorf("there is no set %q", id), "find a set")
	return &catalogue.Set{ID: id}
}
