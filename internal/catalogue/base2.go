package catalogue

import "embed"

//go:embed base2
var base2Files embed.FS

// Base2 is Jungle, of 1999.
func Base2() (*Set, error) {
	return design{
		id: "base2", name: "Jungle",
		layout: withoutEnergy,
		wrappers: []wrapperDesign{
			{id: "flareon", name: "Flareon", tint: "#5f9a2e", front: "jungle1"},
			{id: "wigglytuff", name: "Wigglytuff", tint: "#8a6fae", front: "jungle2"},
			{id: "scyther", name: "Scyther", tint: "#2f8a4c", front: "jungle3"},
		},
		back:   "jungleback",
		foil:   "starlight",
		colour: "#2a7040",
	}.build(base2Files)
}
