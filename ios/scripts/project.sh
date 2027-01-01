#!/usr/bin/env bash
# Makes ios/Celadon.xcodeproj from ios/project.yml. Who signs the app comes from ~/.config/celadon/Signing.xcconfig, if that is there.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/check-xcode.sh
mkdir -p build
# The release that it follows. A copy of the source without git, or without its tags, has none.
release=$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || echo v0.0.0)
commit=$(git rev-parse --short HEAD 2>/dev/null || true)
cat > build/Signing.xcconfig <<XCCONFIG
BUNDLE_ID = com.example.celadon
RELEASE = ${release#v}
COMMIT = $commit
#include? "$HOME/.config/celadon/Signing.xcconfig"
XCCONFIG
xcodegen generate --quiet
