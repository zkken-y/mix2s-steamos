#!/usr/bin/env bash
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=${MIX2S_WORK:-$HOME/mix2s-steamos-work}
tree=${MIX2S_INITRAMFS_DIR:-$work/initramfs-steamos}
public=${MIX2S_PUBLIC:-0}
kernel=${MIX2S_KERNEL_OUT:-$project/build/kernel}
output=${MIX2S_BOOT_OUT:-$project/build/boot}
[[ -f "$kernel/Image.gz" && -f "$kernel/sdm845-xiaomi-polaris.dtb" ]]
mkdir -p "$tree"/{bin,sbin,dev,proc,sys,run,tmp,newroot,lib/firmware} "$output"
cp "$work/original-initramfs/bin/busybox" "$tree/bin/busybox"
ln -sfn busybox "$tree/bin/sh"
cp -a "$work/original-initramfs/lib/firmware/." "$tree/lib/firmware/"
if [[ "$public" != 1 && -f "$work/arm-smoke/manifest.json" ]]; then
    mkdir -p "$tree/armtest"
    cp -a "$work/arm-smoke/." "$tree/armtest/"
fi
cp "$project/board/init" "$tree/init"
chmod 0755 "$tree/init" "$tree/bin/busybox"
date -u +%s > "$tree/build-epoch"
[[ $(readlink "$tree/bin/sh") == busybox ]]
qemu-aarch64-static "$tree/bin/busybox" sh -n "$tree/init"
aarch64-linux-gnu-gcc -Os -static -s -Wall -Wextra -Werror "$project/board/reboot_bootloader.c" -o "$tree/bin/reboot-bootloader"
mkdir -p "$tree/root-overlay/usr/local/libexec" "$tree/root-overlay/usr/local/bin" \
    "$tree/root-overlay/etc/systemd/system/sysinit.target.wants"
for file in polaris-maintenance polaris-game-session polaris-steam-client polaris-restart-client polaris-hardware polaris-keys polaris-power-menu polaris-charger; do
    install -m755 "$project/board/$file" "$tree/root-overlay/usr/local/libexec/"
done
install -m755 "$project/board/polaris-wifi-profiles" "$tree/root-overlay/usr/local/libexec/"
mkdir -p "$tree/root-overlay/usr/lib/systemd/system-sleep"
install -m755 "$project/board/polaris-sleep-hook" "$tree/root-overlay/usr/lib/systemd/system-sleep/polaris-backlight"
if [[ -f "$project/build/hardware/libpolaris-cpuinfo.so" ]]; then
    mkdir -p "$tree/root-overlay/usr/local/lib"
    install -m755 "$project/build/hardware/libpolaris-cpuinfo.so" "$tree/root-overlay/usr/local/lib/"
fi
extra_cmdline=
if [[ "$public" == 1 ]]; then
    extra_cmdline+=' polaris.public=1 polaris.root=userdata'
fi
if [[ ${MIX2S_BATTERY_MODULES:-0} == 1 ]]; then
    extra_cmdline+=" polaris.battery=1"
    mkdir -p "$tree/root-overlay/usr/local/lib/modules/polaris-battery"
    for name in qcom-spmi-rradc pmi8998_fg; do
        install -m644 "$project/build/modules/$name.ko" "$tree/root-overlay/usr/local/lib/modules/polaris-battery/"
    done
    install -m755 "$project/board/polaris-battery" "$tree/root-overlay/usr/local/libexec/"
    cat >"$tree/root-overlay/etc/systemd/system/polaris-battery.service" <<'EOF'
[Unit]
Description=Polaris battery measurement providers
DefaultDependencies=no
ConditionKernelCommandLine=polaris.battery=1
After=systemd-udev-trigger.service
Before=sysinit.target upower.service
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/polaris-battery
RemainAfterExit=yes
TimeoutStartSec=15
EOF
    ln -sfn ../polaris-battery.service "$tree/root-overlay/etc/systemd/system/sysinit.target.wants/polaris-battery.service"
fi
if grep -qx CONFIG_EVENT_TRACING=y "$kernel/kernel.config" && [[ -f "$project/build/modules/fuse.ko" ]]; then
    extra_cmdline+=" polaris.trace=1"
    mkdir -p "$tree/root-overlay/usr/local/lib/modules/polaris-trace" "$tree/root-overlay/etc/systemd/system/sysinit.target.wants"
    install -m644 "$project/build/modules/fuse.ko" "$tree/root-overlay/usr/local/lib/modules/polaris-trace/fuse.ko"
    cat >"$tree/root-overlay/etc/systemd/system/polaris-fuse.service" <<'EOF'
[Unit]
Description=Matching Polaris FUSE module for desktop portals
DefaultDependencies=no
ConditionKernelCommandLine=polaris.trace=1
ConditionPathExists=!/sys/module/fuse
Before=sysinit.target
[Service]
Type=oneshot
ExecStart=/usr/bin/insmod /usr/local/lib/modules/polaris-trace/fuse.ko
RemainAfterExit=yes
EOF
    ln -sfn ../polaris-fuse.service "$tree/root-overlay/etc/systemd/system/sysinit.target.wants/polaris-fuse.service"
fi
if [[ ${MIX2S_CPU_MODULES:-0} == 1 ]]; then
    extra_cmdline+=" polaris.cpu=1"
    mkdir -p "$tree/root-overlay/usr/local/lib/modules/polaris-cpu"
    for name in socinfo lmh osm-l3; do
        install -m644 "$project/build/modules/$name.ko" "$tree/root-overlay/usr/local/lib/modules/polaris-cpu/"
    done
    install -m755 "$project/board/polaris-cpu-init" "$tree/root-overlay/usr/local/libexec/"
    cat >"$tree/root-overlay/etc/systemd/system/polaris-cpu.service" <<'EOF'
[Unit]
Description=Polaris CPU identification and frequency providers
DefaultDependencies=no
ConditionKernelCommandLine=polaris.cpu=1
After=systemd-udev-trigger.service
Before=sysinit.target
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/polaris-cpu-init
RemainAfterExit=yes
TimeoutStartSec=45
EOF
    ln -sfn ../polaris-cpu.service "$tree/root-overlay/etc/systemd/system/sysinit.target.wants/polaris-cpu.service"
fi
if [[ -f "$project/build/hardware/polaris-bluetooth-init" ]]; then
    mkdir -p "$tree/root-overlay/usr/local/bin"
    install -m755 "$project/build/hardware/polaris-bluetooth-init" "$tree/root-overlay/usr/local/bin/"
    install -m755 "$project/board/polaris-bluetooth" "$tree/root-overlay/usr/local/libexec/"
    install -m755 "$project/board/polaris-bluetooth-power" "$tree/root-overlay/usr/local/libexec/"
fi
if [[ -f "$project/build/apps/polaris-x11-test" ]]; then
    install -m755 "$project/build/apps/polaris-x11-test" "$tree/root-overlay/usr/local/bin/"
fi
if [[ -f "$project/build/apps/polaris-paddle" ]]; then
    mkdir -p "$tree/root-overlay/usr/local/bin"
    install -m755 "$project/build/apps/polaris-paddle" "$tree/root-overlay/usr/local/bin/"
fi
if [[ -f "$project/build/apps/polaris-startup" ]]; then
    install -m755 "$project/build/apps/polaris-startup" "$tree/root-overlay/usr/local/bin/"
fi
if [[ -f "$project/build/hardware/polaris-rmtfs" && -f "$project/build/hardware/libqrtr.so.1" ]]; then
    mkdir -p "$tree/root-overlay/usr/local/bin" "$tree/root-overlay/usr/lib"
    install -m755 "$project/build/hardware/polaris-rmtfs" "$tree/root-overlay/usr/local/bin/"
    install -m755 "$project/build/hardware/libqrtr.so.1" "$tree/root-overlay/usr/lib/libqrtr.so.1.0"
fi
python3 - "$project/reports/private/maintenance-token" "$tree/root-overlay/etc/polaris-maintenance-key" "$tree/root-overlay" "$public" <<'PY'
import pathlib, secrets, sys
key, output, overlay = map(pathlib.Path, sys.argv[1:4])
public = sys.argv[4] == '1'
if not public and not key.exists():
    key.parent.mkdir(parents=True, exist_ok=True)
    key.write_text(secrets.token_hex(32)+'\n')
    key.chmod(0o600)
if not public:
    output.write_text(key.read_text())
    output.chmod(0o600)
elif output.exists():
    output.unlink()
units = overlay/'etc/systemd/system'
units.mkdir(parents=True, exist_ok=True)
masked = ('etc.mount', 'home.mount', 'efi.mount', 'esp.mount', 'root.mount', 'srv.mount',
          'var-log.mount', 'var-tmp.mount', 'var-cache-pacman.mount',
          'var-lib-containers.mount', 'var-lib-docker.mount', 'var-lib-flatpak.mount',
          'var-lib-systemd-coredump.mount', 'var-lib-steamos\\x2dlog\\x2dsubmitter.mount',
          'steamos-offload.target', 'steamos-post-update.service')
masked += ('systemd-repart.service',)
masked += ('rauc.service',)
masked += ('set-bluetooth-mac-address.service',)
masked += ('atomupd.service',)
masked += ('dev-zram0.swap', 'systemd-zram-setup@zram0.service')
for name in masked:
    path = units/name
    if path.is_symlink() or path.exists(): path.unlink()
    path.symlink_to('/dev/null')
(units/'polaris-maintenance.service').write_text('''[Unit]
Description=Polaris early USB maintenance channel
DefaultDependencies=no
After=systemd-udev-trigger.service
Before=sysinit.target
ConditionPathExists=/dev/ttyGS0
[Service]
ExecStart=/usr/local/libexec/polaris-maintenance
Restart=always
RestartSec=2
[Install]
WantedBy=sysinit.target
''')
want = units/'sysinit.target.wants/polaris-maintenance.service'
want.parent.mkdir(parents=True, exist_ok=True)
if want.is_symlink() or want.exists(): want.unlink()
want.symlink_to('../polaris-maintenance.service')
if public:
    maintenance = units/'polaris-maintenance.service'
    maintenance.unlink()
    maintenance.symlink_to('/dev/null')
(overlay/'etc/systemd/zram-generator.conf').write_text('# Disabled until the matching kernel has been verified on hardware.\n')
(overlay/'etc/polaris-system-update-status').write_text('MIX 2S port: official Frame A/B system updater is not supported. Steam client updates remain enabled.\n')
(units/'polaris-charge.target').write_text('''[Unit]
Description=Polaris off-mode charger session
Requires=basic.target polaris-charger.service
After=basic.target
AllowIsolate=yes
''')
(units/'polaris-charger.service').write_text('''[Unit]
Description=Keep charger boot blank until the power key requests SteamOS
After=basic.target systemd-udev-trigger.service
PartOf=polaris-charge.target
[Service]
ExecStart=/usr/local/libexec/polaris-charger
Restart=on-failure
RestartSec=2
''')
(units/'polaris-keys.service').write_text('''[Unit]
Description=Polaris screen and power key handling
After=systemd-logind.service
Requires=systemd-logind.service
[Service]
ExecStart=/usr/local/libexec/polaris-keys
Restart=on-failure
RestartSec=2
[Install]
WantedBy=multi-user.target
''')
want=units/'multi-user.target.wants/polaris-keys.service'
want.parent.mkdir(parents=True,exist_ok=True)
if want.is_symlink(): want.unlink()
want.symlink_to('../polaris-keys.service')
for scope in ('system','user'):
    directory=overlay/f'etc/systemd/{scope}/steamos-manager.service.d'
    directory.mkdir(parents=True,exist_ok=True)
    (directory/'polaris-timeouts.conf').write_text('[Service]\nTimeoutStartSec=8s\nTimeoutStopSec=3s\nRestart=no\n')
(units/'polaris-wifi-profiles.service').write_text('''[Unit]
Description=Prepare persistent Polaris Wi-Fi profiles
After=NetworkManager.service
Requires=NetworkManager.service
Before=display-manager.service
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/polaris-wifi-profiles
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
''')
want = units/'multi-user.target.wants/polaris-wifi-profiles.service'
want.parent.mkdir(parents=True, exist_ok=True)
if want.is_symlink(): want.unlink()
want.symlink_to('../polaris-wifi-profiles.service')
if (overlay/'usr/local/bin/polaris-bluetooth-init').is_file():
    (units/'polaris-bluetooth.service').write_text('''[Unit]
Description=Polaris WCN3990 Bluetooth initialization
After=systemd-udev-trigger.service polaris-hardware.service
Before=bluetooth.service
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/polaris-bluetooth
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
''')
    want = units/'multi-user.target.wants/polaris-bluetooth.service'
    want.parent.mkdir(parents=True, exist_ok=True)
    if want.is_symlink(): want.unlink()
    want.symlink_to('../polaris-bluetooth.service')
    (units/'polaris-bluetooth-power.service').write_text('''[Unit]
Description=Power on Polaris Bluetooth after BlueZ is ready
After=bluetooth.service polaris-bluetooth.service
Requires=bluetooth.service
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/polaris-bluetooth-power
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
''')
    want = units/'multi-user.target.wants/polaris-bluetooth-power.service'
    if want.is_symlink(): want.unlink()
    want.symlink_to('../polaris-bluetooth-power.service')
    config = overlay/'etc/bluetooth/main.conf'
    config.parent.mkdir(parents=True, exist_ok=True)
    config.write_text('[General]\nName=MIX 2S SteamOS\nDiscoverableTimeout=180\nPrivacy=network\n[Policy]\nAutoEnable=true\n')
PY
(cd "$tree" && find . -print0 | sort -z | cpio --null -o --format=newc --owner=0:0 2>/dev/null | gzip -n -9) > "$output/initramfs.gz"
cat "$kernel/Image.gz" "$kernel/sdm845-xiaomi-polaris.dtb" > "$output/Image.gz-dtb"
for stage in probe system; do
    python3 "$project/scripts/make_boot_v0.py" \
        --kernel "$output/Image.gz-dtb" --ramdisk "$output/initramfs.gz" \
        --cmdline "console=tty0 loglevel=4 panic=15 fw_devlink=off deferred_probe_timeout=60 rdinit=/init polaris.stage=$stage $extra_cmdline" \
        --output "$output/polaris-steamos-$stage.img"
done
python3 - "$output" <<'PY'
import pathlib, sys
for p in pathlib.Path(sys.argv[1]).glob('*.img'):
    assert p.stat().st_size < 64 * 1024 * 1024, 'Boot image exceeds device partition size'
    assert p.read_bytes()[:8] == b'ANDROID!'
    print(p.name, p.stat().st_size)
PY
(cd "$output" && sha256sum *.img initramfs.gz > SHA256SUMS)
