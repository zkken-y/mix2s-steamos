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
import zipfile


def sha256(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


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
    if package.exists():
        raise ValueError('Package staging directory already exists; preserve the previous output')
    package.mkdir()
    for path in (project / 'installer').iterdir():
        if path.is_file():
            shutil.copy2(path, package / path.name)
    for name in ('boot.img', 'userdata.img'):
        try:
            os.link(built / name, package / name)
        except OSError:
            shutil.copy2(built / name, package / name)
    tools = package / 'platform-tools'
    tools.mkdir()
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
    for path in sorted(package.rglob('*')):
        if path.is_file():
            files.append({'path': path.relative_to(package).as_posix(),
                          'size': path.stat().st_size, 'sha256': sha256(path)})
    manifest = dict(schema=1, device='polaris', layout='userdata-root',
                    stage='preview-first-install-hardware-validation-pending',
                    built_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                    expanded_bytes=expanded_bytes, files=[entry for entry in files
                    if entry['path'] in ('boot.img', 'userdata.img') or entry['path'].startswith('platform-tools/')])
    (package / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    files.append(dict(path='manifest.json', sha256=sha256(package / 'manifest.json')))
    (package / 'SHA256SUMS').write_text(''.join(f"{entry['sha256']}  {entry['path']}\n" for entry in files))
    output = built / (package.name + '.zip')
    partial = output.with_suffix('.zip.partial')
    with zipfile.ZipFile(partial, 'x', zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as archive:
        for path in sorted(package.rglob('*')):
            if path.is_file():
                archive.write(path, package.name + '/' + path.relative_to(package).as_posix())
    partial.replace(output)
    digest = sha256(output)
    output.with_suffix('.zip.sha256').write_text(digest + '  ' + output.name + '\n')
    print(json.dumps(dict(file=str(output), bytes=output.stat().st_size, sha256=digest), indent=2))


if __name__ == '__main__':
    main()
