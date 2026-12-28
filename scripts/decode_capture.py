#!/usr/bin/env python3
import argparse
import base64
import gzip
from pathlib import Path
import struct
import zlib


def decode(source, destination):
    if source.suffix == '.gz':
        data = gzip.decompress(source.read_bytes())
    else:
        lines = source.read_text(encoding='utf-8-sig').splitlines()
        first = lines.index('IMAGE_BEGIN')
        last = lines.index('IMAGE_END', first)
        data = gzip.decompress(base64.b64decode(''.join(lines[first + 1:last])))
    magic, dimensions, maximum, pixels = data.split(b'\n', 3)
    width, height = map(int, dimensions.split())
    if magic != b'P6' or maximum != b'255' or len(pixels) != width * height * 3:
        raise ValueError('Unexpected PPM capture')
    rotated = bytearray(len(pixels))
    for y in range(height):
        for x in range(width):
            a, b = (y * width + x) * 3, ((width - 1 - x) * height + y) * 3
            rotated[b:b + 3] = pixels[a:a + 3]
    width, height = height, width
    rows = b''.join(b'\0' + rotated[y * width * 3:(y + 1) * width * 3] for y in range(height))
    def chunk(name, content):
        return struct.pack('>I', len(content)) + name + content + struct.pack('>I', zlib.crc32(name + content))
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
    destination.write_bytes(png + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))
    print(f'Saved landscape capture: {width}x{height}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    parser.add_argument('destination', type=Path)
    args = parser.parse_args()
    decode(args.source, args.destination)
