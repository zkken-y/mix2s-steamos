#!/usr/bin/env bash
# Device-side, one-time migration. The owner explicitly authorized discarding old userdata.
set -euo pipefail
target=/dev/sda22
[[ $(cat /sys/class/block/sda22/uevent) == *'PARTNAME=userdata'* ]]
[[ $(blockdev --getsize64 "$target") == 232205037568 ]]
[[ $(findmnt -n -o SOURCE --target /) == /dev/sda21 ]]
! findmnt -rn -S "$target" >/dev/null
! mountpoint -q /home
[[ ! -e /home.root-backup && ! -e /etc/polaris-home-enabled ]]
[[ -d /home/steamos/.local/share/Steam && ! -L /home ]]
mkdir -p /mnt/polaris-home
echo 'Validated exact polaris userdata partition and current root; preparing Steam data partition'
mkfs.ext4 -F -m 0 -L steam-home "$target"
mount -t ext4 -o noatime "$target" /mnt/polaris-home
trap 'umount /mnt/polaris-home 2>/dev/null || true' EXIT
echo 'Copying user directory, preserving permissions, links, ACLs and capabilities'
rsync -aHAX --numeric-ids /home/ /mnt/polaris-home/
sync -f /mnt/polaris-home
[[ -x /mnt/polaris-home/steamos/.local/share/Steam/steamrtarm64/steam ]]
[[ $(stat -c %u /mnt/polaris-home/steamos) == 1000 ]]
mv /home /home.root-backup
mkdir -m755 /home
if ! mount -t ext4 -o noatime "$target" /home; then
    rmdir /home
    mv /home.root-backup /home
    exit 1
fi
umount /mnt/polaris-home
trap - EXIT
python3 - <<'PY'
from pathlib import Path
p=Path('/etc/fstab')
lines=[line for line in p.read_text().splitlines() if not (len(parts:=line.split())>1 and parts[1]=='/home')]
lines.append('LABEL=steam-home /home ext4 defaults,noatime 0 2')
p.write_text('\n'.join(lines)+'\n')
mask=Path('/etc/systemd/system/home.mount')
if mask.is_symlink() and str(mask.readlink())=='/dev/null': mask.unlink()
Path('/etc/polaris-home-enabled').write_text('partition=userdata\nlabel=steam-home\n')
PY
systemctl daemon-reload
df -h / /home
echo 'Steam home migration completed; old root copy retained at /home.root-backup'
