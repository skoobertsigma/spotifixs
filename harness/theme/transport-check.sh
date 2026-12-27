#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/mode-transport.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun -sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -Wextra \
    -Wno-unused-parameter -I"$SRC" "$HERE/transport-check.m" "$SRC/Core/SGVisualMode.m" \
    "$SRC/Redesigned/Kit/SGRModeRail.m" "$SRC/Redesigned/Kit/SGRModeTransport.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -o "$OUT/mode-controls-check"
"$OUT/mode-controls-check"
