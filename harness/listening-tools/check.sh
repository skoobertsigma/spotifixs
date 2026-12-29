#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
SRC=tweak/Sources
for test in linked-songs/check mix-order/main album-mode/main album-transitions/check \
            echo-journey/main mix-dj/cooldown mix-dj/discovery mix-compatibility/main \
            transition-templates/main local-artists/check album-themes/check mode-schedule/main \
            lyrics-search/check player-layout/main echo-tools/check history-extras/check \
            library-extras/collections library-extras/credits library-extras/playlist library-extras/versions; do
    cc -std=c11 -I"$SRC" -Wall -Werror "harness/$test.c" -lm -o "$OUT/run"
    "$OUT/run"
done
sh harness/true-shuffle/check.sh
BUILD_DIR="$OUT/smart" sh harness/smart-playlists/check.sh
sh harness/playlist-history/check.sh
sh harness/song-bookmarks/check.sh
sh harness/song-snooze/check.sh
BUILD_DIR="$OUT/presets" sh harness/queue-presets/check.sh
sh harness/echo-preview/check.sh
sh harness/lyrics-practice/check.sh
sh harness/favourite-lyrics/check.sh
sh harness/immersive/check.sh
sh harness/playback-tools/check.sh
sh harness/player-extras/check.sh
sh harness/lyrics-store/build.sh
BUILD_DIR="$OUT/duplicates" sh harness/local-duplicates/check.sh
sh harness/local-organiser/check.sh
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -Wall -Werror \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    harness/listening-tools/queue-check.m -framework UIKit -framework Foundation -o "$OUT/queue"
"$OUT/queue"
