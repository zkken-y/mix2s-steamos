import importlib.util
from pathlib import Path
import struct
import unittest

spec=importlib.util.spec_from_file_location('boot',Path(__file__).parents[1]/'scripts/make_boot_v0.py')
boot=importlib.util.module_from_spec(spec)
spec.loader.exec_module(boot)


class BootLayoutTests(unittest.TestCase):
    def check_layout(self,size):
        image=boot.make_image(b'K'*size,b'RAMDISK','polaris.stage=system')
        magic,kernel_size,kernel_address,ramdisk_size,ramdisk_address=struct.unpack_from('<8s4I',image)
        self.assertEqual(magic,b'ANDROID!')
        self.assertLessEqual(kernel_address+kernel_size,ramdisk_address)
        offset=4096+((kernel_size+4095)//4096)*4096
        self.assertEqual(image[offset:offset+ramdisk_size],b'RAMDISK')
        return ramdisk_address

    def test_original_load_region_is_preserved_when_it_fits(self):
        self.assertEqual(self.check_layout(0x1000000-0x8000),0x1000000)

    def test_larger_kernel_gets_a_separate_load_region(self):
        self.assertGreater(self.check_layout(0x1000000-0x8000+1),0x1000000)


if __name__=='__main__':
    unittest.main()
