package http

import (
	"bytes"
	"encoding/json"
	"image"
	"image/png"
	"net/http"
	"reflect"
	"strings"
	"testing"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
)

func getBinder(t *testing.T, h http.Handler) binderResponse {
	t.Helper()
	return call[binderResponse](t, h, http.MethodGet, "/api/collection/base1", "", http.StatusOK)
}

func getCollection(t *testing.T, h http.Handler) collectionResponse {
	t.Helper()
	return call[collectionResponse](t, h, http.MethodGet, "/api/collection", "", http.StatusOK)
}

func TestCollectionWithoutImages(t *testing.T) {
	h := handler(t)
	want := collectionResponse{
		Sets: []shelvedSetResponse{
			{setResponse: setResponse{"base1", "Base Set"}, Cards: 102, CanOpen: true, Colour: "#2b4fa8"},
			{setResponse: setResponse{"base2", "Jungle"}, Cards: 64, Colour: "#2a7040"},
			{setResponse: setResponse{"base3", "Fossil"}, Cards: 62, Colour: "#8c3527"},
		},
		Symbols: map[string]string{},
	}
	if got := getCollection(t, h); !reflect.DeepEqual(got, want) {
		t.Errorf("the collection is %+v, want %+v", got, want)
	}
	b := getBinder(t, h)
	if len(b.Pockets) != 102 || b.Pockets[3] != (pocketResponse{Number: "4", Name: "Charizard", Rarity: catalogue.RareHolo}) {
		t.Errorf("an empty binder is %+v", b)
	}
	for _, set := range []string{"base9", "base2"} {
		call[errorResponse](t, h, http.MethodGet, "/api/collection/"+set, "", http.StatusNotFound)
	}
}

func TestBinderShowsNoPictureOfAMissingCard(t *testing.T) {
	h := handler(t)
	var original bytes.Buffer
	if err := png.Encode(&original, image.NewGray(image.Rect(0, 0, 600, 825))); err != nil {
		t.Fatal(err)
	}
	fillImages(t, h.store, original.Bytes())

	opened := openNext(t, h)
	call[any](t, h, http.MethodPut, openingPath(opened.ID)+"/seen", `{"seen":4}`, http.StatusNoContent)
	want := map[string]cardResponse{}
	for _, c := range opened.Cards[:4] {
		want[c.Number] = c
	}
	check := func(isNew bool) {
		t.Helper()
		for _, p := range getBinder(t, h).Pockets {
			raw, err := json.Marshal(p)
			if err != nil {
				t.Fatal(err)
			}
			c, isOwned := want[p.Number]
			if !isOwned {
				if text := string(raw); strings.Contains(text, "images/") || strings.Contains(text, "masks/") || strings.Contains(text, "base1") {
					t.Errorf("a missing card gives itself away: %s", text)
				}
				continue
			}
			if p.Owned == nil || p.Name != c.Name || *p.Owned != (ownedResponse{ID: c.ID, Type: c.Type, Image: c.Image, Small: c.Small, Mask: c.Mask, Count: 1, FirstOn: "2026-12-29", IsNew: isNew}) {
				t.Errorf("the pocket of %+v is %s", c, raw)
			}
		}
		if s := getCollection(t, h).Sets[0]; s.Owned != len(want) {
			t.Errorf("%d cards are counted, want %d", s.Owned, len(want))
		}
	}
	check(false)
	call[any](t, h, http.MethodPut, openingPath(opened.ID)+"/finished", "", http.StatusNoContent)
	for _, c := range opened.Cards {
		want[c.Number] = c
	}
	check(true)

	collection := getCollection(t, h)
	links := map[string]string{collection.Sets[0].Logo: "base1-logo"}
	for id, link := range collection.Symbols {
		links[link] = id + "-symbol"
	}
	if len(links) != 11 {
		t.Errorf("the logo and icons are %v", links)
	}
	for link, name := range links {
		if rec := do(h, http.MethodGet, link, nil); rec.Code != http.StatusOK || string(rec.Body.Bytes()[12:]) != name {
			t.Errorf("%q: status %d, body %q, want the image %s", link, rec.Code, rec.Body, name)
		}
	}
}
