package catalogue

import "embed"

//go:embed base1
var base1Files embed.FS

// Base1 is the Base Set of 1999.
func Base1() (*Set, error) {
	return design{
		id: "base1", name: "Base Set",
		layout: []Slot{
			{Count: 5, Pools: []Pool{{Common, 1}}},
			{Count: 2, Pools: []Pool{{BasicEnergy, 1}}},
			{Count: 3, Pools: []Pool{{Uncommon, 1}}},
			{Count: 1, Pools: []Pool{{RareHolo, 1}, {Rare, 2}}},
		},
		wrappers: []wrapperDesign{
			{id: "charizard", name: "Charizard", tint: "#4a4fb0", front: "1stcharizard", back: "basesetback1"},
			{id: "blastoise", name: "Blastoise", tint: "#2c6fae", front: "1stblastoise", back: "basesetback2"},
			{id: "venusaur", name: "Venusaur", tint: "#4d8a3a", front: "1stvenusaur", back: "basesetback3"},
		},
		foil:   "starlight",
		colour: "#2b4fa8", logoHeight: 512,
	}.build(base1Files)
}
