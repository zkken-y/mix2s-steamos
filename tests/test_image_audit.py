import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest
import uuid
import zlib

spec = importlib.util.spec_from_file_location('inspect_image', Path(__file__).resolve().parents[1] / 'scripts/inspect_image.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def image(path, first=64, last=127):
    sectors = 2048
    entries = bytearray(128 * 4)
    entries[:16] = uuid.UUID('0fc63daf-8483-4772-8e79-3d69d8477de4').bytes_le
    entries[16:32] = uuid.UUID('43fe6bf2-20e3-4fb1-802a-73297f142151').bytes_le
    struct.pack_into('<QQQ', entries, 32, first, last, 0)
    name = 'rootfs-A'.encode('utf-16-le')
    entries[56:56 + len(name)] = name
    header = bytearray(512)
    header[:8] = b'EFI PART'
    struct.pack_into('<III', header, 8, 0x10000, 92, 0)
    struct.pack_into('<QQQQ', header, 24, 1, sectors - 1, 34, sectors - 34)
    struct.pack_into('<QIII', header, 72, 2, 4, 128, zlib.crc32(entries))
    struct.pack_into('<I', header, 16, zlib.crc32(header[:92]))
    with path.open('wb') as target:
        target.truncate(sectors * 512)
        target.seek(512)
        target.write(header)
        target.write(entries)


class ImageAuditTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / 'disk.img'

    def tearDown(self):
        self.tmp.cleanup()

    def test_valid_partition_offsets(self):
        image(self.path)
        parts = module.read_gpt(self.path)['partitions']
        self.assertEqual([(p['name'], p['offset'], p['size']) for p in parts], [('rootfs-A', 32768, 32768)])

    def test_corrupted_header_rejected(self):
        image(self.path)
        with self.path.open('r+b') as target:
            target.seek(512 + 24)
            target.write(b'\x03')
        with self.assertRaisesRegex(ValueError, 'CRC mismatch'):
            module.read_gpt(self.path)

    def test_corrupted_array_rejected(self):
        image(self.path)
        with self.path.open('r+b') as target:
            target.seek(1024 + 56)
            target.write(b'x')
        with self.assertRaisesRegex(ValueError, 'partition-array CRC'):
            module.read_gpt(self.path)

    def test_partition_outside_usable_bounds_rejected(self):
        image(self.path, last=2040)
        with self.assertRaisesRegex(ValueError, 'outside image/usable bounds'):
            module.read_gpt(self.path)

    def test_truncated_image_rejected(self):
        image(self.path)
        with self.path.open('r+b') as target:
            target.truncate(4096)
        with self.assertRaisesRegex(ValueError, 'Truncated'):
            module.read_gpt(self.path)


if __name__ == '__main__':
    unittest.main()
