# What the licence doesn't cover

The MIT licence in [LICENSE](LICENSE) covers Celadon's own code and drawings. It does **not** cover these files, which derive from others' work:

- **The card data**, `internal/catalogue/*/cards.json`. It is extracted from [pokemon-tcg-data](https://github.com/PokemonTCG/pokemon-tcg-data) and describes cards of the Pokémon Trading Card Game.
- **The foil masks**, `internal/catalogue/*/masks/*.webp`, and the outlines in `internal/catalogue/*/masks.json`. They are traced from the artwork of those cards.

The rights to them belong to their owners, and nobody here can license them to you. The same files are part of the published container image.

The pictures of cards, card backs, wrappers, set icons and logos aren't in this repository or in the image. A running copy downloads them from other sites. They belong to their owners too.

Pokémon and the names of its characters are trademarks of Nintendo, Creatures and GAME FREAK. The licence gives no right to use them, or the designs that Celadon's drawings allude to.

The image also contains others' software under its own licences. Those of Go, the Go modules, Three.js and libwebp are in the image, and `docker cp celadon:/share/doc/celadon .` copies them out of a container. Everything else in it comes from [Nixpkgs](https://github.com/NixOS/nixpkgs), which names each package's licence, at the version in `flake.lock`.
