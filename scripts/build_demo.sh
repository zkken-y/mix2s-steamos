#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
reference="$work/steamframe-rootfs"
mkdir -p "$project/build/apps"
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -Werror --sysroot="$reference" \
    -I"$reference/usr/include/SDL2" -L"$reference/usr/lib" \
    -Wl,-rpath-link,"$reference/usr/lib" \
    "$project/apps/polaris-paddle.c" -lSDL2 -o "$project/build/apps/polaris-paddle"
file "$project/build/apps/polaris-paddle"
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -Werror --sysroot="$reference" \
    -I"$reference/usr/include/SDL2" -L"$reference/usr/lib" \
    -Wl,-rpath-link,"$reference/usr/lib" \
    "$project/apps/polaris-startup.c" -lSDL2 -o "$project/build/apps/polaris-startup"
