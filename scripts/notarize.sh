#!/bin/bash
# Notarize an already signed DMG without rebuilding or replacing any installed app.
set -euo pipefail
dmg=${1:?Pass a signed Neat Snips DMG}
dmg=$(cd "$(dirname "$dmg")" && pwd)/$(basename "$dmg")
cd "$(dirname "$0")/.."
team="${TEAM_ID:?Set TEAM_ID to the Apple Developer team ID}"
version=$(plutil -extract CFBundleShortVersionString raw resources/Info.plist)
if [[ ! "$team" =~ ^[A-Z0-9]{10}$ || "$(basename "$dmg")" != "Neat-Snips-$version.dmg" ]]; then
    echo "Check TEAM_ID and ensure the filename matches the version in Info.plist." >&2
    exit 1
fi
mkdir -p target dist
work=$(mktemp -d "$PWD/target/notary.XXXXXX")
echo "Notarization records: $work"
cp "$dmg" "$work/"
dmg="$work/$(basename "$dmg")"
check_signature() {
    local details
    codesign --verify --strict --all-architectures --verbose=2 "$1"
    details=$(codesign --display --verbose=4 "$1" 2>&1)
    grep -q '^Authority=Developer ID Application:' <<<"$details"
    grep -qx "TeamIdentifier=$team" <<<"$details"
    grep -q '^Timestamp=' <<<"$details"
}

check_image() {
    local mountpoint="$work/mounted" installed="$work/mounted/Neat Snips.app"
    check_signature "$dmg"
    hdiutil verify -quiet "$dmg"
    mkdir -p "$mountpoint"
    hdiutil attach -readonly -nobrowse -mountpoint "$mountpoint" "$dmg"
    trap 'hdiutil detach -quiet "$work/mounted"' EXIT
    check_signature "$installed"
    local plist="$installed/Contents/Info.plist"
    [[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == com.yczhang.neat-snips ]]
    [[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$version" ]]
    local arches
    arches=$(xcrun lipo -archs "$installed/Contents/MacOS/neat-snips")
    [[ " $arches " == *" arm64 "* && " $arches " == *" x86_64 "* ]]
    if [[ "$1" == accepted ]]; then
        spctl --assess --type execute --verbose=2 "$installed"
    fi
    hdiutil detach -quiet "$mountpoint"
    trap - EXIT
}
check_image signed
profile="${NOTARY_PROFILE:-Neat Snips}"
auth=(--keychain-profile "$profile")
# Check credentials before uploading. Never print credentials or previous submission names.
xcrun notarytool history "${auth[@]}" --output-format json >/dev/null

# Retain Apple's submission ID even if the wait is interrupted.
xcrun notarytool submit "$dmg" "${auth[@]}" --output-format json | tee "$work/submission.json"
id=$(plutil -extract id raw "$work/submission.json")
xcrun notarytool wait "$id" "${auth[@]}" --output-format json | tee "$work/result.json" || {
    echo "Could not confirm acceptance. Check notarytool info for $id." >&2
    exit 1
}
if [[ "$(plutil -extract status raw "$work/result.json")" != Accepted ]]; then
    xcrun notarytool log "$id" "${auth[@]}" "$work/notarization-log.json"
    echo "Apple did not accept this disk image. See $work/notarization-log.json." >&2
    exit 1
fi
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
check_image accepted
dest="dist/$(basename "$dmg")"
cp "$dmg" "$dest"
shasum -a 256 "$dest"
