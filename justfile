default:
    just --list

# Build the frontend and start the game from source on http://localhost:8080. It keeps its data here, in celadon.db and images/.
run:
    cd web && npm ci && npm run build
    CELADON_ADDR="${CELADON_ADDR:-localhost:8080}" CELADON_WEB_DIR=web/dist go run ./cmd/server

# Build the frontend and start the game at localhost in a prepared situation, away from any real data. `just demo -h` lists the situations.
[positional-arguments]
demo *args: web-deps
    #!/usr/bin/env bash
    set -euo pipefail
    (cd web && npm run build -- --logLevel warn)
    go build -o .demo ./cmd/demo
    # Not with `go run`, which leaves the demo behind when it is stopped by a signal.
    exec ./.demo "$@"

# Play scenes in headless Chrome and save their pictures, as in `just shots packs store --out .shots/before`. Without a scene, it lists them.
[positional-arguments]
shots *args:
    @node web/shots/main.ts "$@"

# Install the frontend's dependencies, unless they are there.
[private]
web-deps:
    #!/usr/bin/env bash
    set -euo pipefail
    cd web
    if [[ ! node_modules/.package-lock.json -nt package-lock.json ]]; then npm ci; fi

# Make the foil masks of a set's holos, or only those with these numbers. See CLAUDE.md.
masks set *numbers:
    #!/usr/bin/env bash
    set -euo pipefail
    python=$(nix build --no-link --print-out-paths --impure --expr '
        with (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
        python3.withPackages (p: [ p.numpy p.onnxruntime p.opencv4 p.pillow ])')
    "$python/bin/python3" tools/masks.py {{set}} {{numbers}}
