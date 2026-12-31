#!/usr/bin/env bash
# What CI checks: the tests of the package, and that the app builds. Both run at once.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/check-xcode.sh
mkdir -p build
scripts/simulator-build.sh > build/check.log 2>&1 &
app=$!
failed=0
swift test --package-path Kit || failed=1
wait "$app" || failed=1
cat build/check.log
exit "$failed"
