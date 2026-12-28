#!/usr/bin/env python3
"""Compose a small local ARM64 smoke-test chroot from the official image."""
import json
import os
from pathlib import Path, PurePosixPath
import shutil
from elftools.elf.elffile import ELFFile

WORK = Path(os.environ.get('MIX2S_WORK', str(Path.home()/'mix2s-steamos-work')))
SOURCE = WORK / 'steamframe-rootfs'
DEST = WORK / 'arm-smoke'
COPIED = set()


def guest_path(path):
    path = PurePosixPath(os.path.normpath('/' + str(path).lstrip('/')))
    for _ in range(40):
        current = SOURCE
        parts = path.parts[1:]
        for index, part in enumerate(parts):
            current /= part
            if current.is_symlink():
                link = os.readlink(current)
                prefix = PurePosixPath('/') if link.startswith('/') else PurePosixPath('/', *parts[:index])
                path = PurePosixPath(os.path.normpath(str(prefix / link / PurePosixPath(*parts[index + 1:]))))
                break
        else:
            return path
    raise ValueError('Guest symlink loop')


def install(path):
    requested = PurePosixPath(path)
    path = guest_path(path)
    name = str(path)
    alias = DEST / str(requested).lstrip('/')
    actual_target = DEST / name.lstrip('/')
    if requested != path and not alias.exists() and not alias.is_symlink():
        alias.parent.mkdir(parents=True, exist_ok=True)
        alias.symlink_to(os.path.relpath(actual_target, alias.parent))
    if name in COPIED:
        return
    source = SOURCE / name.lstrip('/')
    target = DEST / name.lstrip('/')
    if not source.is_file():
        raise FileNotFoundError(source)
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)
    COPIED.add(name)
    with source.open('rb') as stream:
        if stream.read(4) != b'\x7fELF':
            return
        stream.seek(0)
        elf = ELFFile(stream)
        if elf['e_machine'] != 'EM_AARCH64':
            raise ValueError(f'Non-native ELF in ARM smoke root: {name}')
        dependencies = []
        for segment in elf.iter_segments():
            if segment['p_type'] == 'PT_INTERP':
                dependencies.append(segment.get_interp_name())
            if segment['p_type'] == 'PT_DYNAMIC':
                for tag in segment.iter_tags():
                    if tag.entry.d_tag == 'DT_NEEDED':
                        dependencies.append(tag.needed)
    for dependency in dependencies:
        if dependency.startswith('/'):
            install(dependency)
            continue
        for directory in ('/usr/lib', '/lib', '/usr/lib/fex-emu'):
            candidate = PurePosixPath(directory) / dependency
            actual = guest_path(candidate)
            if (SOURCE / str(actual).lstrip('/')).is_file():
                install(candidate)
                # The loader needs the SONAME alias as well as its real file.
                alias = DEST / str(candidate).lstrip('/')
                actual_target = DEST / str(actual).lstrip('/')
                if alias != actual_target and not alias.exists() and not alias.is_symlink():
                    alias.parent.mkdir(parents=True, exist_ok=True)
                    alias.symlink_to(os.path.relpath(actual_target, alias.parent))
                break
        else:
            raise FileNotFoundError(f'{name} needs {dependency}')


if __name__ == '__main__':
    DEST.mkdir(parents=True, exist_ok=True)
    for alias, target in (('lib', 'usr/lib'), ('bin', 'usr/bin'), ('sbin', 'usr/bin')):
        path = DEST / alias
        if not path.exists() and not path.is_symlink():
            path.symlink_to(target)
    for directory in ('dev', 'proc', 'sys', 'tmp', 'run', 'etc'):
        (DEST / directory).mkdir(exist_ok=True)
    (DEST / 'tmp').chmod(0o1777)
    for program in ('/usr/bin/true', '/usr/bin/bash', '/usr/bin/vulkaninfo', '/usr/bin/gamescope'):
        install(program)
    # vulkaninfo uses dlopen, so this is not represented by a DT_NEEDED entry.
    install('/usr/lib/libvulkan.so.1')
    candidates = list((SOURCE / 'usr/share/vulkan/icd.d').glob('*freedreno*.json'))
    if len(candidates) != 1:
        raise ValueError('Expected exactly one freedreno Vulkan ICD')
    icd = candidates[0]
    install('/' + icd.relative_to(SOURCE).as_posix())
    driver = json.loads(icd.read_text())['ICD']['library_path']
    install(driver if driver.startswith('/') else '/usr/lib/' + driver)
    (DEST / 'etc/ld.so.conf').write_text('/usr/lib\n')
    (DEST / 'etc/polaris-smoke-icd').write_text('/' + icd.relative_to(SOURCE).as_posix() + '\n')
    (DEST / 'manifest.json').write_text(json.dumps(sorted(COPIED), indent=2) + '\n')
    print(f'ARM smoke root: {len(COPIED)} files, {sum(p.stat().st_size for p in DEST.rglob("*") if p.is_file()) / 2**20:.1f} MiB')
