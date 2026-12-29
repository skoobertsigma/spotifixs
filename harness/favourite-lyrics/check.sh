#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/favourite-lyrics.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$SRC" "$HERE/store.m" \
    "$SRC/Shared/FavouriteLyrics/FavouriteStore.m" "$SRC/Shared/SongBookmarks/BookmarkStore.m" \
    -framework Foundation -o "$OUT/check"
"$OUT/check" "$OUT"
