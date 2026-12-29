#!/bin/sh
set -eu
cd "$(dirname "$0")"
SRC=../../tweak/Sources
OUT=${BUILD_DIR:-build}
mkdir -p "$OUT"
if command -v cc >/dev/null 2>&1; then
    cc -std=c11 -Wall -Wextra -Werror -I"$SRC" check.c -o "$OUT/check"
    "$OUT/check"
else
    python -m ziglang cc -std=c11 -Wall -Wextra -Werror -I"$SRC" check.c -o "$OUT/check.exe"
    "$OUT/check.exe"
fi
if [ "$(uname -s)" != Darwin ]; then
    echo 'SKIP Duplicate Finder registry and deletion tests (requires macOS)'
    exit 0
fi
SDK=$(xcrun --sdk macosx --show-sdk-path)
LOCAL="$SRC/Shared/LocalFiles"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -Wall -Werror \
    -Wno-deprecated-declarations -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    check.m "$SRC/Shared/LocalDuplicates/DuplicateScan.m" "$LOCAL/LocalAudioImport.m" \
    "$LOCAL/LocalMusicCache.m" "$LOCAL/LocalMusicIndex.m" -framework UIKit -framework Foundation \
    -framework AVFoundation -framework ImageIO -framework CoreGraphics -framework CoreFoundation -o "$OUT/suite"
"$OUT/suite"
