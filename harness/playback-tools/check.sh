#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
src=$(cd "$here/../../tweak/Sources" && pwd)
cc -std=c11 -Wall -Wextra -Werror -I"$src" "$here/check.c" -lm -o "$out/playback"
"$out/playback"
# Exercise the Foundation-only edit validation and link parser unchanged.
tools="$src/Shared/PlaybackTools"
sed -n '/^static BOOL eligible(/,/^}/p' "$tools/QueueUndo.x" > "$out/eligible.inc"
sed -n '/^static NSString \*linkURI(/,/^}/p' "$tools/Detour.m" > "$out/link.inc"
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$src" -I"$out" "$here/check.m" -framework Foundation -o "$out/links"
"$out/links"
