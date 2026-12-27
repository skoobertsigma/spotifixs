#!/bin/sh
# Compile the real visualiser and lyric stages with the shader ownership interface enabled.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-visualiser-coverage.XXXXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun -sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -Wextra \
    -Wno-unused-parameter -DSG_CLOVER=1 -I"$SRC" -I"$SRC/Redesigned/Player" -I"$HERE/.." \
    "$HERE/visualiser-coverage-check.m" "$SRC/Redesigned/Player/PlayerVisualiser.m" \
    "$SRC/Redesigned/Player/PlayerLyricStages.m" "$SRC/Redesigned/Player/SGRSpectrum.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -framework Accelerate \
    -o "$OUT/visualiser-coverage"
"$OUT/visualiser-coverage"
