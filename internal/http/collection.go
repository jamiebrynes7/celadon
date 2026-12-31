package http

import (
	"net/http"
	"time"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/game"
)

// The types below are mirrored in web/src/api.ts and in Answers.swift of the
// iPhone app.

type collectionResponse struct {
	Sets []shelvedSetResponse `json:"sets"`
	// Symbols has the URLs of the sets' icons by the set's ID, also those of sets
	// that aren't in Sets.
	Symbols map[string]string `json:"symbols"`
}

type shelvedSetResponse struct {
	setResponse
	// Cards is how many the set has, and Owned how many of them the player has.
	Cards int `json:"cards"`
	Owned int `json:"owned"`
	// CanOpen says whether the player may look into the binder.
	CanOpen bool   `json:"canOpen"`
	Colour  string `json:"colour"`
	Logo    string `json:"logo,omitempty"`
}

type binderResponse struct {
	Set      setResponse `json:"set"`
	Foil     string      `json:"foil"`
	CardBack string      `json:"cardBack,omitempty"`
	// Pockets has one for each card of the set, in the order of their numbers.
	Pockets []pocketResponse `json:"pockets"`
}

type pocketResponse struct {
	Number string           `json:"number"`
	Name   string           `json:"name"`
	Rarity catalogue.Rarity `json:"rarity"`
	// Owned is left out if the player doesn't have the card. Its pictures are in
	// there, so that nothing leads to those of a card they haven't seen.
	Owned *ownedResponse `json:"owned,omitempty"`
}

type ownedResponse struct {
	ID    string `json:"id"`
	Type  string `json:"type"`
	Image string `json:"image,omitempty"`
	Small string `json:"small,omitempty"`
	// Mask is set for holos only.
	Mask string `json:"mask,omitempty"`
	// Count is how often the card was pulled.
	Count int `json:"count"`
	// FirstOn is the day on which the first pack with it was opened, as yyyy-mm-dd.
	FirstOn string `json:"firstOn"`
	// IsNew means that the first one was in the pack that was finished last.
	IsNew bool `json:"isNew"`
}

func (a *api) collection(w http.ResponseWriter, r *http.Request) {
	shelf, err := a.game.Collection(r.Context())
	if err != nil {
		fail(w, r, err)
		return
	}
	resp := collectionResponse{Sets: []shelvedSetResponse{}, Symbols: map[string]string{}}
	for _, s := range shelf {
		resp.Sets = append(resp.Sets, shelvedSetResponse{
			setResponse: newSetResponse(s.Set), Cards: len(s.Set.Cards), Owned: s.Owned, CanOpen: s.CanOpen, Colour: s.Set.Colour, Logo: a.imageURL(s.Set.Logo),
		})
	}
	for id, name := range catalogue.Symbols() {
		if url := a.imageURL(name); url != "" {
			resp.Symbols[id] = url
		}
	}
	write(w, r, http.StatusOK, resp)
}

func (a *api) binder(w http.ResponseWriter, r *http.Request) {
	set, pockets, err := a.game.Binder(r.Context(), r.PathValue("set"))
	if err != nil {
		fail(w, r, err)
		return
	}
	resp := binderResponse{Set: newSetResponse(set), Foil: set.Foil, CardBack: a.imageURL(set.CardBack)}
	for _, p := range pockets {
		resp.Pockets = append(resp.Pockets, a.pocket(p))
	}
	write(w, r, http.StatusOK, resp)
}

func (a *api) pocket(p game.Pocket) pocketResponse {
	resp := pocketResponse{Number: p.Number, Name: p.Name, Rarity: p.Rarity}
	if p.Pulls == nil {
		return resp
	}
	resp.Owned = &ownedResponse{
		ID:      p.ID,
		Type:    p.Type,
		Image:   a.imageURL(catalogue.LargeImage(p.Card)),
		Small:   a.imageURL(catalogue.SmallImage(p.Card)),
		Mask:    a.masks.url(p.ID),
		Count:   p.Pulls.Count,
		FirstOn: p.Pulls.FirstOpenedAt.Format(time.DateOnly),
		IsNew:   p.Pulls.IsNew,
	}
	return resp
}
