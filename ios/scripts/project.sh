#!/usr/bin/env bash
# Makes ios/Celadon.xcodeproj from ios/project.yml.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/check-xcode.sh
[[ -f Art/pack.json ]] || node scripts/art.ts
[[ -f Signing.xcconfig ]] || cp Signing.xcconfig.example Signing.xcconfig
mkdir -p build
xcodegen generate --quiet
