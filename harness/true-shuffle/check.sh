#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/true-shuffle.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cc -std=c11 -Wall -Wextra -Werror "$HERE/check.c" -lm -o "$OUT/shuffle"
"$OUT/shuffle"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -Wall -Werror \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    "$HERE/bridge.m" "$SRC/Shared/TrueShuffle/TrueShuffle.m" \
    "$SRC/Shared/ListeningStats/SGPlayLog.m" "$SRC/Core/SGLocalize.m" \
    -framework UIKit -framework Foundation -o "$OUT/bridge"
"$OUT/bridge"
