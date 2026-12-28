#!/usr/bin/env python3
"""Independently verify backup hashes and both GPT headers/arrays."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import zlib


def checked_header(data, sector):
    if data[:8] != b'EFI PART':
        raise ValueError('Bad GPT signature')
    size, expected = struct.unpack_from('<II', data, 12)
    if not 92 <= size <= sector:
        raise ValueError('Bad GPT header size')
    test = bytearray(data[:size])
    struct.pack_into('<I', test, 16, 0)
    if zlib.crc32(test) != expected:
        raise ValueError('GPT header CRC mismatch')
    return {'current': struct.unpack_from('<Q', data, 24)[0],
            'backup': struct.unpack_from('<Q', data, 32)[0],
            'guid': data[56:72], 'entries_lba': struct.unpack_from('<Q', data, 72)[0],
            'count': struct.unpack_from('<I', data, 80)[0],
            'entry_size': struct.unpack_from('<I', data, 84)[0],
            'entries_crc': struct.unpack_from('<I', data, 88)[0]}


def verify(directory, device_report):
    report = json.loads(device_report.read_text(encoding='utf-8-sig'))
    manifest = json.loads((directory / 'backup-manifest.json').read_text())
    for entry in manifest:
        path = directory / entry['file']
        if path.parent.resolve() != directory.resolve() or path.is_symlink():
            raise ValueError('Invalid backup path')
        if path.stat().st_size != entry['size']:
            raise ValueError(f'Size mismatch: {path.name}')
        with path.open('rb') as source:
            if hashlib.file_digest(source, 'sha256').hexdigest() != entry['sha256']:
                raise ValueError(f'Checksum mismatch: {path.name}')
    result = {'verified_files': len(manifest), 'gpt': []}
    for disk in report['disks']:
        name, sector = disk['name'], disk['sector_size']
        if name not in ('sda', 'sdb', 'sdc', 'sdd', 'sde', 'sdf'):
            raise ValueError('Unexpected disk name')
        primary = (directory / f'{name}-gpt-primary.bin').read_bytes()
        backup = (directory / f'{name}-gpt-backup.bin').read_bytes()
        a = checked_header(primary[sector:sector * 2], sector)
        b = checked_header(backup[-sector:], sector)
        if a['current'] != b['backup'] or a['backup'] != b['current'] or a['guid'] != b['guid']:
            raise ValueError('Primary/backup GPT identity mismatch')
        if (a['count'], a['entry_size'], a['entries_crc']) != (b['count'], b['entry_size'], b['entries_crc']):
            raise ValueError('Primary/backup GPT array dimensions mismatch')
        length = a['count'] * a['entry_size']
        table = primary[a['entries_lba'] * sector:a['entries_lba'] * sector + length]
        if len(table) != length or zlib.crc32(table) != a['entries_crc'] or table != backup[:length]:
            raise ValueError('Primary/backup partition arrays mismatch')
        result['gpt'].append({'disk': name, 'both_headers_crc_valid': True, 'both_arrays_match': True})
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    root = Path(__file__).resolve().parents[1]
    parser.add_argument('--directory', type=Path, default=root / 'reports/private/recovery-backup')
    parser.add_argument('--device-report', type=Path, default=root / 'reports/device-recovery.json')
    parser.add_argument('--output', type=Path, default=root / 'reports/backup-verification.json')
    args = parser.parse_args()
    result = verify(args.directory, args.device_report)
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))
