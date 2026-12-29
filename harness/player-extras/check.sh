#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
cc -std=c11 -Wall -Wextra -Werror -I"$SRC" "$HERE/main.c" -lm -o "$OUT/check"
"$OUT/check"
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$SRC" "$HERE/store.m" \
    "$SRC/Shared/PlayerExtras/JournalStore.m" "$SRC/Shared/SongBookmarks/BookmarkStore.m" \
    -framework Foundation -o "$OUT/store"
"$OUT/store" "$OUT"
