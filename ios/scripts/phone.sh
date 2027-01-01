#!/usr/bin/env bash
# Builds the signed release app, and installs and starts it on the iPhone that is connected. With --build-only it stops after
# building, and needs no phone. With --measure it builds another one, which plays scenes by itself, and has measure.ts record it.
set -euo pipefail
cd "$(dirname "$0")/.."
signing=~/.config/celadon/Signing.xcconfig
if [[ ! -f $signing ]]; then
    echo "error: nothing says who signs the app. Write $signing, as README.md says" >&2
    exit 1
fi
folder=build/phone directed=()
if [[ ${1:-} == --measure ]]; then
    shift
    # Only this build can be driven, and it has a folder of its own, so that the usual one never gets any of it.
    folder=build/measured directed=(SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) DIRECTED')
fi
# The words of Xcode and devicectl may have the IDs of the team, the app and the phones, and names. So they stay in these files.
fail() {
    echo "error: $1. ios/build/${2:-phone.log} says why. It may have IDs and names, so don't share it" >&2
    exit 1
}
# Takes what to say if it fails, and then devicectl's arguments.
control() {
    local problem=$1
    shift
    xcrun devicectl "$@" > build/devicectl.log 2>&1 || fail "$problem" devicectl.log
}
scripts/project.sh
if [[ ${1:-} == --build-only ]]; then
    to=(-destination generic/platform=iOS)
else
    control "can't look for the iPhone" list devices --json-output build/devices.json
    device=$(node -e '
      const { result } = JSON.parse(require("fs").readFileSync("build/devices.json", "utf8"));
      const phones = result.devices.filter((d) => d.hardwareProperties.deviceType === "iPhone" && d.hardwareProperties.reality !== "simulated" && d.connectionProperties.pairingState === "paired");
      const phone = phones.find((d) => d.connectionProperties.tunnelState === "connected") ?? phones[0];
      if (!phone) { console.error("error: no iPhone is paired with this Mac. Connect it and trust the Mac"); process.exit(1); }
      console.log(phone.hardwareProperties.udid);')
    to=(-destination "id=$device" -allowProvisioningDeviceRegistration)
fi
app=$folder/Build/Products/Release-iphoneos/Celadon.app
build() {
    # Xcode would put a fresh profile into an app that is there already without signing it again.
    rm -rf "$app"
    xcodebuild -project Celadon.xcodeproj -scheme Celadon -configuration Release "${to[@]}" -derivedDataPath "$folder" -allowProvisioningUpdates ${directed[@]+"${directed[@]}"} build > build/phone.log 2>&1
}

# The app stops opening once its profile or its certificate ends. Xcode puts the same profile into every build until it ends, but
# gets a fresh one, which lasts a year, if this Mac has none. Apple documents neither, so the date is looked at again afterwards.
# Only dates are printed, because a profile and a certificate have those IDs and names too.
soon=$((60 * 24 * 60 * 60))
profile_says() { security cms -D -i "$app/embedded.mobileprovision" 2>/dev/null | plutil -extract "$1" raw -o - -; }
# In seconds. Nix has another date, which doesn't know these options.
profile_end() { /bin/date -j -u -f %Y-%m-%dT%H:%M:%SZ "$(profile_says ExpirationDate)" +%s; }
certificate_end() {
    local end
    codesign -d --extract-certificates=build/signer "$app" 2>/dev/null &&
        end=$(/usr/bin/openssl x509 -inform DER -in build/signer0 -noout -enddate) &&
        /bin/date -j -u -f '%b %d %T %Y %Z' "${end#*=}" +%s
}
day() { /bin/date -j -r "$1" +%Y-%m-%d; }
is_soon() { (($1 - $(/bin/date +%s) < soon)); }

# The profile that is set aside, and where it belongs.
old=build/old.mobileprovision
kept=
put_back() { if [[ -n $kept && -f $old ]]; then mv "$old" "$kept"; fi; }
trap 'put_back; rm -f build/signer*' EXIT

build || fail 'the build failed'
end=$(profile_end)
if is_soon "$end"; then
    name=$(profile_says UUID).mobileprovision
    current="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/$name"
    if [[ -f $current ]]; then
        echo "The profile ends on $(day "$end"), so Xcode has to get a fresh one"
        # One that a run left behind isn't this one.
        rm -f "$old"
        kept=$current
        mv "$kept" "$old"
        if build; then rm "$old"; else
            cp build/phone.log build/renewal.log
            echo "warning: Xcode got no fresh profile, so the app gets the old one. ios/build/renewal.log says why" >&2
            put_back
            build || fail 'the build with the old profile failed too'
        fi
        end=$(profile_end)
    fi
    if is_soon "$end"; then echo "warning: the profile still ends on $(day "$end")" >&2; fi
fi
certificate=$(certificate_end) || {
    echo "error: can't read when the app's certificate ends, so nothing says how long the app opens" >&2
    exit 1
}
if is_soon "$certificate"; then
    echo "warning: your signing certificate ends on $(day "$certificate"). Make a new one in Xcode's settings, under Apple Accounts and Manage Certificates, and run this again" >&2
fi
echo "The app opens until $(day $((end < certificate ? end : certificate)))"
codesign --verify --strict "$app"
if [[ ${1:-} == --build-only ]]; then
    echo "The signed app is ios/$app"
    exit
fi
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
control "the app didn't get onto the phone. Check that it is connected and unlocked" device install app --device "$device" "$app"
if [[ $folder == build/measured ]]; then
    echo "The phone has the build for measuring now. \`just ios-phone\` puts the usual one back"
    node scripts/measure.ts "$device" "$bundle" "$@"
    exit
fi
control "the app is on the phone, but didn't start. Check that the phone is unlocked" device process launch --terminate-existing --device "$device" "$bundle"
echo "It is on the phone"
