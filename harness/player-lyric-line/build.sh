#!/bin/sh
# Builds the line under the cover's fit and clock (PlayerLyricFit.m) for the Mac Catalyst and runs the checks.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=${OUT:-$HERE/build}
mkdir -p "$OUT"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun -sdk macosx clang -O2 -std=c11 -Wall -Wextra -Werror -I"$SRC" "$HERE/timeline.c" -o "$OUT/timeline"
"$OUT/timeline"
# Run the view's real one-shot timer and report callbacks without the player hierarchy.
sed -n -e '/^- (void)armTimerForBoundary:/,/^}/p' \
       -e '/^- (void)playerStateDidReport:/,/^}/p' \
       -e '/^- (void)rearmForState:/,/^}/p' \
       "$SRC/Redesigned/Player/PlayerLyricLineView.inc" > "$OUT/line-clock.inc"
xcrun -sdk macosx clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -O2 -g -Wall -Wextra \
    -Wno-unused-parameter -I"$SRC" -I"$HERE/.." -I"$OUT" \
    "$HERE/main.m" "$SRC/Redesigned/Player/PlayerLyricFit.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Shared/ShaderPort/SGPortTrace.m" "$SRC/Core/SGFileHash.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore \
    -o "$OUT/player-lyric-line"
"$OUT/player-lyric-line"
