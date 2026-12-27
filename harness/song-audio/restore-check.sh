#!/bin/sh
set -eu
if [ "$#" -eq 0 ]; then
    set -- dj-mute report mixer manual race rollback seek neutral anchor continuity notification follows direct reconnect commit-generation dormant clock
elif [ "$#" -eq 1 ] && [ "$1" = --clock-only ]; then
    set -- clock
else
    echo "usage: $0 [--clock-only]" >&2
    exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../tweak/Sources" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
export CFFIXED_USER_HOME="$out"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "${SPEED_SOURCE:-$src/Shared/Player/SpeedPitch.x}" > "$out/SpeedPitch.gen.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
arch=$(uname -m)
target="$arch-apple-ios17.0-macabi"
# SpeedPitch requires lock-free 128-bit atomics on the render thread.
atomic_flag=
if [ "$arch" = x86_64 ]; then atomic_flag=-mcx16; fi
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Shared/Player/SpeedPitchMenu.x" > "$out/Menu.gen.m"
xcrun clang -target "$target" -isysroot "$sdk" -fobjc-arc \
    -DAudioComponentInstanceNew=RestoreCreate -DAudioUnitSetParameter=RestoreParameter -DAudioUnitReset=RestoreReset \
    -c "$src/Shared/Player/SGTimePitch.m" -o "$out/dsp.o"
xcrun clang -target "$target" $atomic_flag -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -Wno-deprecated-declarations -I"$out" -I"${SONGS_DIR:-$src/Shared/Player}" -I"$src/Shared/Player" -I"$src" \
    "$here/restore-check.m" "$src/Shared/Player/SGMixerLimit.m" "$src/Shared/Lossless/SGPCMReplacement.m" "$out/Menu.gen.m" "$src/Core/SGViewTree.m" "$here/../shared/lyrics-pip-disabled.m" "$out/dsp.o" \
    "$here/../shared/player-panel-disabled.m" \
    -framework AudioToolbox -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -o "$out/restore"
for order in "$@"; do
    "$out/restore" "dev.retrine.restore.$(basename "$out")" "$order"
done
