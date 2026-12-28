#!/bin/bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
kernel="$work/kernel-7.2.8"
cp "$project/config/kernel-polaris.config" "$kernel/.config"
cd "$kernel"
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 \
    drivers/soc/qcom/socinfo.ko drivers/thermal/qcom/lmh.ko drivers/interconnect/qcom/osm-l3.ko
mkdir -p "$project/build/modules"
for module in drivers/soc/qcom/socinfo.ko drivers/thermal/qcom/lmh.ko drivers/interconnect/qcom/osm-l3.ko; do
    destination="$project/build/modules/${module##*/}"
    cp "$module" "$destination"
    aarch64-linux-gnu-strip --strip-debug "$destination"
done
(cd "$project/build/modules" && sha256sum socinfo.ko lmh.ko osm-l3.ko > CPU-SHA256SUMS)
