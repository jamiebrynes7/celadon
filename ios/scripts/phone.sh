#!/usr/bin/env bash
# Builds the signed release app, and installs and starts it on the iPhone that is connected. With --build-only it stops after
# building, and needs no phone.
set -euo pipefail
cd "$(dirname "$0")/.."
signing=~/.config/celadon/Signing.xcconfig
if [[ ! -f $signing ]]; then
    echo "error: nothing says who signs the app. Write $signing, as README.md says" >&2
    exit 1
fi
scripts/project.sh
if [[ ${1:-} == --build-only ]]; then
    to=(-destination generic/platform=iOS)
else
    xcrun devicectl list devices --json-output build/devices.json >/dev/null
    device=$(node -e '
      const { result } = JSON.parse(require("fs").readFileSync("build/devices.json", "utf8"));
      const phones = result.devices.filter((d) => d.hardwareProperties.deviceType === "iPhone" && d.hardwareProperties.reality !== "simulated" && d.connectionProperties.pairingState === "paired");
      const phone = phones.find((d) => d.connectionProperties.tunnelState === "connected") ?? phones[0];
      if (!phone) { console.error("error: no iPhone is paired with this Mac. Connect it and trust the Mac"); process.exit(1); }
      console.log(phone.hardwareProperties.udid);')
    to=(-destination "id=$device" -allowProvisioningDeviceRegistration)
fi
xcodebuild -project Celadon.xcodeproj -scheme Celadon -configuration Release "${to[@]}" -derivedDataPath build/phone -allowProvisioningUpdates build | xcbeautify --quiet
app=build/phone/Build/Products/Release-iphoneos/Celadon.app
codesign --verify --strict "$app"
if [[ ${1:-} == --build-only ]]; then
    echo "The signed app is ios/$app"
    exit
fi
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
xcrun devicectl device install app --device "$device" "$app" >/dev/null
xcrun devicectl device process launch --terminate-existing --device "$device" "$bundle" >/dev/null
echo "It is on the phone"
