#!/bin/sh
set -eu
cd "$(dirname "$0")"
SRC=../../tweak/Sources
OUT=${BUILD_DIR:-build}
mkdir -p "$OUT"
if command -v cc >/dev/null 2>&1; then
    cc -std=c11 -Wall -Wextra -Werror -I"$SRC" check.c -lm -o "$OUT/check"
    "$OUT/check"
else
    python -m ziglang cc -std=c11 -Wall -Wextra -Werror -I"$SRC" check.c -o "$OUT/check.exe"
    "$OUT/check.exe"
fi
if [ "$(uname -s)" != Darwin ]; then
    echo 'SKIP Queue Presets Apple playback and storage tests (requires macOS)'
    exit 0
fi
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -Wall -Werror \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    playback.m "$SRC/Shared/QueuePresets/PresetStore.m" "$SRC/Shared/QueuePresets/PresetPlayback.m" \
    -framework UIKit -framework Foundation -o "$OUT/playback"
"$OUT/playback"
