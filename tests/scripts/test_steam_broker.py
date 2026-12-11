"""The sandbox Steam stand-in (tools/SteamBroker/gen.py) is universal on macOS."""

import ctypes
import importlib.util
import os
import platform
import struct
import sys
import tempfile
import unittest

import helpers


GEN = os.path.join(helpers.ROOT, 'tools', 'SteamBroker', 'gen.py')
FAT_MAGIC = 0xCAFEBABE
CPU_X86_64 = 0x01000007
CPU_ARM64 = 0x0100000C


def load_gen():
    spec = importlib.util.spec_from_file_location('steam_broker_gen', GEN)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class MacDylibTests(unittest.TestCase):
    def test_the_dylib_has_x86_64_and_arm64_slices(self):
        data = load_gen().write_dylib(['SteamAPI_Init'])
        self.assertEqual(struct.unpack_from('>I', data, 0)[0], FAT_MAGIC)
        count = struct.unpack_from('>I', data, 4)[0]
        self.assertEqual(count, 2)
        slices = {}
        end = 0
        for i in range(count):
            cpu, _, offset, size, alignment = struct.unpack_from('>iIIII', data, 8 + 20 * i)
            self.assertEqual(offset % (1 << alignment), 0)
            self.assertEqual(struct.unpack_from('<I', data, offset)[0], 0xFEEDFACF)
            self.assertEqual(struct.unpack_from('<i', data, offset + 4)[0], cpu)
            self.assertEqual(len(data[offset : offset + size]), size)
            slices[cpu] = offset
            end = max(end, offset + size)
        self.assertEqual(set(slices), {CPU_X86_64, CPU_ARM64})
        self.assertEqual(len(data), end)

    @unittest.skipUnless(sys.platform == 'darwin' and platform.machine() == 'x86_64', 'the x86_64 slice loads on Intel macOS')
    def test_the_x86_64_slice_loads_and_calls_its_exports(self):
        data = load_gen().write_dylib(['SteamAPI_Init'])
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, 'libmoono_steam_api.dylib')
            with open(path, 'wb') as f:
                f.write(data)
            library = ctypes.CDLL(path)
            library.MoonoSteam_Count.restype = ctypes.c_int
            library.MoonoSteam_Slots.restype = ctypes.c_void_p
            library.SteamAPI_Init.restype = ctypes.c_bool
            self.assertEqual(library.MoonoSteam_Count(), 1)
            self.assertNotEqual(library.MoonoSteam_Slots(), 0)
            self.assertFalse(library.SteamAPI_Init())


if __name__ == '__main__':
    unittest.main()
