#!/bin/sh
# The actual What's New sheet and this build's notes in a standalone Catalyst app.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
SRC=${SRC:-"$ROOT/tweak/Sources"}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/whatsnew-layout.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/WhatsNewLayout.app"
export CFFIXED_USER_HOME="$OUT/home" TMPDIR="$OUT/tmp"
mkdir -p "$APP/Contents/MacOS" "$CFFIXED_USER_HOME/Library/Preferences" "$TMPDIR"
VERSION=$(tr -d '\r\n' < "$ROOT/spotifix-version.txt")
sh "$ROOT/scripts/whats-new.sh" "$VERSION" "$ROOT/spotifix-changelog.md" > "$OUT/SGWhatsNewNotes.h"
cp "$SRC/App/Onboarding/WhatsNew.m" "$OUT/WhatsNew.m"
# Use the real Done button without linking the Home layout picker and its previews.
sed -n '/^UIButton \*SGOnboardingButton(/,/^}/p' "$SRC/App/Onboarding/LayoutChoice.m" > "$OUT/onboarding-button.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun -sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/App/Onboarding" -I"$OUT" \
    -DSG_VERSION="\"$VERSION\"" -fobjc-arc -O1 -Wall -Wextra -Werror -Wno-unused-parameter -Wno-deprecated-declarations \
    "$HERE/../catalyst-start.c" "$HERE/whatsnew-layout-check.m" "$OUT/WhatsNew.m" \
    "$SRC/App/About/Update.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBrand.m" "$SRC/Core/SGViewTree.m" \
    "$SRC/Core/SGUIMode.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGFlagForce.m" \
    "$SRC/Core/SGGlass.m" "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/WhatsNewLayout"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>WhatsNewLayout</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.whatsnew-layout-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" WhatsNewLayoutScene
codesign -f -s - "$APP"
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS release notes layout' --args -AppleLanguages '(en)'
