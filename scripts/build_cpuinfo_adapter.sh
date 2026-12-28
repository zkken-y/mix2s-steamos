#!/bin/bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
reference=${MIX2S_WORK:-$HOME/mix2s-steamos-work}/steamframe-rootfs
mkdir -p "$project/build/hardware"
flags=(-O2 -Wall -Wextra -Werror --sysroot="$reference" -L"$reference/usr/lib" -Wl,-rpath-link,"$reference/usr/lib")
aarch64-linux-gnu-gcc "${flags[@]}" -fPIC -shared "$project/board/cpuinfo_adapter.c" -ldl -pthread -o "$project/build/hardware/libpolaris-cpuinfo.so"
aarch64-linux-gnu-gcc "${flags[@]}" "$project/board/cpuinfo_probe.c" -ldl -o "$project/build/hardware/polaris-cpuinfo-probe"
