#!/bin/sh
# Run the real mode picker in a Catalyst app so UIControl actions have a UIApplication.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/mode-preview.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/ModePreview.app"
export CFFIXED_USER_HOME="$OUT/home" TMPDIR="$OUT/tmp"
mkdir -p "$APP/Contents/MacOS" "$CFFIXED_USER_HOME/Library/Preferences" "$TMPDIR"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun -sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    -fobjc-arc -O1 -Wall -Wextra -Werror -Wno-unused-parameter -Wno-deprecated-declarations \
    "$HERE/../catalyst-start.c" "$HERE/mode-preview-check.m" "$SRC/App/ModePicker.m" \
    "$SRC/Core/SGVisualMode.m" "$SRC/Core/SGBrand.m" "$SRC/Core/SGUIMode.m" "$SRC/Core/SGPrefs.m" \
    "$SRC/Core/SGLocalize.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGFlagForce.m" \
    "$SRC/Redesigned/Kit/SGRModeCover.m" "$SRC/Redesigned/Kit/SGRModeThumb.m" \
    "$SRC/Redesigned/Kit/SGRModeTransport.m" "$SRC/Redesigned/Kit/SGRModeRail.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/ModePreview"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ModePreview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.mode-preview-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" ModePreviewScene
codesign -f -s - "$APP"
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS mode preview: [1-9][0-9]* modes, [1-9][0-9]* checks' --args -AppleLanguages '(en)'
