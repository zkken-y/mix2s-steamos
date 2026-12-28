import importlib.util
import hashlib
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile


def load(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).parents[1] / 'scripts' / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


audit = load('audit_public_image').audit
package = load('package_first_install')
sparse_capacity = package.sparse_capacity


class PublicImageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name) / 'root'
        self.init = Path(self.temp.name) / 'init'
        for name in ('root', 'var/log', 'var/lib/bluetooth', 'etc/NetworkManager/system-connections',
                     'home/steamos/.local/share/Steam', 'etc/ssh'):
            (self.root / name).mkdir(parents=True)
        (self.root / 'etc/machine-id').write_text('')
        (self.root / 'etc/shadow').write_text('root:!:0:0:99999:7:::\nsteamos:!:0:0:99999:7:::\n')
        for base in (self.root, self.init / 'root-overlay'):
            path = base / 'etc/systemd/system/polaris-maintenance.service'
            path.parent.mkdir(parents=True)
            path.symlink_to('/dev/null')

    def tearDown(self):
        self.temp.cleanup()

    def test_clean_image(self):
        audit(self.root, self.init)

    def test_login_state_rejected(self):
        path = self.root / 'home/steamos/.local/share/Steam/config'
        path.mkdir()
        (path / 'loginusers.vdf').write_text('account state')
        with self.assertRaisesRegex(ValueError, 'Steam user state'):
            audit(self.root, self.init)

    def test_wifi_profile_rejected(self):
        (self.root / 'etc/NetworkManager/system-connections/saved.nmconnection').write_text('psk=example')
        with self.assertRaisesRegex(ValueError, 'private state'):
            audit(self.root, self.init)

    def test_shared_key_inside_binary_rejected(self):
        key = Path(self.temp.name) / 'key'
        key.write_bytes(b'EXAMPLE-PRIVATE-CREDENTIAL')
        path = self.init / 'binary'
        path.write_bytes(b'\0' * (1024 * 1024 - 5) + key.read_bytes() + b'\0')
        with self.assertRaisesRegex(ValueError, 'maintenance credential'):
            audit(self.root, self.init, key)

    def test_sparse_truncation_and_capacity(self):
        path = Path(self.temp.name) / 'sparse.img'
        data = struct.pack('<IHHHHIIII', 0xed26ff3a, 1, 0, 28, 12, 4096, 2, 2, 0)
        data += struct.pack('<HHII', 0xcac1, 0, 1, 4108) + bytes(4096)
        data += struct.pack('<HHII', 0xcac3, 0, 1, 12)
        path.write_bytes(data)
        self.assertEqual(sparse_capacity(path), 8192)
        path.write_bytes(data[:-1])
        with self.assertRaises(ValueError):
            sparse_capacity(path)

    def test_streaming_archive_preserves_payload_and_hash(self):
        source = Path(self.temp.name) / 'payload'
        data = b'public-image-payload\0' * 100000
        source.write_bytes(data)
        target = Path(self.temp.name) / 'package.zip'
        with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as archive:
            result = package.archive_file(archive, source, 'folder/payload')
        self.assertEqual(result, {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()})
        with zipfile.ZipFile(target) as archive:
            self.assertIsNone(archive.testzip())
            self.assertEqual(archive.read('folder/payload'), data)


if __name__ == '__main__':
    unittest.main()
