#!/usr/bin/env bash
# Makes ios/Celadon.xcodeproj from ios/project.yml. Who signs the app comes from ~/.config/celadon/Signing.xcconfig, if that is there.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/check-xcode.sh
mkdir -p build
cat > build/Signing.xcconfig <<XCCONFIG
BUNDLE_ID = com.example.celadon
#include? "$HOME/.config/celadon/Signing.xcconfig"
XCCONFIG
xcodegen generate --quiet
