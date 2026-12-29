#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
cc -std=c11 -Wall -Wextra -Werror -I"$SRC" "$HERE/coverage.c" -o "$OUT/coverage"
"$OUT/coverage"
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$SRC" "$HERE/check.m" \
    "$SRC/Shared/PlaylistHistory/SGPlaylistHistory.m" \
    "$SRC/Redesigned/Playlist/PlaylistSnapshot.m" "$SRC/Redesigned/BulkTranslation/BulkTracks.m" \
    -framework Foundation -o "$OUT/check"
"$OUT/check" "$OUT"
