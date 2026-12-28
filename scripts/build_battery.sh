#!/bin/bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
kernel="$work/kernel-7.2.8"
archive="$project/downloads/linux-sdm845-7.3.7-r0.tar.bz2"
reference="$work/battery-reference"
module="$work/battery-module"
python3 - "$archive" "$project/config/sources.json" <<'PY'
import hashlib,json,sys
with open(sys.argv[1],'rb') as f: actual=hashlib.file_digest(f,'sha512').hexdigest()
with open(sys.argv[2]) as f: expected=json.load(f)['sdm845_reference']['archive_sha512']
assert actual==expected,'Reference source archive hash mismatch'
print('Pinned SDM845 reference archive verified')
PY
mkdir -p "$reference" "$module" "$project/build/modules" "$project/build/kernel-battery"
tar --use-compress-program=lbzip2 -xf "$archive" -C "$reference" \
    linux-sdm845-7.3.7-r0/drivers/power/supply/pmi8998_fg.c
cp "$reference/linux-sdm845-7.3.7-r0/drivers/power/supply/pmi8998_fg.c" "$module/"
(cd "$module" && patch --batch -p1 < "$project/kernel/pmi8998-steam-compat.patch")
cp "$kernel/drivers/iio/adc/qcom-spmi-rradc.c" "$module/"
printf 'obj-m += pmi8998_fg.o qcom-spmi-rradc.o\n' > "$module/Makefile"
make -C "$kernel" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M="$module" -j8 modules
for name in pmi8998_fg qcom-spmi-rradc; do
    cp "$module/$name.ko" "$project/build/modules/"
    aarch64-linux-gnu-strip --strip-debug "$project/build/modules/$name.ko"
done
install -m644 "$project/kernel/polaris-battery.dts" "$kernel/arch/arm64/boot/dts/qcom/sdm845-xiaomi-polaris-steamos-battery.dts"
make -C "$kernel" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 qcom/sdm845-xiaomi-polaris-steamos-battery.dtb
cp "$project/build/kernel/Image.gz" "$project/build/kernel-battery/"
cp "$project/build/kernel/kernel.config" "$project/build/kernel-battery/"
cp "$kernel/arch/arm64/boot/dts/qcom/sdm845-xiaomi-polaris-steamos-battery.dtb" \
    "$project/build/kernel-battery/sdm845-xiaomi-polaris.dtb"
(cd "$project/build/kernel-battery" && sha256sum Image.gz sdm845-xiaomi-polaris.dtb kernel.config > SHA256SUMS)
(cd "$project/build/modules" && sha256sum pmi8998_fg.ko qcom-spmi-rradc.ko > BATTERY-SHA256SUMS)
