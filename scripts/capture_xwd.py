#!/usr/bin/env python3
"""Convert a local XWD capture to a small PNG using only the standard library."""
import argparse
from pathlib import Path
import struct
import zlib


def convert(source, destination, scale=3):
    data = source.read_bytes()
    header = struct.unpack('>25I', data[:100])
    (header_size, version, pixmap_format, depth, width, height, xoffset,
     byte_order, unit, bit_order, pad, bits_per_pixel, stride, visual,
     red_mask, green_mask, blue_mask, bits_per_rgb, entries, colors,
     window_width, window_height, window_x, window_y, border) = header
    if version != 7 or pixmap_format != 2 or bits_per_pixel not in (24, 32):
        raise ValueError('Unsupported XWD pixel format')
    pixels = data[header_size + colors * 12:]
    if len(pixels) < stride * height:
        raise ValueError('Truncated XWD')
    width_out, height_out = (width + scale - 1) // scale, (height + scale - 1) // scale
    rows = bytearray()
    masks = []
    for mask in (red_mask, green_mask, blue_mask):
        shift = (mask & -mask).bit_length() - 1
        masks.append((mask, shift, mask >> shift))
    for y in range(0, height, scale):
        rows.append(0)
        for x in range(0, width, scale):
            start = y * stride + x * (bits_per_pixel // 8)
            value = int.from_bytes(pixels[start:start + bits_per_pixel // 8], 'little' if byte_order == 0 else 'big')
            for mask, shift, maximum in masks:
                rows.append(((value & mask) >> shift) * 255 // maximum)
    def chunk(name, value):
        return struct.pack('>I', len(value)) + name + value + struct.pack('>I', zlib.crc32(name + value))
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width_out, height_out, 8, 2, 0, 0, 0))
    png += chunk(b'IDAT', zlib.compress(rows, 6)) + chunk(b'IEND', b'')
    destination.write_bytes(png)
    print(f'Captured {width}x{height}, preview {width_out}x{height_out}, {len(png)} bytes')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('destination', type=Path)
    args = parser.parse_args()
    convert(args.source, args.destination)
