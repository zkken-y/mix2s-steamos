#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
kernel=${MIX2S_KERNEL_DIR:-$work/kernel-7.2.8}
[[ -f "$kernel/.config" && -f "$kernel/.polaris-hardware" ]]
output=${MIX2S_KERNEL_OUT:-$project/build/kernel}
mkdir -p "$output"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
export KBUILD_BUILD_USER=polaris KBUILD_BUILD_HOST=builder KBUILD_BUILD_VERSION=1
export KBUILD_BUILD_TIMESTAMP='2026-12-28 00:00:00 UTC'
cd "$kernel"
scripts/config --set-str LOCALVERSION '-polaris-steamos' -d LOCALVERSION_AUTO \
    -e BINFMT_MISC -e BTRFS_FS -e EXT4_FS -e OVERLAY_FS -e SQUASHFS \
    -e SCSI_UFSHCD -e SCSI_UFS_QCOM -e BLK_DEV_SD -e EFI_PARTITION \
    -e USB_CONFIGFS -e USB_CONFIGFS_ACM -e CONFIGFS_FS \
    -e DEVTMPFS -e DEVTMPFS_MOUNT -e TMPFS -e TMPFS_POSIX_ACL -e TMPFS_XATTR \
    -e POWER_SUPPLY -e CHARGER_QCOM_SMB2 \
    -e USER_NS -e CGROUPS -e SECCOMP -e SECCOMP_FILTER -e SYN_COOKIES
if [[ ${MIX2S_RUNTIME_KERNEL:-0} == 1 ]]; then
    scripts/config -e INTERCONNECT_QCOM_OSM_L3 -e DMABUF_HEAPS_SYSTEM -e DMABUF_HEAPS_CMA \
        -e FTRACE -e FTRACE_SYSCALLS -e ZRAM -e ZSMALLOC -e ZRAM_BACKEND_ZSTD
fi
if [[ ${MIX2S_TRACE_KERNEL:-0} == 1 ]]; then
    # Isolated tracefs support: leave interconnect and DMA heap settings alone.
    scripts/config -e FTRACE -e FTRACE_SYSCALLS -d FUNCTION_TRACER -d FUNCTION_GRAPH_TRACER
fi
make -s olddefconfig
for symbol in ARM64_4K_PAGES BINFMT_MISC BTRFS_FS EXT4_FS SCSI_UFS_QCOM DRM_MSM USB_CONFIGFS_ACM USER_NS; do
    grep -qx "CONFIG_${symbol}=y" .config || { echo "Required built-in missing: $symbol" >&2; exit 1; }
done
make -j"${JOBS:-12}" Image.gz qcom/sdm845-xiaomi-polaris.dtb
cp arch/arm64/boot/Image.gz "$output/"
cp arch/arm64/boot/dts/qcom/sdm845-xiaomi-polaris.dtb "$output/"
cp .config "$output/kernel.config"
cp include/config/kernel.release "$output/"
(cd "$output" && sha256sum Image.gz sdm845-xiaomi-polaris.dtb kernel.config > SHA256SUMS)
