#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
reference="$work/steamframe-rootfs"
image="$work/polaris-steamos-rootfs.raw"
mountpoint="$work/rootfs-build"
[[ -f "$reference/usr/lib/steam/steam.tar.zst" && -f "$reference/usr/lib/os-release" ]]
[[ ! -e "$image" ]] || { echo "Root image already exists; preserve it and choose a new output name." >&2; exit 1; }
mkdir -p "$mountpoint" "$project/build/rootfs"
truncate -s 14G "$image"
mkfs.ext4 -q -F -L steamos-polaris "$image"
loop=$(sudo -n losetup --find --show "$image")
mounted=0
cleanup() {
    if [[ "$mounted" == 1 ]]; then sudo -n umount "$mountpoint" || true; fi
    sudo -n losetup -d "$loop" || true
}
trap cleanup EXIT
sudo -n mount "$loop" "$mountpoint"
mounted=1
sudo -n rsync -aHAX --numeric-ids --filter='-x btrfs.*' "$reference/" "$mountpoint/"
sudo -n python3 - "$mountpoint" "$project" <<'PY'
from pathlib import Path
import shutil, sys
root, project = map(Path, sys.argv[1:])
def put(name, text, mode=0o644):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink():
        path.unlink()
    path.write_text(text)
    path.chmod(mode)
def link(name, target):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink() or path.exists(): path.unlink()
    path.symlink_to(target)
put('etc/polaris-steamos', 'device=xiaomi-polaris\nsource=steamframe-0.3.0\nstage=prototype\n')
put('etc/fstab', 'LABEL=steamos-polaris / ext4 defaults,noatime 0 1\n')
put('etc/hostname', 'mix2s-steamos\n')
put('etc/machine-id', '')
# The generic root uses the firmware paths established by the existing polaris DTS.
firmware = Path.home().joinpath('mix2s-steamos-work/original-initramfs/lib/firmware')
shutil.copytree(firmware, root/'usr/lib/firmware', dirs_exist_ok=True, symlinks=True)
for name in ('polaris-steam-client', 'polaris-game-session', 'polaris-maintenance'):
    path = root/'usr/local/libexec'/name
    path.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(project/'board'/name, path)
    path.chmod(0o755)
shutil.copy2(project/'build/kernel/kernel.config', root/'etc/polaris-kernel.config')
shutil.copy2(Path.home().joinpath('mix2s-steamos-work/initramfs-steamos/bin/reboot-bootloader'), root/'usr/local/bin/polaris-reboot-bootloader')
shutil.copy2(Path.home().joinpath('mix2s-steamos-work/original-initramfs/bin/busybox'), root/'usr/local/bin/polaris-busybox')
put('usr/share/wayland-sessions/polaris-steam.desktop', '[Desktop Entry]\nName=SteamOS on MIX 2S\nExec=/usr/local/libexec/polaris-game-session\nType=Application\nDesktopNames=gamescope\n')
put('etc/sddm.conf.d/zz-polaris.conf', '[General]\nDisplayServer=wayland\n[Autologin]\nUser=steamos\nSession=polaris-steam.desktop\nRelogin=true\n')
# Frame hardware/boot management is specific to SM8650 and its partition layout.
masked = []
for unit in (root/'usr/lib/systemd/system').iterdir():
    name = unit.name
    if name.startswith(('deckard-', 'steamvr-', 'usb-gadget', 'steamos-atomupd', 'steamos-update')) or name in {
        'iris-driver-rebind.service', 'dsp_service.service', 'softapmanager.service',
        'gpu-trace.service', 'setubootenv.service', 'steam-video-codec-setup.service',
        'steamos-boot.service', 'steamos-firmware-update.service',
    }:
        link('etc/systemd/system/'+name, '/dev/null')
        masked.append(name)
for unit in (root/'usr/lib/systemd/user').glob('steamvr*'):
    link('etc/systemd/user/'+unit.name, '/dev/null')
put('etc/systemd/system/polaris-maintenance.service', '''[Unit]
Description=Polaris USB maintenance channel
After=systemd-udev-trigger.service
ConditionPathExists=/dev/ttyGS0
[Service]
ExecStart=/usr/local/libexec/polaris-maintenance
Restart=always
RestartSec=2
[Install]
WantedBy=multi-user.target
''')
link('etc/systemd/system/multi-user.target.wants/polaris-maintenance.service', '../polaris-maintenance.service')
link('etc/systemd/system/default.target', '/usr/lib/systemd/system/graphical.target')
put('etc/polaris-masked-frame-units', '\n'.join(sorted(masked))+'\n')
print('Applied polaris root overlay; masked', len(masked), 'Frame-specific system units')
PY
steam="$mountpoint/home/steamos/.local/share/Steam"
sudo -n mkdir -p "$steam"
sudo -n tar --zstd -xf "$reference/usr/lib/steam/steam.tar.zst" -C "$steam"
sudo -n rm -f "$mountpoint/usr/lib/steam/steam.tar.zst"
sudo -n chown -R 1000:1000 "$mountpoint/home/steamos"
sudo -n chmod 0755 "$mountpoint/home/steamos"
sudo -n sync -f "$mountpoint"
sudo -n du -sh "$mountpoint"
sudo -n umount "$mountpoint"
mounted=0
sudo -n e2fsck -fn "$image"
sudo -n chown "$(id -u):$(id -g)" "$image"
img2simg "$image" "$project/build/rootfs/polaris-steamos-system.img"
printf 'Filesystem checked; initial sparse image assembled. Run finalize_rootfs.sh before flashing.\n' > "$project/build/rootfs/assembled.txt"
echo "Root filesystem ready: $project/build/rootfs/polaris-steamos-system.img"
