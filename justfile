default:
    just --list

# Build the frontend and start the game from source on http://localhost:8080. It keeps its data here, in celadon.db and images/.
run:
    cd web && npm ci && npm run build
    CELADON_ADDR="${CELADON_ADDR:-localhost:8080}" CELADON_WEB_DIR=web/dist go run ./cmd/server

# Make the foil masks of a set's holos, or only those with these numbers. See CLAUDE.md.
masks set *numbers:
    #!/usr/bin/env bash
    set -euo pipefail
    python=$(nix build --no-link --print-out-paths --impure --expr '
        with (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
        python3.withPackages (p: [ p.numpy p.onnxruntime p.opencv4 p.pillow ])')
    "$python/bin/python3" tools/masks.py {{set}} {{numbers}}
