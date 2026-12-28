#!/bin/bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
reference="$work/steamframe-rootfs"
mkdir -p "$project/build/apps"
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -Werror --sysroot="$reference" \
    -I"$reference/usr/include" -L"$reference/usr/lib" -Wl,-rpath-link,"$reference/usr/lib" \
    "$project/board/x11_input.c" -lX11 -lXtst -o "$project/build/apps/polaris-x11-test"
