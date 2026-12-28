#!/usr/bin/env python3
"""Read partition metadata and recovery backups through an existing root ADB shell."""
import argparse
import datetime
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import zlib

PARTITIONS = ('boot', 'recovery', 'dtbo', 'vbmeta', 'persist', 'persistbak',
              'misc', 'modemst1', 'modemst2', 'fsg', 'fsc', 'modem', 'dsp', 'bluetooth')


class Recovery:
    def __init__(self, adb):
        self.adb = str(adb)

    def run(self, *args):
        return subprocess.run([self.adb, *args], check=True, capture_output=True, timeout=60).stdout.decode('utf-8', 'replace').strip()

    def read(self, command, path, expected):
        if path.exists():
            raise ValueError(f'Refusing to overwrite existing backup: {path}')
        partial = path.with_suffix(path.suffix + '.partial')
        with partial.open('wb') as target:
            result = subprocess.run([self.adb, 'exec-out', command], stdout=target,
                                    stderr=subprocess.PIPE, timeout=300)
        if result.returncode or partial.stat().st_size != expected:
            raise ValueError(f'Backup read failed/size mismatch for {path.name}: {partial.stat().st_size} != {expected}')
        partial.replace(path)
        with path.open('rb') as source:
            digest = hashlib.file_digest(source, 'sha256').hexdigest()
        return {'file': path.name, 'size': expected, 'sha256': digest}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    project = Path(__file__).resolve().parents[1]
    parser.add_argument('--adb', type=Path, default=project / 'tools/platform-tools/adb.exe')
    parser.add_argument('--output', type=Path, default=project / 'reports/private/recovery-backup')
    parser.add_argument('--report', type=Path, default=project / 'reports/device-recovery.json')
    args = parser.parse_args()
    recovery = Recovery(args.adb)
    lines = [line for line in recovery.run('devices').splitlines()[1:] if line.strip()]
    if len(lines) != 1 or lines[0].split()[1] != 'recovery':
        raise ValueError('Exactly one device in recovery ADB mode is required')
    serial = lines[0].split()[0]
    if recovery.run('shell', 'getprop ro.product.device') != 'polaris':
        raise ValueError('Device is not polaris')
    if recovery.run('shell', 'id -u') != '0':
        raise ValueError('Root recovery shell required')
    if args.output.exists() and any(args.output.iterdir()):
        raise ValueError('Backup directory must be empty; use a new directory for another snapshot')
    args.output.mkdir(parents=True, exist_ok=True)
    metadata = {}
    for key, command in {
        'partition_links': 'ls -l /dev/block/bootdevice/by-name',
        'proc_partitions': 'cat /proc/partitions',
        'mounts': 'cat /proc/mounts',
        'memory': 'head -6 /proc/meminfo',
        'cpu_features': "grep -E 'Features|CPU architecture|CPU part' /proc/cpuinfo",
        'recovery_version': 'getprop ro.twrp.version',
    }.items():
        metadata[key] = recovery.run('shell', command).replace(serial, '[REDACTED]')
    (args.output / 'metadata.json').write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
    backups = []
    for name in PARTITIONS:
        block = f'/dev/block/bootdevice/by-name/{name}'
        size = int(recovery.run('shell', f'blockdev --getsize64 {block}'))
        if not 0 < size <= 256 * 1024 * 1024:
            raise ValueError(f'Unexpected backup size for {name}: {size}')
        backup = recovery.read(f'dd if={block} bs=1048576 2>/dev/null', args.output / f'{name}.img', size)
        remote_digest = recovery.run('shell', f'sha256sum {block}').split()[0]
        if not re.fullmatch('[a-f0-9]{64}', remote_digest) or remote_digest != backup['sha256']:
            raise ValueError(f'Remote/local checksum mismatch for {name}')
        backup['remote_sha256_match'] = True
        backup['partition'] = name
        backups.append(backup)
        # Save completed work even if a subsequent device query is interrupted.
        (args.output / 'backup-manifest.json').write_text(json.dumps(backups, indent=2) + '\n')
        print(f'Backed up {name}: {size} bytes; remote/local SHA-256 match', flush=True)
    disks = []
    for disk in ('sda', 'sdb', 'sdc', 'sdd', 'sde', 'sdf'):
        block = f'/dev/block/{disk}'
        sector = int(recovery.run('shell', f'cat /sys/block/{disk}/queue/logical_block_size'))
        size = int(recovery.run('shell', f'blockdev --getsize64 {block}'))
        if sector not in (512, 4096) or size % sector:
            raise ValueError('Unexpected UFS logical sector size')
        # Read a prefix first, then derive entry-array length from the GPT header.
        prefix = args.output / f'{disk}-prefix.bin'
        backups.append(recovery.read(f'dd if={block} bs={sector} count=2 2>/dev/null', prefix, sector * 2))
        data = prefix.read_bytes()
        header = data[sector:sector * 2]
        if header[:8] != b'EFI PART':
            raise ValueError(f'No GPT on {disk}')
        header_size, header_crc = struct.unpack_from('<II', header, 12)
        if not 92 <= header_size <= sector:
            raise ValueError('Invalid device GPT header size')
        test = bytearray(header[:header_size])
        struct.pack_into('<I', test, 16, 0)
        if zlib.crc32(test) != header_crc:
            raise ValueError('Device GPT header CRC mismatch')
        backup_lba = struct.unpack_from('<Q', header, 32)[0]
        entries_lba, count, entry_size, entries_crc = struct.unpack_from('<QIII', header, 72)
        if not 1 <= count <= 4096 or not 128 <= entry_size <= 4096:
            raise ValueError('Unexpected GPT array dimensions')
        array_sectors = (count * entry_size + sector - 1) // sector
        primary_sectors = entries_lba + array_sectors
        if primary_sectors * sector > 4 * 1024 * 1024 or backup_lba != size // sector - 1:
            raise ValueError('Unexpected device GPT layout')
        primary = args.output / f'{disk}-gpt-primary.bin'
        backups.append(recovery.read(f'dd if={block} bs={sector} count={primary_sectors} 2>/dev/null', primary, primary_sectors * sector))
        backup_header = args.output / f'{disk}-gpt-backup-header.bin'
        backups.append(recovery.read(f'dd if={block} bs={sector} skip={backup_lba} count=1 2>/dev/null', backup_header, sector))
        header_data = backup_header.read_bytes()
        if header_data[:8] != b'EFI PART':
            raise ValueError('Missing backup GPT header')
        start = struct.unpack_from('<Q', header_data, 72)[0]
        capture_sectors = backup_lba - start + 1
        if start < 2 or not array_sectors + 1 <= capture_sectors <= 1024:
            raise ValueError('Unexpected backup GPT entry-array address')
        backups.append(recovery.read(f'dd if={block} bs={sector} skip={start} count={capture_sectors} 2>/dev/null',
                                    args.output / f'{disk}-gpt-backup.bin', capture_sectors * sector))
        table = primary.read_bytes()[entries_lba * sector:entries_lba * sector + count * entry_size]
        if zlib.crc32(table) != entries_crc:
            raise ValueError('Device GPT entries CRC mismatch')
        parts = []
        for i in range(count):
            entry = table[i * entry_size:(i + 1) * entry_size]
            if entry[:16] == bytes(16):
                continue
            first, last = struct.unpack_from('<QQ', entry, 32)
            parts.append({'number': i + 1, 'name': entry[56:128].decode('utf-16-le').split('\0')[0],
                          'first_lba': first, 'last_lba': last, 'size': (last - first + 1) * sector})
        disks.append({'name': disk, 'size': size, 'sector_size': sector, 'primary_gpt_crc_valid': True,
                      'backup_lba': backup_lba, 'partitions': parts})
        print(f'Backed up {disk} GPT regions; primary CRCs valid', flush=True)
    (args.output / 'backup-manifest.json').write_text(json.dumps(backups, indent=2) + '\n')
    report = {'collected_at': datetime.datetime.now(datetime.timezone.utc).isoformat(),
              'device': 'polaris', 'serial': '[REDACTED]', 'recovery_version': metadata['recovery_version'],
              'memory': metadata['memory'], 'cpu_features': metadata['cpu_features'],
              'disks': disks, 'backed_up_partitions': [b['partition'] for b in backups if 'partition' in b],
              'limitations': ['Original system, vendor and userdata are not backed up.',
                              'Backup GPT bytes captured; their CRCs still need an independent check.',
                              'No block-device writes issued; recovery itself may have mounted data/cache writable.']}
    args.report.write_text(json.dumps(report, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
    print(f'Saved {args.report}', flush=True)


if __name__ == '__main__':
    main()
