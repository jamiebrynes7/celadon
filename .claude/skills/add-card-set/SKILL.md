---
name: add-card-set
description: Use when adding a Pokémon TCG set to Celadon, such as Team Rocket, Gym Heroes or Neo Genesis, or when a set has to move from "Coming soon" to being sold. Lists every place that needs the set - card data, wrappers, foil masks, the lists of coming sets, tests - and what to look at afterwards.
---

# Adding a set

Its ID is the one in [pokemon-tcg-data](https://github.com/PokemonTCG/pokemon-tcg-data), such as `base5`. IDs are stored in the database, so they are final once released.

1. Add the ID to the list in `cmd/catalogue/main.go` and run `go run ./cmd/catalogue`, which writes `cards.json`. Never edit that by hand. Check the numbers per rarity against a card list. A rarity that is new needs a constant in `catalogue.go`, a duplicate's value in `duplicates.go`, its place in `api.ts`, and its sign in the app's `Pulls.swift`, which silently shows none for a rarity that it doesn't know. If its cards are holos, such as Team Rocket's secret Dark Raichu, they need foil as well: only `Rare Holo` has it now, in `Rarity.IsHolo`, `sets_test.go`, `internal/http/server_test.go` and `tools/masks.py`.
2. Find out what a pack held and how often its rare was a holo. `withoutEnergy` in `design.go` is the layout of Jungle and Fossil.
3. Find the wrappers in the folder of `wrapperURL` in `design.go`. Compare them by eye: the crimps should take up about 5% at the top and bottom, as the pack draws its own there.
4. Make the masks with the `make-foil-masks` skill.
5. Copy `base3.go`, fill it in, and add the set to the end of `Sets()`. Only a set that comes after every released one may be added, or a set that the player has would lock again.
   - `colour` is that of its binder: dark enough for gold letters, and unlike its neighbours and the wood.
   - Its icon needs its ID in `symbols.go`.
   - The cover has the icon and the name in gold, unless the set's logo (`logoURL`) is large enough for `logoHeight`. Those of Jungle and Fossil, 160 and 200 pixels wide, aren't.
6. If its foil isn't `starlight`, add the pattern to `web/src/gl/foils.ts`, and show it to the user. The iPhone app draws `starlight` for a pattern it doesn't know, so port it to `Foil.Pattern` and `Shaders.metal` too.
7. Remove it from `web/src/store/coming.ts`, which lists the sets that the server doesn't have. A different ID there would be the same set twice. `web/src/store/coming.test.ts` names the first one of that list. Do the same in the app's `Coming.swift`, add the set to `own` in `ios/scripts/web-numbers.ts`, and run `node ios/scripts/web-numbers.ts`. `just ios-check` finds the Swift tests that name the first one.
8. Add it to the tables in `internal/catalogue/sets_test.go` and `internal/pack/pack_test.go`, and update the number of missing images in `internal/http/server_test.go` and the sets in `TestHome`. Run the tests.
   Compare the rules in `docs/behaviour` too: what a pack holds (`openings.contents`), how often it has a holo (`openings.holo.chance`) and what duplicates earn (`coins.duplicate.value`). `README.md` names the sets as well.
9. Look at every wrapper on the 3D pack, front and back, at every holo, and at the binder: its spine, cover, first page and last page. The cards must be in number order, as the pockets are. To have them all, add a situation to the demo: `open` with 0 cards seen makes half-open packs of whichever cards you like. If the set before is complete in it, its first pack comes at the start.

An update downloads the new images, which takes a few minutes. If the user has completed the set before by then, the new one arrives when they next open the game.

Once the player has a pack of the new set, don't go back to a version without it: the server can't read that pack, so home fails.
