#!/usr/bin/env python3
"""Capture the local polaris source changes against its original kernel archive."""
import difflib
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import tarfile

PROJECT = Path(__file__).resolve().parents[1]
WORK = Path(os.environ.get('MIX2S_WORK', str(Path.home()/'mix2s-steamos-work')))
ARCHIVE = Path(os.environ.get('MIX2S_KERNEL_ARCHIVE', str(PROJECT/'downloads/linux-7.2.8.tar.xz')))
SOURCE = WORK/'kernel-7.2.8'
OUTPUT = PROJECT/'kernel/polaris-7.2.8.patch'

if __name__ == '__main__':
    changed = []
    seen = set()
    patch = []
    with ARCHIVE.open('rb') as stream:
        archive_hash = hashlib.file_digest(stream, 'sha256').hexdigest()
    with tarfile.open(ARCHIVE, mode='r|xz') as archive:
        for member in archive:
            parts = PurePosixPath(member.name).parts
            if not member.isfile() or not parts or parts[0] != 'linux-7.2.8':
                continue
            relative = PurePosixPath(*parts[1:])
            if '..' in relative.parts or relative.is_absolute():
                raise ValueError('Invalid archive member')
            if relative.suffix not in ('.c', '.h', '.dts', '.dtsi', '.S') and relative.name not in ('Makefile', 'Kconfig'):
                continue
            current = SOURCE / str(relative)
            if not current.is_file() or current.is_symlink():
                continue
            seen.add(str(relative))
            original = archive.extractfile(member).read()
            modified = current.read_bytes()
            if original == modified:
                continue
            patch.extend(difflib.unified_diff(original.decode().splitlines(True), modified.decode().splitlines(True),
                                             fromfile='a/'+str(relative), tofile='b/'+str(relative)))
            changed.append(str(relative))
    for name in ('sound/soc/codecs/tas2559.c', 'sound/soc/codecs/tas2559.h'):
        if name not in seen:
            data = (SOURCE/name).read_text()
            patch.extend(difflib.unified_diff([], data.splitlines(True), fromfile='/dev/null', tofile='b/'+name))
            changed.append(name)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    if 'arch/arm64/boot/dts/qcom/sdm845-xiaomi-polaris.dts' not in changed or len(changed) < 8:
        raise ValueError('Expected polaris source changes were not found; archive/source mismatch')
    OUTPUT.write_text(''.join(patch))
    (PROJECT/'config/kernel-polaris.config').write_bytes((SOURCE/'.config').read_bytes())
    sources_path = PROJECT/'config/sources.json'
    sources = json.loads(sources_path.read_text())
    if sources['kernel'].get('tag', '').startswith('sdm845-7.3'):
        sources['sdm845_reference'] = sources['kernel']
    sources['kernel'] = {
        'version': '7.2.8', 'url': 'https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.2.8.tar.xz',
        'archive_sha256': archive_hash, 'patch': 'kernel/polaris-7.2.8.patch',
        'patch_sha256': hashlib.sha256(OUTPUT.read_bytes()).hexdigest(),
        'config': 'config/kernel-polaris.config',
        'config_sha256': hashlib.sha256((SOURCE/'.config').read_bytes()).hexdigest(),
        'provenance': 'Local MIX 2S ChromeOS kernel, including its panel, IOMMU, audio and orientation changes; SteamOS configuration added in an independent snapshot.'}
    sources_path.write_text(json.dumps(sources, indent=2, ensure_ascii=False)+'\n')
    report = {'archive_sha256': archive_hash, 'changed_files': changed, 'patch_size': OUTPUT.stat().st_size}
    (PROJECT/'reports/kernel-source-export.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report, indent=2))
