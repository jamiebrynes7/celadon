package http

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/game"
	"github.com/jamiebrynes7/celadon/internal/images"
	"github.com/jamiebrynes7/celadon/internal/notify"
)

// The types below are mirrored in web/src/api.ts and in Answers.swift of the
// iPhone app, which reads the examples that TestExamples writes. An image's URL is
// left out until the image has been downloaded.

type homeResponse struct {
	// Now and NextTicketAt are Unix milliseconds. With both, the page can count
	// down although its own clock is wrong.
	Now          int64 `json:"now"`
	NextTicketAt int64 `json:"nextTicketAt"`

	// Waiting and HalfOpen have the oldest first.
	Waiting  []packResponse     `json:"waiting"`
	HalfOpen []halfOpenResponse `json:"halfOpen"`

	Tickets int           `json:"tickets"`
	Coins   int           `json:"coins"`
	Store   storeResponse `json:"store"`
	// Sets has every set there is, in the order that they unlock.
	Sets []progressResponse `json:"sets"`
	// Sync is left out if there is no Todoist to read.
	Sync *syncResponse `json:"sync,omitempty"`
}

type packResponse struct {
	ID      int64           `json:"id"`
	Set     setResponse     `json:"set"`
	Wrapper wrapperResponse `json:"wrapper"`
	// IsGift means that it is the first pack of a set, which came when that was unlocked.
	IsGift bool `json:"isGift"`
}

// progressResponse is how far the player is with a set. Only the unlocked ones
// have a lane in the store.
type progressResponse struct {
	Set setResponse `json:"set"`
	// Seen is how many of the Needed cards were turned over. All of them unlock the
	// next set.
	Seen   int `json:"seen"`
	Needed int `json:"needed"`
}

type storeResponse struct {
	// NextPurchase is the number to take the next pack with.
	NextPurchase int64 `json:"nextPurchase"`
	// CoinPrice is what a pack costs without a ticket.
	CoinPrice int            `json:"coinPrice"`
	Lanes     []laneResponse `json:"lanes"`
}

// laneResponse is the pack in front of a set's lane.
type laneResponse struct {
	Set     setResponse     `json:"set"`
	Wrapper wrapperResponse `json:"wrapper"`
	// LastPurchase is the number of the last purchase from this lane, or 0. It
	// changes with every pack that comes to the front.
	LastPurchase int64 `json:"lastPurchase"`
}

type syncResponse struct {
	// SyncedAt is in Unix milliseconds, and left out until Todoist was first read.
	SyncedAt int64 `json:"syncedAt,omitempty"`
	// IsStale means that the sync has stopped working.
	IsStale bool `json:"isStale"`
}

type halfOpenResponse struct {
	ID       int64           `json:"id"`
	Set      setResponse     `json:"set"`
	Wrapper  wrapperResponse `json:"wrapper"`
	CardBack string          `json:"cardBack,omitempty"`
	Cards    int             `json:"cards"`
	Seen     int             `json:"seen"`
}

type openingResponse struct {
	ID       int64           `json:"id"`
	Set      setResponse     `json:"set"`
	Foil     string          `json:"foil"`
	CardBack string          `json:"cardBack,omitempty"`
	Wrapper  wrapperResponse `json:"wrapper"`
	Cards    []cardResponse  `json:"cards"`
	Seen     int             `json:"seen"`
	Finished bool            `json:"finished"`
}

type setResponse struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

func newSetResponse(s *catalogue.Set) setResponse { return setResponse{ID: s.ID, Name: s.Name} }

type wrapperResponse struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	Tint  string `json:"tint"`
	Front string `json:"front,omitempty"`
	Back  string `json:"back,omitempty"`
}

type cardResponse struct {
	ID     string           `json:"id"`
	Number string           `json:"number"`
	Name   string           `json:"name"`
	Rarity catalogue.Rarity `json:"rarity"`
	Type   string           `json:"type"`
	Image  string           `json:"image,omitempty"`
	Small  string           `json:"small,omitempty"`
	// Mask is set for holos only.
	Mask string `json:"mask,omitempty"`
	// IsNew means that the player didn't have the card before this pack.
	IsNew bool `json:"isNew"`
	// Coins is what the card gives as a duplicate, and 0 for a new one. They are
	// paid once the pack is finished.
	Coins int `json:"coins"`
}

type errorResponse struct {
	Error string `json:"error"`
}

// maxBody is far more than any request needs.
const maxBody = 1 << 12

type api struct {
	game   *game.Game
	images *images.Store
	masks  *masks
	// notifier is nil if the server sends no notifications.
	notifier *notify.Notifier
	now      func() time.Time
}

func (a *api) home(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	home, err := a.game.Home(ctx)
	if err != nil {
		fail(w, r, err)
		return
	}
	sync, err := a.sync(ctx)
	if err != nil {
		fail(w, r, err)
		return
	}
	resp := homeResponse{
		Now:          a.now().UnixMilli(),
		NextTicketAt: home.NextTicketAt.UnixMilli(),
		Waiting:      []packResponse{},
		HalfOpen:     []halfOpenResponse{},
		Tickets:      home.Tickets,
		Coins:        home.Coins,
		Store:        storeResponse{NextPurchase: home.Store.NextPurchase, CoinPrice: home.Store.CoinPrice},
		Sync:         sync,
	}
	for _, p := range home.Waiting {
		resp.Waiting = append(resp.Waiting, a.pack(p))
	}
	for _, o := range home.HalfOpen {
		resp.HalfOpen = append(resp.HalfOpen, halfOpenResponse{
			ID: o.PackID, Set: newSetResponse(o.Set), Wrapper: a.wrapper(o.Wrapper), CardBack: a.imageURL(o.Set.CardBack), Cards: len(o.Cards), Seen: o.Seen,
		})
	}
	for _, p := range home.Sets {
		resp.Sets = append(resp.Sets, progressResponse{Set: newSetResponse(p.Set), Seen: p.Seen, Needed: p.Needed})
	}
	for _, l := range home.Store.Lanes {
		resp.Store.Lanes = append(resp.Store.Lanes, laneResponse{Set: newSetResponse(l.Set), Wrapper: a.wrapper(l.Wrapper), LastPurchase: l.LastPurchase})
	}
	write(w, r, http.StatusOK, resp)
}

func (a *api) pack(p game.Pack) packResponse {
	return packResponse{ID: p.ID, Set: newSetResponse(p.Set), Wrapper: a.wrapper(p.Wrapper), IsGift: p.IsGift}
}

// sync returns nil if there is no Todoist to read.
func (a *api) sync(ctx context.Context) (*syncResponse, error) {
	status, ok, err := a.game.TodoistSync(ctx)
	if err != nil || !ok {
		return nil, err
	}
	resp := &syncResponse{IsStale: status.IsStale}
	if !status.SyncedAt.IsZero() {
		resp.SyncedAt = status.SyncedAt.UnixMilli()
	}
	return resp, nil
}

func (a *api) take(w http.ResponseWriter, r *http.Request) {
	number, err := strconv.ParseInt(r.PathValue("number"), 10, 64)
	if err != nil {
		fail(w, r, oops.Wrapf(game.ErrInvalid, "the purchase's number isn't a number"))
		return
	}
	var body struct {
		Set     string       `json:"set"`
		Payment game.Payment `json:"payment"`
	}
	if err := read(w, r, &body); err != nil {
		fail(w, r, err)
		return
	}
	pack, err := a.game.TakePack(r.Context(), number, body.Set, body.Payment)
	if err != nil {
		fail(w, r, err)
		return
	}
	write(w, r, http.StatusOK, a.pack(pack))
}

func (a *api) open(w http.ResponseWriter, r *http.Request) {
	id, err := packID(r)
	if err != nil {
		fail(w, r, err)
		return
	}
	a.respond(w, r)(a.game.Open(r.Context(), id))
}

func (a *api) opening(w http.ResponseWriter, r *http.Request) {
	id, err := packID(r)
	if err != nil {
		fail(w, r, err)
		return
	}
	a.respond(w, r)(a.game.GetOpening(r.Context(), id))
}

func (a *api) see(w http.ResponseWriter, r *http.Request) {
	id, err := packID(r)
	if err != nil {
		fail(w, r, err)
		return
	}
	var body struct {
		Seen int `json:"seen"`
	}
	if err := read(w, r, &body); err != nil {
		fail(w, r, err)
		return
	}
	if err := a.game.MarkSeen(r.Context(), id, body.Seen); err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (a *api) finish(w http.ResponseWriter, r *http.Request) {
	id, err := packID(r)
	if err != nil {
		fail(w, r, err)
		return
	}
	if err := a.game.Finish(r.Context(), id); err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func packID(r *http.Request) (int64, error) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		return 0, oops.Wrapf(game.ErrInvalid, "the pack's ID isn't a number")
	}
	return id, nil
}

func (a *api) respond(w http.ResponseWriter, r *http.Request) func(game.Opening, error) {
	return func(o game.Opening, err error) {
		if err != nil {
			fail(w, r, err)
			return
		}
		resp := openingResponse{
			ID:       o.PackID,
			Set:      newSetResponse(o.Set),
			Foil:     o.Set.Foil,
			CardBack: a.imageURL(o.Set.CardBack),
			Wrapper:  a.wrapper(o.Wrapper),
			Seen:     o.Seen,
			Finished: o.Finished,
		}
		for _, c := range o.Cards {
			resp.Cards = append(resp.Cards, a.card(c))
		}
		write(w, r, http.StatusOK, resp)
	}
}

func (a *api) wrapper(w catalogue.Wrapper) wrapperResponse {
	return wrapperResponse{ID: w.ID, Name: w.Name, Tint: w.Tint, Front: a.imageURL(w.Front()), Back: a.imageURL(w.Back())}
}

func (a *api) card(c game.PulledCard) cardResponse {
	return cardResponse{
		ID:     c.ID,
		Number: c.Number,
		Name:   c.Name,
		Rarity: c.Rarity,
		Type:   c.Type,
		Image:  a.imageURL(catalogue.LargeImage(c.Card)),
		Small:  a.imageURL(catalogue.SmallImage(c.Card)),
		Mask:   a.masks.url(c.ID),
		IsNew:  c.IsNew,
		Coins:  c.Coins,
	}
}

func (a *api) imageURL(name string) string {
	file := a.images.Served(name)
	if file == "" {
		return ""
	}
	return imagesPath + file
}

func read(w http.ResponseWriter, r *http.Request, body any) error {
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBody)).Decode(body); err != nil {
		return oops.Wrapf(errors.Join(game.ErrInvalid, err), "read request")
	}
	return nil
}

func write(w http.ResponseWriter, r *http.Request, status int, body any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(body); err != nil {
		slog.WarnContext(r.Context(), "Write response", "path", r.URL.Path, "error", err)
	}
}

// refusals are the errors that a client is told the reason for. TestExamples has an example of each.
var refusals = []struct {
	err    error
	status int
	// code is left out if the error's own text says what is wrong with the request.
	code string
}{
	{game.ErrNotFound, http.StatusNotFound, "not_found"},
	{game.ErrInvalid, http.StatusBadRequest, ""},
	{notify.ErrInvalid, http.StatusBadRequest, ""},
	{notify.ErrInvalidAppDevice, http.StatusBadRequest, ""},
	{game.ErrTooFewCoins, http.StatusConflict, "too_few_coins"},
	{game.ErrNoTicket, http.StatusConflict, "no_ticket"},
	{game.ErrTaken, http.StatusConflict, "taken"},
	{notify.ErrNotSubscribed, http.StatusNotFound, "not_subscribed"},
	{notify.ErrTestUnderway, http.StatusConflict, "test_underway"},
	{notify.ErrNoAnswer, http.StatusBadGateway, "no_answer"},
	{notify.ErrStopped, http.StatusServiceUnavailable, "stopped"},
}

func fail(w http.ResponseWriter, r *http.Request, err error) {
	for _, refusal := range refusals {
		if errors.Is(err, refusal.err) {
			code := refusal.code
			if code == "" {
				code = err.Error()
			}
			write(w, r, refusal.status, errorResponse{code})
			return
		}
	}
	slog.ErrorContext(r.Context(), "Request failed", "path", r.URL.Path, "error", err)
	write(w, r, http.StatusInternalServerError, errorResponse{"internal"})
}
