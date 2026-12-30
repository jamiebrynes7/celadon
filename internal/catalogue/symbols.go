package catalogue

import (
	"fmt"

	"github.com/jamiebrynes7/celadon/internal/images"
)

// withSymbol are the IDs of the sets whose cards carry an icon, also of those
// there are no packs of yet. Base Set never had one.
var withSymbol = []string{"base2", "base3", "base4", "base5", "gym1", "gym2", "neo1", "neo2", "neo3", "neo4"}

// Symbols names the image of each set's icon, by the ID of the set.
func Symbols() map[string]string {
	symbols := make(map[string]string, len(withSymbol))
	for _, id := range withSymbol {
		symbols[id] = id + "-symbol"
	}
	return symbols
}

func symbolOriginals() []images.Original {
	var originals []images.Original
	for _, id := range withSymbol {
		originals = append(originals, images.Original{
			URL:      fmt.Sprintf("https://images.pokemontcg.io/%s/symbol.png", id),
			MinSide:  40,
			Versions: []images.Version{{Name: Symbols()[id], Quality: 90}},
		})
	}
	return originals
}
