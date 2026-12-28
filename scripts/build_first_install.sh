#!/usr/bin/env bash
# Build from the offline, pre-login base, never from a running phone.
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
stage="$work/first-install"
output="$project/build/first-install"
base="$work/polaris-steamos-rootfs.raw"
image="$stage/userdata.raw"
mountpoint="$stage/root"
[[ -f "$base" && ! -e "$image" ]]
mkdir -p "$stage" "$mountpoint" "$output"
MIX2S_PUBLIC=1 MIX2S_CPU_MODULES=1 MIX2S_BATTERY_MODULES=1 \
MIX2S_INITRAMFS_DIR="$stage/initramfs" MIX2S_BOOT_OUT="$stage/boot" \
MIX2S_KERNEL_OUT="$project/build/kernel-battery" bash "$project/scripts/build_boot.sh"
cp --reflink=auto --sparse=always "$base" "$image"
# New UUID prevents collision with a previous system-root installation.
uuid=$(cat /proc/sys/kernel/random/uuid)
sudo -n e2fsck -f -y "$image"
sudo -n tune2fs -U "$uuid" "$image"
loop=$(sudo -n losetup --find --show "$image")
mounted=0
cleanup() {
    if [[ "$mounted" == 1 ]]; then sudo -n umount "$mountpoint"; fi
    sudo -n losetup -d "$loop"
}
trap cleanup EXIT
sudo -n mount "$loop" "$mountpoint"
mounted=1
sudo -n python3 "$project/scripts/prepare_public_rootfs.py" "$mountpoint" "$project" \
    "$stage/initramfs/root-overlay" "$uuid"
sudo -n python3 "$project/scripts/audit_public_image.py" --root "$mountpoint" \
    --initramfs "$stage/initramfs" --private-key "$project/reports/private/maintenance-token"
sudo -n umount "$mountpoint"
mounted=0
sudo -n e2fsck -fn "$image"
img2simg "$image" "$output/userdata.img.partial"
mv "$output/userdata.img.partial" "$output/userdata.img"
cp "$stage/boot/polaris-steamos-system.img" "$output/boot.img"
echo "Public userdata-root images ready in $output"
