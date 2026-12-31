package catalogue

import (
	"embed"
	"encoding/json"
	"fmt"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/images"
)

const (
	cardURL    = "https://images.pokemontcg.io/%s/%s_hires.png"
	logoURL    = "https://images.pokemontcg.io/%s/logo.png"
	wrapperURL = "https://raw.githubusercontent.com/binxy111/pokemon-booster-pack-simulator/999d6db0b7087350fe6f6e292ad5e547deaa7184/images/packart/%s.jpg"
)

// cardBack is the back of every English card.
var cardBack = images.Original{
	URL: "https://tcg.pokemon.com/assets/img/global/tcg-card-back-2x.jpg",
	Versions: []images.Version{{
		Name: "card-back",
		// The image has a thin margin around the card.
		Crop:  &images.Crop{X: 4, Y: 4, Width: 652, Height: 913},
		Width: 600, Height: 825, Quality: 82,
	}},
}

// withoutEnergy is what a pack holds in the sets that have no basic Energy.
var withoutEnergy = []Slot{
	{Count: 7, Pools: []Pool{{Common, 1}}},
	{Count: 3, Pools: []Pool{{Uncommon, 1}}},
	{Count: 1, Pools: []Pool{{RareHolo, 1}, {Rare, 2}}},
}

// design is what tells one set from another. The rest follows from its folder,
// which has cards.json and a mask per holo.
type design struct {
	id, name string
	layout   []Slot
	wrappers []wrapperDesign
	// back is the picture of the back that the wrappers share, unless they have their own.
	back string
	foil string
	// colour is that of the binder, as #rrggbb. The gold on it has to stand out.
	colour string
	// logoHeight is that of the set's logo when it is 1000 wide. Without one, the
	// cover has the icon and the name. Many logos are far too small for a cover.
	logoHeight int
}

type wrapperDesign struct {
	id, name string
	// tint is the light around the pack, as #rrggbb.
	tint string
	// front and back are the names of its pictures at wrapperURL.
	front, back string
}

func (d design) build(files embed.FS) (*Set, error) {
	cards, err := loadCards(files, d.id+"/cards.json")
	if err != nil {
		return nil, err
	}
	set := &Set{ID: d.id, Name: d.name, Cards: cards, Layout: d.layout, Foil: d.foil, Colour: d.colour, CardBack: cardBack.Versions[0].Name, masks: map[string][]byte{}}

	for _, c := range cards {
		if !c.Rarity.IsHolo() {
			continue
		}
		mask, err := files.ReadFile(d.id + "/masks/" + c.Number + ".webp")
		if err != nil {
			return nil, oops.Wrapf(err, "read foil mask of %s", c.ID)
		}
		set.masks[c.ID] = mask
	}

	set.originals = append(set.originals, cardBack)
	for _, w := range d.wrappers {
		if w.front == "" || w.back == "" && d.back == "" {
			return nil, oops.Errorf("wrapper %s of %s has no picture of its front or back", w.id, d.id)
		}
		wrapper := d.wrapper(w)
		set.Wrappers = append(set.Wrappers, wrapper)
		set.originals = append(set.originals, wrapper.front, wrapper.back)
	}
	if d.logoHeight > 0 {
		set.Logo = d.id + "-logo"
		set.originals = append(set.originals, images.Original{
			URL:      fmt.Sprintf(logoURL, d.id),
			Versions: []images.Version{{Name: set.Logo, Width: 1000, Height: d.logoHeight, Quality: 88}},
		})
	}
	for _, c := range cards {
		set.originals = append(set.originals, images.Original{
			URL: fmt.Sprintf(cardURL, d.id, c.Number),
			Versions: []images.Version{
				{Name: LargeImage(c), Width: 600, Height: 825, Quality: 82},
				{Name: SmallImage(c), Width: 300, Height: 413, Quality: 80},
			},
		})
	}
	return set, nil
}

func (d design) wrapper(w wrapperDesign) Wrapper {
	back, backName := w.back, d.id+"-"+w.id+"-back"
	if back == "" {
		back, backName = d.back, d.id+"-back"
	}
	return Wrapper{
		ID: w.id, Name: w.name, Tint: w.tint,
		front: images.Original{
			URL:      fmt.Sprintf(wrapperURL, w.front),
			Versions: []images.Version{{Name: d.id + "-" + w.id + "-front", Width: 640, Height: 1060, Quality: 84}},
		},
		back: images.Original{
			URL:      fmt.Sprintf(wrapperURL, back),
			Versions: []images.Version{{Name: backName, Width: 512, Height: 848, Quality: 80}},
		},
	}
}

func loadCards(files embed.FS, path string) ([]Card, error) {
	data, err := files.ReadFile(path)
	if err != nil {
		return nil, oops.Wrapf(err, "read cards")
	}
	var cards []Card
	if err := json.Unmarshal(data, &cards); err != nil {
		return nil, oops.Wrapf(err, "parse %s", path)
	}
	return cards, nil
}
