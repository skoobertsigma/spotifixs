#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=${BUILD_DIR:-build}
mkdir -p "$out"
src=../../tweak/Sources
smart=$src/Shared/SmartPlaylists
if command -v cc >/dev/null 2>&1; then
    cc -std=c11 -Wall -Wextra -Werror -I "$src" filter.c -o "$out/filter"
    "$out/filter"
else
    python -m ziglang cc -std=c11 -Wall -Wextra -Werror -I "$src" filter.c -o "$out/filter.exe"
    "$out/filter.exe"
fi
# The remaining tests need Apple's Foundation and iOS headers.
if [ "$(uname -s)" != Darwin ]; then
    echo 'SKIP Smart Playlists Foundation harness and iOS syntax checks (requires macOS)'
    exit 0
fi
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I "$src" -framework Foundation \
    check.m "$smart/SGSmartRules.m" -o "$out/check"
"$out/check"
xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 -fobjc-arc -Wall -Werror \
    -I "$src" -fsyntax-only "$smart"/*.m
