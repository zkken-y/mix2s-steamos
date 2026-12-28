#!/usr/bin/env python3
"""Apply the public, account-free overlay to a mounted, offline root image."""
import argparse
from pathlib import Path
import shutil
import subprocess


def prepare(root, project, overlay, uuid):
    def remove(name):
        path = root / name
        if path.is_symlink() or path.is_file():
            path.unlink()
        elif path.is_dir():
            shutil.rmtree(path)

    def put(name, text, mode=0o644):
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if path.is_symlink():
            path.unlink()
        path.write_text(text)
        path.chmod(mode)

    def mask(name):
        name = 'etc/systemd/system/' + name
        remove(name)
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.symlink_to('/dev/null')

    assert (root / 'etc/polaris-steamos').is_file()
    assert (root / 'home/steamos/.local/share/Steam/steamrtarm64/steam').is_file()
    subprocess.run(['rsync', '-aH', str(overlay) + '/', str(root) + '/'], check=True)
    # Recreate home from only the factory Steam payload, never from the handset.
    # This also makes a rebuild fail closed if the offline source was used before.
    steam = root / 'home/steamos/.local/share/Steam'
    forbidden = [*steam.glob('ssfn*')]
    forbidden += [steam / name for name in ('config/loginusers.vdf', 'userdata')]
    if any(path.exists() for path in forbidden):
        raise ValueError('Source root contains Steam account state; use a pristine offline base')
    # Factory payload is retained; no user configuration, cache, history or logs.
    for name in ('config', 'userdata', 'logs', 'appcache', 'depotcache', 'htmlcache',
                 'steamapps', 'controller_config', 'dumps'):
        remove('home/steamos/.local/share/Steam/' + name)
    for path in list((root / 'home/steamos').iterdir()):
        if path.name != '.local':
            remove(str(path.relative_to(root)))
    local = root / 'home/steamos/.local'
    for path in list(local.iterdir()):
        if path.name != 'share':
            remove(str(path.relative_to(root)))
    share = local / 'share'
    for path in list(share.iterdir()):
        if path.name != 'Steam':
            remove(str(path.relative_to(root)))
    for name in ('root', 'var/log', 'var/lib/bluetooth', 'var/lib/NetworkManager',
                 'var/lib/iwd', 'var/lib/sddm', 'var/lib/systemd/coredump',
                 'var/lib/polaris', 'var/lib/systemd/random-seed', 'tmp', 'var/tmp',
                 'etc/NetworkManager/system-connections', 'etc/ssh/ssh_host_*',
                 'etc/polaris-maintenance-key', 'etc/polaris-home-enabled',
                 'home.root-backup', 'etc/steamos-oobe-image'):
        if '*' in name:
            for path in root.glob(name):
                remove(str(path.relative_to(root)))
        else:
            remove(name)
    for name, mode in (('root', 0o700), ('var/log', 0o755), ('tmp', 0o1777),
                       ('var/tmp', 0o1777), ('var/lib/bluetooth', 0o700),
                       ('etc/NetworkManager/system-connections', 0o700)):
        (root / name).mkdir(parents=True, exist_ok=True)
        (root / name).chmod(mode)
    for name in ('etc/machine-id', 'var/lib/dbus/machine-id'):
        remove(name)
    put('etc/machine-id', '')
    dbus_id = root / 'var/lib/dbus/machine-id'
    dbus_id.parent.mkdir(parents=True, exist_ok=True)
    dbus_id.symlink_to('/etc/machine-id')
    # No preconfigured password or reusable authentication material.
    shadow = root / 'etc/shadow'
    lines = []
    for line in shadow.read_text().splitlines():
        parts = line.split(':')
        if parts[0] in ('root', 'steamos'):
            parts[1] = '!'
        lines.append(':'.join(parts))
    shadow.write_text('\n'.join(lines) + '\n')
    put('etc/fstab', f'UUID={uuid} / ext4 defaults,noatime 0 1\n')
    put('etc/polaris-steamos', 'device=xiaomi-polaris\nlayout=userdata-root\nstage=preview\n')
    put('etc/polaris-cef-backend', 'opengl\n')
    put('etc/systemd/logind.conf.d/60-polaris.conf',
        '[Login]\nHandlePowerKey=ignore\nHandlePowerKeyLongPress=ignore\n')
    put('etc/polkit-1/rules.d/60-polaris-power.rules', '''polkit.addRule(function(action, subject) {
    if (subject.user == "steamos" && subject.local && subject.active &&
        ["org.freedesktop.login1.power-off", "org.freedesktop.login1.reboot",
         "org.freedesktop.login1.suspend"].indexOf(action.id) >= 0) {
        return polkit.Result.YES;
    }
});
''')
    shutil.copy2(project / 'board/polaris-firstboot', root / 'usr/local/libexec/polaris-firstboot')
    (root / 'usr/local/libexec/polaris-firstboot').chmod(0o755)
    put('etc/systemd/system/polaris-firstboot.service', '''[Unit]
Description=Expand the public SteamOS userdata filesystem
After=local-fs.target
Before=display-manager.service
ConditionKernelCommandLine=polaris.root=userdata
ConditionPathExists=!/var/lib/polaris/userdata-expanded
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/polaris-firstboot
TimeoutStartSec=10min
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
''')
    wants = root / 'etc/systemd/system/multi-user.target.wants/polaris-firstboot.service'
    if wants.is_symlink():
        wants.unlink()
    wants.symlink_to('../polaris-firstboot.service')
    put('etc/systemd/system/display-manager.service.d/60-polaris-firstboot.conf',
        '[Unit]\nRequires=polaris-firstboot.service\nAfter=polaris-firstboot.service\n')
    for unit in ('polaris-maintenance.service', 'sshd.service', 'sshd.socket',
                 'systemd-networkd-wait-online.service', 'NetworkManager-wait-online.service'):
        mask(unit)
    # UI can launch before the network is available. Keep NTP for login/TLS.
    timesync = root / 'etc/systemd/system/sysinit.target.wants/systemd-timesyncd.service'
    if not timesync.exists() and not timesync.is_symlink():
        timesync.symlink_to('/usr/lib/systemd/system/systemd-timesyncd.service')
    subprocess.run(['chown', '-R', '1000:1000', str(root / 'home/steamos')], check=True)
    (root / 'home/steamos').chmod(0o755)
    subprocess.run(['sync', '-f', str(root)], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('project', type=Path)
    parser.add_argument('overlay', type=Path)
    parser.add_argument('uuid')
    args = parser.parse_args()
    prepare(args.root, args.project, args.overlay, args.uuid)
