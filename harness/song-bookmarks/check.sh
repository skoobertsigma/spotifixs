#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/song-bookmarks.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cc -std=c11 -Wall -Wextra -Werror "$HERE/check.c" -lm -o "$OUT/playback"
"$OUT/playback"
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$SRC" "$HERE/store.m" \
    "$SRC/Shared/SongBookmarks/BookmarkStore.m" -framework Foundation -o "$OUT/store"
"$OUT/store" "$OUT"
