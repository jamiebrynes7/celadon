#!/usr/bin/env bash
# Builds the Mac's picture tool with whatever Swift is selected, the Command Line Tools' included, and runs it.
set -euo pipefail
cd "$(dirname "$0")/../.."
# Nix's SDK hides the real one.
unset SDKROOT DEVELOPER_DIR
mkdir -p ios/build
sources=(ios/Game/*.swift ios/Tools/main.swift)
tool=ios/build/pictures
for s in "${sources[@]}"; do
    if [[ ! $tool -nt $s ]]; then
        /usr/bin/xcrun --sdk macosx swiftc -O -swift-version 5 -o "$tool" "${sources[@]}"
        break
    fi
done
exec "$tool" "$@"
