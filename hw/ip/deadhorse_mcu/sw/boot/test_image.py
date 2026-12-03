"""Independent format and failure checks; these do not execute boot firmware."""
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import image


def reference_crc(data):
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xEDB88320 if crc & 1 else 0)
    return crc ^ 0xFFFFFFFF


def with_header_word(blob, index, value):
    result = bytearray(blob)
    struct.pack_into("<I", result, 4 * index, value)
    struct.pack_into("<I", result, 52, 0)
    struct.pack_into("<I", result, 52, reference_crc(result[:64]))
    return bytes(result)


class ImageTests(unittest.TestCase):
    def setUp(self):
        self.blob = image.pack_image(b"\x01\x02\x03", b"\x04\x05",
                                     0x20000000, 8, 8, 0x40000)

    def test_reference_crc_vector(self):
        self.assertEqual(reference_crc(b"123456789"), 0xCBF43926)
        self.assertEqual(image.crc32(b"123456789"), 0xCBF43926)

    def test_layout_and_independent_crc(self):
        words = struct.unpack_from("<16I", self.blob)
        self.assertEqual(words[:12], (0x314D4844, 1, 64, 0, 0x20000000,
                                     3, 8, 2, 8, 64, 68, 72))
        self.assertEqual(self.blob[64:], b"\x01\x02\x03\x00\x04\x05\x00\x00")
        self.assertEqual(words[12], reference_crc(self.blob[64:]))
        header = bytearray(self.blob[:64])
        header[52:56] = bytes(4)
        self.assertEqual(words[13], reference_crc(header))
        self.assertEqual(image.validate_image(self.blob)["image_length"], 72)
        self.assertEqual(image.validate_image(self.blob + b"\xff" * (0x10000 - 72))
                         ["entry"], 0x20000000)

    def test_corruption_and_truncation(self):
        for pos in (0, 52, 64, 70):
            damaged = bytearray(self.blob)
            damaged[pos] ^= 1
            with self.subTest(pos=pos), self.assertRaises(ValueError):
                image.validate_image(damaged)
        for length in (0, 63, 64, len(self.blob) - 1):
            with self.subTest(length=length), self.assertRaises(ValueError):
                image.validate_image(self.blob[:length])

    def test_reject_valid_crc_bad_metadata(self):
        for index, value in ((1, 2), (3, 1), (4, 0x20004000),
                             (5, 0x4001), (6, 0x4001), (7, 0x4001),
                             (8, 0x4001), (9, 68), (10, 64),
                             (11, 0x10001), (14, 1), (15, 1)):
            with self.subTest(index=index), self.assertRaises(ValueError):
                image.validate_image(with_header_word(self.blob, index, value))

    def test_padding_rejected_even_with_valid_crcs(self):
        blob = bytearray(self.blob)
        blob[67] = 1
        struct.pack_into("<I", blob, 48, reference_crc(blob[64:]))
        struct.pack_into("<I", blob, 52, 0)
        struct.pack_into("<I", blob, 52, reference_crc(blob[:64]))
        with self.assertRaises(ValueError):
            image.validate_image(blob)

    def test_pack_rejects_bad_bounds(self):
        for args in ((b"", b"", 0x20000000, 0, 0, 0x40000),
                     (b"\0" * 16385, b"", 0x20000000, 16385, 0, 0x40000),
                     (b"\0\0", b"", 0x20000001, 2, 0, 0x40000),
                     (b"\0\0", b"", 0x20000002, 2, 0, 0x40000),
                     (b"\0\0", b"", 0x20000000, 2, 0, 0x3FFFF)):
            with self.subTest(args=args), self.assertRaises(ValueError):
                image.pack_image(*args)

    def test_maximum_banks(self):
        blob = image.pack_image(bytes(16384), bytes(16384), 0x20003FFE,
                                16384, 16384, 0x40000)
        self.assertEqual(image.validate_image(blob)["image_length"], 32832)

    def test_cli_pack_and_inspect(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "i.bin").write_bytes(b"\x01\x00")
            (root / "d.bin").write_bytes(b"\x22")
            tool = str(Path(image.__file__).resolve())
            command = [sys.executable, tool, "pack", "--imem", str(root / "i.bin"),
                       "--dmem", str(root / "d.bin"), "--entry", "0x20000000",
                       "--imem-size", "2", "--dmem-size", "4", "--flash-capacity",
                       "0x40000", "--output", str(root / "out.bin")]
            subprocess.run(command, check=True, capture_output=True)
            result = subprocess.run([sys.executable, tool, "inspect", str(root / "out.bin")],
                                    check=True, capture_output=True, text=True)
            self.assertIn("entry=0x20000000", result.stdout)
            command[command.index("0x40000")] = "0x3ffff"
            self.assertNotEqual(subprocess.run(command, capture_output=True).returncode, 0)


if __name__ == "__main__":
    unittest.main()
