#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
SDK=$(xcrun --sdk macosx --show-sdk-path)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
mkdir "$OUT/home"
xcrun --sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -fobjc-arc -Wall -Werror \
    "$HERE/check.m" "$SRC/Shared/LocalOrganiser/AlbumSuggestions.m" "$SRC/Shared/LocalFiles/LocalMusicIndex.m" \
    "$SRC/Shared/LocalFiles/LocalFiles.m" "$SRC/Core/SGDataRoot.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework ImageIO -o "$OUT/check"
CFFIXED_USER_HOME="$OUT/home" "$OUT/check"
