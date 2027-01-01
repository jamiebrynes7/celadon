# What the licence doesn't cover

The MIT licence in [LICENSE](LICENSE) covers Celadon's own code and drawings. It does **not** cover these files, which derive from others' work:

- **The card data**, `internal/catalogue/*/cards.json`. It is extracted from [pokemon-tcg-data](https://github.com/PokemonTCG/pokemon-tcg-data) and describes cards of the Pokémon Trading Card Game.
- **The foil masks**, `internal/catalogue/*/masks/*.webp`, and the outlines in `internal/catalogue/*/masks.json`. They are traced from the artwork of those cards.

The rights to them belong to their owners, and nobody here can license them to you. The same files are part of the published container image.

The pictures of cards, card backs, wrappers, set icons and logos aren't in this repository or in the image. A running copy downloads them from other sites. They belong to their owners too.

Pokémon and the names of its characters are trademarks of Nintendo, Creatures and GAME FREAK. The licence gives no right to use them, or the designs that Celadon's drawings allude to.

The image also contains others' software under its own licences. Those of Go, the Go modules, Three.js and libwebp are in the image, and `docker cp celadon:/share/doc/celadon .` copies them out of a container. Everything else in it comes from [Nixpkgs](https://github.com/NixOS/nixpkgs), which names each package's licence, at the version in `flake.lock`.

## Three.js

The iPhone app draws a pack's wrapper and the Poké Ball with a port of parts of [Three.js](https://github.com/mrdoob/three.js), in `ios/Kit/Sources/Rendering` (`Shaders.metal` and `Studio.swift`). Those parts are under this licence, which the app shows in its settings:

> The MIT License
>
> Copyright © 2010-2026 three.js authors
>
> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the "Software"), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in
> all copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
> THE SOFTWARE.
