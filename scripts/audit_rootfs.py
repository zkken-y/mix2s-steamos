#!/usr/bin/env python3
"""Static inventory of a SteamOS root; do not run binaries or print repository URLs."""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
from elftools.elf.elffile import ELFFile
from elftools.common.exceptions import ELFError

KEYWORDS = ('steam', 'gamescope', 'fex', 'proton', 'mesa', 'vulkan', 'glibc', 'systemd', 'lepton', 'linux', 'firmware')


def inspect_elf(path):
    with path.open('rb') as source:
        if source.read(4) != b'\x7fELF':
            return None
        source.seek(0)
        elf = ELFFile(source)
        result = {'machine': elf['e_machine'], 'type': elf['e_type'], 'bits': elf.elfclass}
        needed = []
        for segment in elf.iter_segments():
            if segment['p_type'] == 'PT_INTERP':
                result['interpreter'] = segment.get_interp_name()
            if segment['p_type'] == 'PT_DYNAMIC':
                needed.extend(tag.needed for tag in segment.iter_tags() if tag.entry.d_tag == 'DT_NEEDED')
        if needed:
            result['needed'] = needed
        return result


def parse_desc(path):
    fields = {}
    active = None
    for line in path.read_text(errors='replace').splitlines():
        if line.startswith('%') and line.endswith('%'):
            active = line.strip('%')
            fields[active] = []
        elif line and active:
            fields[active].append(line)
    return {key.lower(): fields.get(key, []) for key in ('NAME', 'VERSION', 'ARCH', 'LICENSE')}


def inventory(root):
    root = root.resolve()
    if not (root / 'usr/lib/os-release').is_file() or not (root / 'usr/bin/bash').is_file():
        raise ValueError('Expected a mounted/extracted SteamOS root; required files are absent')
    counts = Counter()
    elf_counts = Counter()
    important = []
    errors = []
    packages = []
    units = []
    for directory, dirs, files in os.walk(root, followlinks=False):
        dirs[:] = [name for name in dirs if not (Path(directory) / name).is_symlink()]
        for name in files:
            path = Path(directory) / name
            relative = path.relative_to(root).as_posix()
            if path.is_symlink():
                counts['symlinks'] += 1
                continue
            if not path.is_file():
                continue
            counts['regular_files'] += 1
            if name == 'desc' and ('pacman/local/' in relative or 'pacmandb/' in relative):
                packages.append(parse_desc(path))
            if relative.startswith('usr/lib/systemd/system/') and name.endswith(('.service', '.mount', '.target', '.socket')):
                units.append(relative)
            try:
                elf = inspect_elf(path)
            except (OSError, ValueError, ELFError) as error:
                errors.append({'path': relative, 'error': type(error).__name__})
                continue
            if not elf:
                continue
            elf_counts[elf['machine']] += 1
            if elf['machine'] != 'EM_AARCH64' or any(word in relative.lower() for word in KEYWORDS) or relative in ('usr/bin/bash', 'usr/bin/true', 'usr/bin/env'):
                important.append(dict(path=relative, **elf))
    release = root / 'usr/lib/os-release'
    if not release.is_file():
        release = root / 'etc/os-release'
    # Only the standard public release fields; never dump mirrors or machine identity.
    os_release = {}
    if release.is_file() and release.resolve().is_relative_to(root):
        for line in release.read_text().splitlines():
            key, separator, value = line.partition('=')
            if separator and key in ('NAME', 'ID', 'ID_LIKE', 'VERSION', 'VERSION_ID', 'BUILD_ID', 'VARIANT_ID', 'VERSION_CODENAME'):
                os_release[key] = value.strip('"')
    return {'os_release': os_release, 'counts': dict(counts), 'elf_machines': dict(elf_counts),
            'packages': packages, 'selected_elfs': important, 'systemd_units': sorted(units),
            'errors': errors, 'limitations': ['ELF machine type and dependencies do not prove minimum CPU ISA compatibility.',
                                             'Static inventory does not prove runtime, GPU or Steam client compatibility.']}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    report = inventory(args.root)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + '\n')
    print(json.dumps({key: report[key] for key in ('os_release', 'counts', 'elf_machines', 'errors')}, indent=2))
    print(f'Packages: {len(report["packages"])}; selected ELF files: {len(report["selected_elfs"])}')
