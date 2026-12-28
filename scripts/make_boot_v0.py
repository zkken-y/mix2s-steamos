#!/usr/bin/env python3
"""Pack the legacy Android boot header used by this unlocked polaris device."""
import argparse
import hashlib
from pathlib import Path
import struct


def make_image(kernel, ramdisk, cmdline):
    command = cmdline.encode('ascii')
    if len(command) > 1535:
        raise ValueError('Command line too long for boot header v0')
    page = 4096
    kernel_address = 0x8000
    ramdisk_address = 0x1000000
    if kernel_address + len(kernel) > ramdisk_address:
        ramdisk_address = 0x4000000
    if kernel_address + len(kernel) > ramdisk_address:
        raise ValueError('Kernel overlaps the ramdisk load address')
    header = bytearray(page)
    struct.pack_into('<8s10I', header, 0, b'ANDROID!', len(kernel), kernel_address,
                     len(ramdisk), ramdisk_address, 0, 0, 0x100, page, 0, 0)
    header[64:64 + min(len(command), 512)] = command[:512]
    header[608:608 + max(0, len(command) - 512)] = command[512:]
    # Legacy boot ID, matching Android's v0 format; it is not a signature.
    digest = hashlib.sha1()
    for data in (kernel, ramdisk, b''):
        digest.update(data)
        digest.update(struct.pack('<I', len(data)))
    header[576:596] = digest.digest()
    result = bytes(header)
    for data in (kernel, ramdisk):
        result += data + bytes((-len(data)) % page)
    if len(result) >= 64 * 1024 * 1024:
        raise ValueError('Boot image exceeds polaris boot partition')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--kernel', type=Path, required=True)
    parser.add_argument('--ramdisk', type=Path, required=True)
    parser.add_argument('--cmdline', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    args.output.write_bytes(make_image(args.kernel.read_bytes(), args.ramdisk.read_bytes(), args.cmdline))
