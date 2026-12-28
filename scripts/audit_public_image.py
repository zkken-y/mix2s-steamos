#!/usr/bin/env python3
"""Fail a public build if reusable identity, account or maintenance state exists."""
import argparse
from pathlib import Path


def audit(root, initramfs, private_key=None):
    problems = []
    steam = root / 'home/steamos/.local/share/Steam'
    for name in ('config', 'userdata', 'logs', 'appcache', 'depotcache', 'htmlcache'):
        if (steam / name).exists():
            problems.append('Steam user state: ' + name)
    if list(steam.glob('ssfn*')):
        problems.append('Steam authentication file')
    for name in ('root', 'var/log', 'var/lib/bluetooth', 'etc/NetworkManager/system-connections'):
        if any((root / name).iterdir()):
            problems.append('Nonempty private state: ' + name)
    for name in ('etc/polaris-maintenance-key', 'var/lib/NetworkManager/secret_key',
                 'var/lib/systemd/random-seed', 'var/lib/polaris/bluetooth-address',
                 'home.root-backup'):
        if (root / name).exists():
            problems.append('Private state: ' + name)
    if (root / 'etc/machine-id').read_text().strip():
        problems.append('Preassigned machine identity')
    if list((root / 'etc/ssh').glob('ssh_host_*_key')):
        problems.append('SSH host private key')
    for line in (root / 'etc/shadow').read_text().splitlines():
        fields = line.split(':')
        if fields[0] in ('root', 'steamos') and fields[1] != '!':
            problems.append('Unlocked/reusable password: ' + fields[0])
    if (initramfs / 'armtest').exists():
        problems.append('Developer smoke-test payload included')
    for base in (root, initramfs):
        if (base / 'root-overlay/etc/polaris-maintenance-key').exists():
            problems.append('Initramfs maintenance credential')
    for base in (root, initramfs / 'root-overlay'):
        service = base / 'etc/systemd/system/polaris-maintenance.service'
        if not service.is_symlink() or str(service.readlink()) != '/dev/null':
            problems.append('Maintenance service is not disabled')
    # Scan all regular files, including binaries, without printing secret values.
    secret = private_key.read_bytes().strip() if private_key and private_key.exists() else b''
    scanned = 0
    for base in (root, initramfs):
        for path in base.rglob('*'):
            if path.is_symlink() or not path.is_file():
                continue
            scanned += 1
            if path.name.startswith('ssfn') or path.name == 'loginusers.vdf':
                problems.append('Authentication filename: ' + str(path.relative_to(base)))
            if secret:
                with path.open('rb') as stream:
                    tail = b''
                    while block := stream.read(1024 * 1024):
                        data = tail + block
                        if secret in data:
                            problems.append('Private maintenance credential in package')
                            break
                        tail = data[-len(secret):]
    if problems:
        raise ValueError('\n'.join(sorted(set(problems))))
    print(f'Public-image privacy audit passed ({scanned} regular files; no account state or shared maintenance key).')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--initramfs', type=Path, required=True)
    parser.add_argument('--private-key', type=Path)
    args = parser.parse_args()
    audit(args.root, args.initramfs, args.private_key)
