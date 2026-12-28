#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
reference="$work/steamframe-rootfs"
mkdir -p "$project/build/hardware"
aarch64-linux-gnu-gcc --sysroot="$reference" -Os -s -Wall -Wextra -Werror \
    "$project/board/bluetooth_init.c" -o "$project/build/hardware/polaris-bluetooth-init"
