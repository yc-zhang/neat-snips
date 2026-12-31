#!/bin/bash
# Build a universal Developer ID release. Only publish a verified, stapled disk image.
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(plutil -extract CFBundleShortVersionString raw resources/Info.plist)
team="${TEAM_ID:?Set TEAM_ID to the Apple Developer team ID}"
if [[ ! "$team" =~ ^[A-Z0-9]{10}$ ]]; then
    echo "Invalid TEAM_ID" >&2
    exit 1
fi
identity=$(security find-identity -v -p codesigning | awk -v team="$team" -v selected="${SIGN_IDENTITY:-}" '
    /"Developer ID Application: / && index($0, "(" team ")") && (!selected || selected == $2) { print $2 }')
if [[ ! "$identity" =~ ^[0-9A-Fa-f]{40}$ ]]; then
    echo "Expected one Developer ID Application identity for $team. Set SIGN_IDENTITY to its SHA-1 if needed." >&2
    exit 1
fi

mkdir -p target dist
work=$(mktemp -d "$PWD/target/distribute.XXXXXX")
echo "Build directory: $work"
DIST_DIR="$work" DISTRIBUTION_BUILD=1 SIGN_IDENTITY="$identity" ./scripts/package.sh --universal
dmg="$work/Neat-Snips-$version.dmg"
mv "$work/Neat Snips.dmg" "$dmg"
codesign --force --timestamp --sign "$identity" "$dmg"
TEAM_ID="$team" ./scripts/notarize.sh "$dmg"
