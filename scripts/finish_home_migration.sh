#!/bin/bash
# Finish the already prepared copy without formatting or removing the source.
set -euo pipefail
[[ $(findmnt -n -o SOURCE --target /) == /dev/sda21 ]]
[[ $(findmnt -n -o SOURCE --target /mnt/polaris-home) == /dev/sda22 ]]
[[ $(blkid -s LABEL -o value /dev/sda22) == steam-home ]]
[[ ! -e /home.root-backup && ! -e /etc/polaris-home-enabled ]]
[[ -x /mnt/polaris-home/steamos/.local/share/Steam/steamrtarm64/steam ]]
! mountpoint -q /home
pkill -TERM -u 1000 -x steam || true
for n in {1..15}; do
    pgrep -u 1000 -x steam >/dev/null || break
    sleep 1
done
! pgrep -u 1000 -x steam >/dev/null
rsync -aHAXx --numeric-ids --partial /home/ /mnt/polaris-home/
sync -f /mnt/polaris-home
[[ $(stat -c %u /mnt/polaris-home/steamos) == 1000 ]]
mv /home /home.root-backup
mkdir -m755 /home
if ! mount -t ext4 -o noatime /dev/sda22 /home; then
    rmdir /home
    mv /home.root-backup /home
    exit 1
fi
umount /mnt/polaris-home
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
echo 'Home migration complete; original directory retained in /home.root-backup'
