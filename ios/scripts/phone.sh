#!/usr/bin/env bash
# Builds the release app, and installs and starts it on the iPhone that is connected. Arguments go to the app:
#   ios/scripts/phone.sh              to play
#   ios/scripts/phone.sh measure      plays a whole opening by itself, and saves the frame rates in ios/build
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/project.sh
xcrun devicectl list devices --json-output build/devices.json >/dev/null
device=$(node -e '
  const { result } = JSON.parse(require("fs").readFileSync("build/devices.json", "utf8"));
  const phones = result.devices.filter((d) => d.hardwareProperties.deviceType === "iPhone" && d.hardwareProperties.reality !== "simulated" && d.connectionProperties.pairingState === "paired");
  const phone = phones.find((d) => d.connectionProperties.tunnelState === "connected") ?? phones[0];
  if (!phone) { console.error("error: no iPhone is paired with this Mac. Connect it and trust the Mac"); process.exit(1); }
  console.error(`${phone.hardwareProperties.marketingName} with iOS ${phone.deviceProperties.osVersionNumber}`);
  console.log(phone.hardwareProperties.udid);')
set -o pipefail
xcodebuild -project Celadon.xcodeproj -scheme Celadon -configuration Release -destination "id=$device" -derivedDataPath build/derived -allowProvisioningUpdates -allowProvisioningDeviceRegistration build | xcbeautify --quiet
app=build/derived/Build/Products/Release-iphoneos/Celadon.app
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
xcrun devicectl device install app --device "$device" "$app" >/dev/null
if [[ ${1:-} != measure ]]; then
    xcrun devicectl device process launch --terminate-existing --device "$device" "$bundle" >/dev/null
    echo "It is on the phone"
    exit
fi
shift
run=$(date +%s)
xcrun devicectl device process launch --terminate-existing --device "$device" "$bundle" -measure "$run" "$@" >/dev/null
echo "It plays for 45 seconds. Leave the phone unlocked, and don't touch it" >&2
sleep 40
for _ in {1..8}; do
    sleep 3
    rm -f build/measurements.json
    xcrun devicectl device copy from --device "$device" --domain-type appDataContainer --domain-identifier "$bundle" --source Documents/measurements.json --destination build/measurements.json >/dev/null 2>&1 || true
    if grep -qs "\"run\" : \"$run\"" build/measurements.json; then
        cat build/measurements.json
        exit
    fi
done
echo "error: the run didn't end. The phone may have been locked, or another app was in front" >&2
exit 1
