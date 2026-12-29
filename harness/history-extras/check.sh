#!/bin/sh
set -eu
cd "$(dirname "$0")"
OUT=${BUILD_DIR:-build}
mkdir -p "$OUT"
if command -v cc >/dev/null 2>&1; then
    cc -std=c11 -Wall -Wextra -Werror check.c -o "$OUT/check"
    "$OUT/check"
else
    python -m ziglang cc -std=c11 -Wall -Wextra -Werror check.c -o "$OUT/check.exe"
    "$OUT/check.exe"
fi
