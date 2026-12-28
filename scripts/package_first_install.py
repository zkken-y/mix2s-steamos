#!/usr/bin/env python3
"""Assemble a local first-install archive with a manifest and no device records."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tarfile
import uuid
import zipfile


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        while block := stream.read(4 * 1024 * 1024):
            digest.update(block)
    return digest.hexdigest()


def archive_file(archive, path, name):
    digest = hashlib.sha256()
    count = 0
    with path.open('rb') as source, archive.open(name, 'w', force_zip64=True) as target:
        while block := source.read(1024 * 1024):
            target.write(block)
            digest.update(block)
            count += len(block)
    return {'size': count, 'sha256': digest.hexdigest()}


def sparse_capacity(path):
    size = path.stat().st_size
    with path.open('rb') as stream:
        header = struct.unpack('<IHHHHIIII', stream.read(28))
        magic, major, minor, file_header, chunk_header, block, blocks, chunks, checksum = header
        if magic != 0xed26ff3a or major != 1 or file_header < 28 or chunk_header < 12 or block != 4096:
            raise ValueError('Invalid Android sparse header')
        stream.seek(file_header)
        expanded = 0
        for _ in range(chunks):
            raw = stream.read(chunk_header)
            if len(raw) != chunk_header:
                raise ValueError('Truncated sparse chunk header')
            kind, reserved, count, total = struct.unpack_from('<HHII', raw)
            payload = total - chunk_header
            expected = {0xcac1: count * block, 0xcac2: 4, 0xcac3: 0, 0xcac4: 4}.get(kind)
            if expected is None or payload != expected or (kind == 0xcac4 and count):
                raise ValueError('Invalid sparse chunk size/type')
            expanded += count
            stream.seek(payload, 1)
            if stream.tell() > size:
                raise ValueError('Truncated sparse payload')
        if expanded != blocks or stream.tell() != size:
            raise ValueError('Sparse image capacity or file length mismatch')
    return blocks * block


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--reuse-stage', action='store_true', help='Reuse an interrupted, manifested staging directory')
    args = parser.parse_args()
    project = args.project
    built = project / 'build/first-install'
    expanded_bytes = sparse_capacity(built / 'userdata.img')
    boot = (built / 'boot.img').read_bytes()
    cmdline = boot[64:576].split(b'\0', 1)[0] + boot[608:1632].split(b'\0', 1)[0]
    if boot[:8] != b'ANDROID!' or len(boot) >= 64 * 1024 * 1024 or \
       b'polaris.root=userdata' not in cmdline or b'polaris.public=1' not in cmdline:
        raise ValueError('Expected the public userdata-root boot image')
    name = 'mix2s-steamos-first-install-preview'
    package = built / name
    previous = {}
    output = built / (package.name + '.zip')
    if output.exists():
        raise ValueError('Final archive already exists; preserve the previous output')
    if package.exists() and not args.reuse_stage:
        raise ValueError('Package staging directory already exists; preserve the previous output')
    if args.reuse_stage:
        prior = json.loads((package / 'manifest.json').read_text())
        if prior['device'] != 'polaris' or prior['layout'] != 'userdata-root':
            raise ValueError('Unexpected staged manifest')
        previous = {entry['path']: entry for entry in prior['files']}
        allowed = {'boot.img', 'userdata.img', 'source.tar.gz', 'manifest.json', 'SHA256SUMS'}
        allowed.update(path.name for path in (project / 'installer').iterdir() if path.is_file())
        for path in package.iterdir():
            if path.is_symlink() or (path.name not in allowed and path.name != 'platform-tools'):
                raise ValueError('Unexpected content in interrupted staging directory')
        tools_allowed = {'fastboot.exe', 'adb.exe', 'AdbWinApi.dll', 'AdbWinUsbApi.dll', 'NOTICE.txt', 'source.properties'}
        for path in (package / 'platform-tools').iterdir():
            if path.is_symlink() or not path.is_file() or path.name not in tools_allowed:
                raise ValueError('Unexpected staged tool')
    package.mkdir(exist_ok=args.reuse_stage)
    for path in (project / 'installer').iterdir():
        if path.is_file():
            shutil.copy2(path, package / path.name)
    for name in ('boot.img', 'userdata.img'):
        if (package / name).exists():
            if not args.reuse_stage or name not in previous:
                raise ValueError('Unexpected existing payload')
            continue
        try:
            os.link(built / name, package / name)
        except OSError:
            shutil.copy2(built / name, package / name)
    tools = package / 'platform-tools'
    tools.mkdir(exist_ok=args.reuse_stage)
    for name in ('fastboot.exe', 'adb.exe', 'AdbWinApi.dll', 'AdbWinUsbApi.dll',
                 'NOTICE.txt', 'source.properties'):
        shutil.copy2(project / 'tools/platform-tools' / name, tools / name)
    # Only tracked source paths, never reports, ignored files or .git history.
    tracked = subprocess.check_output(['git', '-C', str(project), 'ls-files', '-z']).split(b'\0')
    with tarfile.open(package / 'source.tar.gz', 'w:gz') as archive:
        for name in tracked:
            if name:
                relative = Path(name.decode())
                if relative.parts[0] in ('reports', 'build', 'downloads', 'tools', 'vendor'):
                    raise ValueError('Private artifact accidentally tracked')
                archive.add(project / relative, arcname='mix2s-steamos/' + relative.as_posix(), recursive=False)
    files = []
    partial = output.with_suffix('.zip.' + uuid.uuid4().hex[:8] + '.partial')
    with partial.open('xb', buffering=1024 * 1024) as target, \
         zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED, compresslevel=3, allowZip64=True) as archive:
        for path in sorted(package.rglob('*')):
            if not path.is_file() or path.name in ('manifest.json', 'SHA256SUMS'):
                continue
            relative = path.relative_to(package).as_posix()
            print('Archiving ' + relative, flush=True)
            entry = {'path': relative, **archive_file(archive, path, package.name + '/' + relative)}
            if relative in ('boot.img', 'userdata.img') and relative in previous and \
               (entry['sha256'] != previous[relative]['sha256'] or entry['size'] != previous[relative]['size']):
                raise ValueError('Staged payload changed since the interrupted build')
            files.append(entry)
        manifest = dict(schema=1, device='polaris', layout='userdata-root',
                        stage='preview-first-install-hardware-validation-pending',
                        built_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                        expanded_bytes=expanded_bytes, files=[entry for entry in files
                        if entry['path'] in ('boot.img', 'userdata.img') or entry['path'].startswith('platform-tools/')])
        (package / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
        files.append(dict(path='manifest.json', **archive_file(archive, package / 'manifest.json', package.name + '/manifest.json')))
        (package / 'SHA256SUMS').write_text(''.join(f"{entry['sha256']}  {entry['path']}\n" for entry in files))
        archive_file(archive, package / 'SHA256SUMS', package.name + '/SHA256SUMS')
    partial.replace(output)
    digest = sha256(output)
    output.with_suffix('.zip.sha256').write_text(digest + '  ' + output.name + '\n')
    print(json.dumps(dict(file=str(output), bytes=output.stat().st_size, sha256=digest), indent=2))


if __name__ == '__main__':
    main()
