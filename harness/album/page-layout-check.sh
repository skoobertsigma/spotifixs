#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/album-page-layout.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
# Keep production hooks intact but point them at deterministic UIKit subclasses
# so that the operating system's own layout passes do not affect the counts.
sed -e 's/^%hook UICollectionViewCompositionalLayout$/%hook PageLayoutProbe/' \
    -e 's/^%hook UICollectionView$/%hook PageListProbe/' \
    "$SRC/Redesigned/Kit/SGRPageLayout.x" > "$OUT/layout.x"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$OUT/layout.x" > "$OUT/layout.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Redesigned/Kit" \
    -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    "$HERE/page-layout-check.m" "$OUT/layout.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$OUT/album-page-layout"
"$OUT/album-page-layout"
