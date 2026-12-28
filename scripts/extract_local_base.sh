#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
previous=${1:?Usage: extract_local_base.sh /path/to/the-verified-polaris.sqfs}
boot=${2:-$project/reports/private/recovery-backup/boot.img}
python3 - "$previous" <<'PY'
import hashlib, pathlib, sys
p = pathlib.Path(sys.argv[1])
with p.open('rb') as source:
    digest = hashlib.file_digest(source, 'sha256').hexdigest()
if digest != '126eda20b34e32410bbd0fb259910e47653cfe8021dd9fc3ea114c6390e65c03':
    raise ValueError('Local hardware base differs from this device\'s verified original boot manifest')
print('Local polaris hardware base verified')
PY
mkdir -p "$work/original-boot" "$work/original-initramfs"
unpack_bootimg --boot_img "$boot" --out "$work/original-boot"
(cd "$work/original-initramfs" && gzip -dc "$work/original-boot/ramdisk" | cpio -idm --no-absolute-filenames --no-preserve-owner 2>/dev/null)
unsquashfs -f -no-progress -d "$work/chromeos-firmware" "$previous" lib/firmware usr/lib/firmware
unsquashfs -f -no-progress -d "$work/chromeos-helpers" "$previous" usr/bin/rmtfs usr/bin/tqftpserv usr/bin/qrtr-ns 'usr/lib64/libqrtr.so*'
