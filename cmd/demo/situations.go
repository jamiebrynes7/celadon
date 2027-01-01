package main

import "github.com/jamiebrynes7/celadon/internal/catalogue"

// situation is a state of the game that is worth looking at.
type situation struct {
	// name is in its link, and in the scenes of web/shots.
	name string
	// about is what the page with the situations says of it.
	about string
	// prepare gives a new player what they have. The game then starts as it always
	// does: it grants today's ticket, unlocks sets and pays for duplicates.
	prepare func(p *player)
}

// situations are listed in this order. The demo starts with the first.
var situations = []situation{
	{"packs", "Three packs wait. The next one to open has a new holo, duplicates and new cards", func(p *player) {
		for range 4 {
			p.opened("base1", perPack, anything)
		}
		p.waiting("base1", anything)
		p.waiting("base1", anything)
		p.waiting("base1", surprises)
		p.tickets(2)
		p.coins(30)
	}},
	{"without-todoist", "A server that doesn’t read Todoist, with one pack that waits", func(p *player) {
		p.withoutTodoist()
		p.waiting("base1", anything)
	}},
	{"new-player", "The very first visit, with one ticket", func(*player) {}},
	{"half-open", "A pack with 4 of its 11 cards turned over, and another that waits", func(p *player) {
		for range 3 {
			p.opened("base1", perPack, anything)
		}
		p.opened("base1", 4, surprises)
		p.waiting("base1", anything)
	}},
	{"piles", "Packs of all three sets wait, and two are half open", func(p *player) {
		p.collected("base1", p.set("base1").Needed())
		p.collected("base2", p.set("base2").Needed())
		p.opened("base3", perPack, anything)
		p.opened("base1", 4, anything)
		p.opened("base2", 9, anything)
		p.waiting("base1", anything)
		p.waiting("base1", anything)
		p.waiting("base2", anything)
		for range 4 {
			p.waiting("base3", anything)
		}
		p.tickets(2)
		p.coins(30)
	}},
	{"store", "Coins and tickets for a few packs, and none that waits", func(p *player) {
		for range 3 {
			p.opened("base1", perPack, anything)
		}
		p.tickets(5)
		p.coins(300)
	}},
	{"three-sets", "Coins and tickets to spend on packs of all three sets, and none that waits", func(p *player) {
		p.collected("base1", p.set("base1").Needed())
		p.collected("base2", p.set("base2").Needed())
		p.opened("base3", perPack, anything)
		p.tickets(5)
		p.coins(300)
	}},
	{"before-jungle", "The pack that waits has the last card that it takes to unlock Jungle", func(p *player) {
		const pikachu = "base1-58"
		var others []catalogue.Card
		for _, c := range p.set("base1").Needed() {
			if c.ID != pikachu {
				others = append(others, c)
			}
		}
		p.collected("base1", others)
		p.waiting("base1", has(pikachu))
		p.coins(30)
	}},
	{"binders", "All three sets: Base Set is complete, Jungle nearly, and Fossil has begun", func(p *player) {
		p.collected("base1", p.set("base1").Cards)
		p.opened("base1", perPack, anything)
		var jungle []catalogue.Card
		for i, c := range p.set("base2").Cards {
			// Without some of the holos and rares, which open no set.
			if isRare := c.Rarity.IsHolo() || c.Rarity == catalogue.Rare; !isRare || i%5 != 4 {
				jungle = append(jungle, c)
			}
		}
		p.collected("base2", jungle)
		for range 4 {
			p.opened("base3", perPack, anything)
		}
		p.coins(100)
	}},
}

func findSituation(name string) (situation, bool) {
	for _, s := range situations {
		if s.name == name {
			return s, true
		}
	}
	return situation{}, false
}

func situationNames() []string {
	var names []string
	for _, s := range situations {
		names = append(names, s.name)
	}
	return names
}
