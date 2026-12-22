#!/bin/sh
# Run Echo's playback, playlist and offline OpenAI checks on macOS without Spotify or a simulator.
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun clang -std=c11 -Wall -Wextra -Werror settle.c -o "$out/settle"
"$out/settle"
xcrun clang -std=c11 -Wall -Wextra -Werror ../echo-stage/check.c -o "$out/echo-stage"
"$out/echo-stage"
xcrun clang -std=c11 -Wall -Wextra -Werror ../echo-stage/six.c -o "$out/echo-six"
"$out/echo-six"
xcrun clang -fobjc-arc -Wall -Wextra -Werror -I ../../tweak/Sources -framework Foundation check.m \
    ../../tweak/Sources/Shared/MixDJ/EchoPlaylist.m ../../tweak/Sources/Shared/MixDJ/MixDJOpenAI.m -o "$out/echo-playlist-check"
"$out/echo-playlist-check"
xcrun clang -fobjc-arc -Wall -Wextra -Werror -I ../../tweak/Sources -framework Foundation -framework CoreFoundation \
    taste-file.m ../../tweak/Sources/Shared/MixDJ/MixDJTasteFile.m -o "$out/echo-taste-check"
"$out/echo-taste-check"
