#!/bin/sh
set -eu
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
if [ "${1:-}" = catalyst ]; then
    OUT=$(mktemp -d)
    trap 'rm -rf "$OUT"' EXIT
    APP="$OUT/PageZoomHarness.app"
    DIR="$APP/Contents"
    BIN="$DIR/MacOS"
    SDK=$(xcrun --sdk macosx --show-sdk-path)
    set -- -target "$(uname -m)-apple-ios26.0-macabi" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" "$(dirname "$0")/../catalyst-start.c"
else
    OUT=$HARNESS_BUILD_DIR
    DIR="$OUT/PageZoomHarness.app"
    BIN="$DIR"
    SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
    set -- -target "$(uname -m)-apple-ios26.0-simulator"
fi
mkdir -p "$BIN"
perl "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Navigation/PageZoom.x" > "$OUT/PageZoom.x.m"
xcrun clang "$@" -fobjc-arc -isysroot "$SDK" \
    -I"$SRC" -I"$SRC/Redesigned/Navigation" \
    "$(dirname "$0")/main.m" "$(dirname "$0")/../scene.m" \
    "$SRC/Redesigned/Navigation/PageZoom.m" "$OUT/PageZoom.x.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -o "$BIN/PageZoomHarness"
cat > "$DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.retrine.pagezoomharness</string>
<key>CFBundleExecutable</key><string>PageZoomHarness</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleName</key><string>PageZoomHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array>
</dict></dict>
</dict></plist>
PLIST
if [ "$BIN" != "$DIR" ]; then
    codesign -f -s - "$APP" >/dev/null 2>&1
    RUN="$(dirname "$0")/../launch-catalyst.sh"
    sh "$RUN" "$APP" 'PASS page zoom on: .*' --args -harness.playlist YES
    sh "$RUN" "$APP" 'PASS page zoom on: .*' --args -spotifyglass.redesign.pageZoom YES
    sh "$RUN" "$APP" 'PASS page zoom off: .*' --args -spotifyglass.redesign.pageZoom NO
fi
