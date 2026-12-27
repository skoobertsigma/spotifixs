#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/mode-transport.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
sed -n '/^void SGRPlayerPlaceGlyph(/,/^}/p' "$SRC/Redesigned/Player/PlayerControls.x" > "$OUT/glyph.inc"
xcrun -sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -Wextra \
    -Wno-unused-parameter -I"$SRC" -I"$OUT" "$HERE/transport-check.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -o "$OUT/mode-controls-check"
"$OUT/mode-controls-check"
