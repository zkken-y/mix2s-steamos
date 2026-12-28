#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
reference="$work/steamframe-rootfs"
qrtr=${MIX2S_QRTR_SOURCE:-$HOME/polaris-cros/hw/qrtr}
rmtfs=${MIX2S_RMTFS_SOURCE:-$HOME/polaris-cros/hw/rmtfs}
output="$project/build/hardware"
mkdir -p "$output"
cc=aarch64-linux-gnu-gcc
"$cc" --sysroot="$reference" -O2 -fPIC -shared -Wl,-soname,libqrtr.so.1 \
    -I"$qrtr/include" "$qrtr/lib/qrtr.c" "$qrtr/lib/qmi.c" "$qrtr/lib/logging.c" \
    -o "$output/libqrtr.so.1"
"$cc" --sysroot="$reference" -O2 -I"$qrtr/include" -I"$rmtfs" \
    -L"$output" -L"$reference/usr/lib" -Wl,-rpath-link,"$reference/usr/lib" \
    "$rmtfs/qmi_rmtfs.c" "$rmtfs/rmtfs.c" "$rmtfs/rproc.c" "$rmtfs/sharedmem.c" \
    "$rmtfs/storage.c" "$rmtfs/util.c" \
    -l:libqrtr.so.1 -ludev -lpthread -o "$output/polaris-rmtfs"
file "$output/polaris-rmtfs" "$output/libqrtr.so.1"
aarch64-linux-gnu-strip --strip-unneeded "$output/polaris-rmtfs" "$output/libqrtr.so.1"
