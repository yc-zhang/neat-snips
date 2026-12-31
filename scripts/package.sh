#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v cargo >/dev/null && [[ -f "$HOME/.cargo/env" ]]; then
    source "$HOME/.cargo/env"
fi
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_TARGET_DIR="$PWD/target"

mkdir -p dist target
work=$(mktemp -d "$PWD/target/package.XXXXXX")
trap 'rm -rf "$work"' EXIT
app="$work/stage/Neat Snips.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/AppIcon.iconset"
if [[ "${1:-}" == "--universal" ]]; then
    cargo build --locked --release --target aarch64-apple-darwin --target x86_64-apple-darwin
    xcrun lipo -create target/{aarch64,x86_64}-apple-darwin/release/neat-snips \
        -output "$app/Contents/MacOS/neat-snips"
else
    cargo build --locked --release
    cp target/release/neat-snips "$app/Contents/MacOS/"
fi
cp resources/Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
xcrun clang -fobjc-arc -framework AppKit scripts/icon.m -o "$work/icon"
"$work/icon" "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --options runtime --timestamp=none --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --all-architectures --verbose=2 "$app"
ln -s /Applications "$work/stage/Applications"
hdiutil create -quiet -volname "Neat Snips" -srcfolder "$work/stage" -format UDZO -fs HFS+ "$work/Neat Snips.dmg"
hdiutil verify -quiet "$work/Neat Snips.dmg"
rm -rf "dist/Neat Snips.app"
mv "$app" dist/
mv -f "$work/Neat Snips.dmg" dist/
file "dist/Neat Snips.app/Contents/MacOS/neat-snips"
shasum -a 256 "dist/Neat Snips.dmg"
