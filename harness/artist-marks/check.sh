#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
src=tweak/Sources
art="$src/Shared/AnimatedArtwork"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -I"$src" harness/artist-marks/ink.c -o "$out/ink"
"$out/ink"
compile() {
    xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$sdk" \
        -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" -I"$src" -fobjc-arc \
        -framework Foundation -framework Security -framework UIKit -framework CoreGraphics -framework ImageIO "$@"
}
for test in catalog apple wiki; do
    compile "harness/artist-marks/$test.m" -o "$out/$test"
    "$out/$test"
done
compile harness/artist-marks/cache.m "$art/SGMarks.m" "$art/SGMarkMedia.m" -o "$out/cache"
"$out/cache" "$out"
