package http

import (
	"net/http"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/images"
)

// masks are the foil masks of every set's holos.
type masks struct {
	files map[string][]byte // by served file name
	names map[string]string // served file name by card ID
}

func newMasks(sets []*catalogue.Set) *masks {
	m := &masks{files: map[string][]byte{}, names: map[string]string{}}
	for _, set := range sets {
		for id, data := range set.Masks() {
			name := images.ContentName(id, data)
			m.files[name] = data
			m.names[id] = name
		}
	}
	return m
}

// url returns where a card's mask is served, or "" for a card that isn't a holo.
func (m *masks) url(cardID string) string {
	name, ok := m.names[cardID]
	if !ok {
		return ""
	}
	return masksPath + name
}

func (m *masks) serve(w http.ResponseWriter, r *http.Request) {
	data, ok := m.files[r.PathValue("file")]
	if !ok {
		http.NotFound(w, r)
		return
	}
	images.ServeWebP(w, data)
}
