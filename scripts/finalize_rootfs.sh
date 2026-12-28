#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
image="$work/polaris-steamos-rootfs.raw"
mountpoint="$work/rootfs-finalize"
[[ -f "$project/build/rootfs/assembled.txt" && -f "$image" ]]
[[ -f "$work/chromeos-firmware/lib/firmware/qcom/sdm845/Xiaomi/polaris/modem.mbn" ]]
mkdir -p "$mountpoint"
loop=$(sudo -n losetup --find --show "$image")
mounted=0
cleanup() {
    if [[ "$mounted" == 1 ]]; then sudo -n umount "$mountpoint" || true; fi
    sudo -n losetup -d "$loop" || true
}
trap cleanup EXIT
sudo -n mount "$loop" "$mountpoint"
mounted=1
sudo -n rsync -a "$work/chromeos-firmware/lib/firmware/" "$mountpoint/usr/lib/firmware/"
sudo -n install -m755 "$work/chromeos-helpers/usr/bin/rmtfs" "$mountpoint/usr/local/bin/polaris-rmtfs"
sudo -n install -m755 "$work/chromeos-helpers/usr/bin/tqftpserv" "$mountpoint/usr/local/bin/polaris-tqftpserv"
sudo -n cp -a "$work/chromeos-helpers/usr/lib64/"libqrtr.so* "$mountpoint/usr/lib/"
sudo -n install -m755 "$project/board/polaris-hardware" "$mountpoint/usr/local/libexec/"
sudo -n install -m755 "$project/board/polaris-maintenance" "$mountpoint/usr/local/libexec/"
sudo -n python3 - "$mountpoint" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1])
unit = root/'etc/systemd/system/polaris-hardware.service'
unit.write_text('''[Unit]
Description=Polaris remote processors and firmware services
After=systemd-udev-trigger.service
Before=NetworkManager.service display-manager.service
[Service]
Type=simple
ExecStart=/usr/local/libexec/polaris-hardware
Restart=on-failure
[Install]
WantedBy=multi-user.target
''')
link = root/'etc/systemd/system/multi-user.target.wants/polaris-hardware.service'
if link.is_symlink(): link.unlink()
link.symlink_to('../polaris-hardware.service')
assert (root/'home/steamos/.local/share/Steam/steamrtarm64/steam').is_file()
assert (root/'etc/polaris-steamos').is_file()
assert (root/'usr/lib/firmware/qcom/sdm845/Xiaomi/polaris/a630_zap.mbn').is_file()
print('Final root: native ARM Steam client and polaris firmware verified present')
PY
sudo -n sync -f "$mountpoint"
sudo -n umount "$mountpoint"
mounted=0
sudo -n e2fsck -fn "$image"
img2simg "$image" "$project/build/rootfs/polaris-steamos-system.final.img"
mv "$project/build/rootfs/polaris-steamos-system.final.img" "$project/build/rootfs/polaris-steamos-system.img"
python3 - "$project/build/rootfs" <<'PY'
import hashlib, json, pathlib, struct, sys
root = pathlib.Path(sys.argv[1])
p = root/'polaris-steamos-system.img'
with p.open('rb') as stream:
    header = stream.read(28)
    magic, major, minor, file_header, chunk_header, block, blocks, chunks, checksum = struct.unpack('<IHHHHIIII', header)
    assert magic == 0xed26ff3a and major == 1
    stream.seek(0)
    digest = hashlib.file_digest(stream, 'sha256').hexdigest()
result = {'device': 'polaris', 'file': p.name, 'size': p.stat().st_size,
          'expanded_size': block * blocks, 'sha256': digest, 'stage': 'prototype-needs-device-validation'}
(root/'ready.json').write_text(json.dumps(result, indent=2)+'\n')
(root/'SHA256SUMS').write_text(digest+'  '+p.name+'\n')
print(json.dumps(result, indent=2))
PY
