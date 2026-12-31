#!/bin/bash
# Fails unless the selected Xcode is the one in .xcode-version. It runs before every build, also those from Xcode itself.
want=$(tr -d '[:space:]' < "$(dirname "$0")/../../.xcode-version")
have=$(/usr/bin/xcodebuild -version 2>/dev/null | awk 'NR == 1 { print $2 }')
[[ $have == "$want" ]] && exit 0
echo "error: Celadon is built with Xcode $want, but ${have:+Xcode }${have:-no Xcode} is selected. Install it with \`xcodes install\` and select it with \`xcodes select $want\`." >&2
exit 1
