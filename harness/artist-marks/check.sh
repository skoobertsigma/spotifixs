#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
src=tweak/Sources
art="$src/Shared/AnimatedArtwork"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -I"$src" harness/artist-marks/ink.c -o "$out/artist-marks-ink"
"$out/artist-marks-ink"
compile() {
    xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$sdk" \
        -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" -I"$src" -fobjc-arc \
        -framework Foundation -framework Security -framework UIKit -framework CoreGraphics -framework ImageIO "$@"
}
compile harness/artist-marks/catalog.m -o "$out/artist-catalog"
"$out/artist-catalog"
compile harness/artist-marks/apple.m -o "$out/artist-apple"
"$out/artist-apple"
compile harness/artist-marks/music-kit.m "$art/SGMarkHTTP.m" -o "$out/artist-music-kit"
"$out/artist-music-kit"
compile harness/artist-marks/wiki.m -o "$out/artist-wiki"
"$out/artist-wiki"
compile harness/artist-marks/cache.m "$art/SGMarks.m" "$art/SGMarkMedia.m" -o "$out/artist-marks-cache"
"$out/artist-marks-cache" "$out"
