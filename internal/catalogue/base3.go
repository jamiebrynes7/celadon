package catalogue

import "embed"

//go:embed base3
var base3Files embed.FS

// Base3 is Fossil, of 1999.
func Base3() (*Set, error) {
	return design{
		id: "base3", name: "Fossil",
		layout: withoutEnergy,
		wrappers: []wrapperDesign{
			{id: "lapras", name: "Lapras", tint: "#4d7fa6", front: "fossil1"},
			{id: "aerodactyl", name: "Aerodactyl", tint: "#7d7f9c", front: "fossil2"},
			{id: "zapdos", name: "Zapdos", tint: "#a8862e", front: "fossil3"},
		},
		back:   "fossilback",
		foil:   "starlight",
		colour: "#8c3527",
	}.build(base3Files)
}
