#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
cc -std=c11 -Wall -Wextra -Werror -I"$SRC" "$HERE/expiry.c" -lm -o "$OUT/expiry"
"$OUT/expiry"
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$SRC" "$HERE/store.m" \
    "$SRC/Shared/SongSnooze/SnoozeStore.m" -framework Foundation -o "$OUT/store"
"$OUT/store"
# Exercise the real observer up to the Logos hooks with a single fake player.
sed '/^static void onMain(/,$d' "$SRC/Shared/ArtistBlock/ArtistSkip.x" > "$OUT/ArtistSkip.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -Wall -Werror \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Shared/ArtistBlock" -I"$OUT" \
    "$HERE/skip.m" -framework UIKit -framework Foundation -framework CoreFoundation -o "$OUT/skip"
"$OUT/skip"
