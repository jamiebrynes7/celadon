#!/usr/bin/env bash
# Builds the app for the simulator, in ios/build/simulator, without signing it. So it always has the same ID, whoever builds it.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/project.sh
xcodebuild -project Celadon.xcodeproj -scheme Celadon -configuration Release -destination 'generic/platform=iOS Simulator' -derivedDataPath build/simulator \
    CODE_SIGNING_ALLOWED=NO BUNDLE_ID=com.example.celadon ARCHS=arm64 build | xcbeautify --quiet
