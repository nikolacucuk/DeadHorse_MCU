"""Build and validate the proposed integer-ASIC flash image, version 1.

This tool does not install firmware or implement the ROM boot sequence.
"""
# IMEM + DMEM -> bounded 64-KiB slot -> header/payload CRC + zero padding.
# This host packer mirrors the ROM layout checks; CRC detects corruption, not
# forgery, and the ROM remains responsible for slot fallback.
import argparse
import struct
from pathlib import Path
import zlib

MAGIC = 0x314D4844  # little-endian bytes: DHM1
VERSION = 1
HEADER_SIZE = 64
SLOT_SIZE = 0x10000
FLASH_MIN = 0x40000
IMEM_BASE = 0x20000000
BANK_SIZE = 0x4000
HEADER = struct.Struct("<16I")


def align4(value):
    return (value + 3) & ~3


def crc32(data):
    return zlib.crc32(data) & 0xFFFFFFFF


def validate_image(image):
    """Validate an image or a complete slot; return its decoded metadata."""
    # Check geometry before offsets/CRCs so malformed lengths cannot authorize
    # a read beyond the selected flash slot.
    if len(image) < HEADER_SIZE or len(image) > SLOT_SIZE:
        raise ValueError("image or slot length out of range")
    words = list(HEADER.unpack_from(image))
    (magic, version, header_size, flags, entry, ilen, isize, dlen, dsize,
     ioff, doff, total, payload_crc, header_crc, reserved0, reserved1) = words
    if (magic, version, header_size, flags, reserved0, reserved1) != (
            MAGIC, VERSION, HEADER_SIZE, 0, 0, 0):
        raise ValueError("unsupported header")
    if not (2 <= ilen <= isize <= BANK_SIZE and 0 <= dlen <= dsize <= BANK_SIZE):
        raise ValueError("segment size out of range")
    if entry & 1 or not (IMEM_BASE <= entry and entry + 2 <= IMEM_BASE + ilen):
        raise ValueError("entry outside initialized instruction segment")
    if ioff != HEADER_SIZE or doff != HEADER_SIZE + align4(ilen):
        raise ValueError("invalid segment offsets")
    if total != doff + align4(dlen) or total > SLOT_SIZE or total > len(image):
        raise ValueError("truncated or invalid image length")
    words[13] = 0
    if crc32(HEADER.pack(*words)) != header_crc:
        raise ValueError("header CRC mismatch")
    if crc32(image[HEADER_SIZE:total]) != payload_crc:
        raise ValueError("payload CRC mismatch")
    if any(image[ioff + ilen:doff]) or any(image[doff + dlen:total]):
        raise ValueError("nonzero segment padding")
    return dict(entry=entry, imem_offset=ioff, imem_length=ilen,
                imem_size=isize, dmem_offset=doff, dmem_length=dlen,
                dmem_size=dsize, image_length=total)


def pack_image(imem, dmem, entry, imem_size, dmem_size, flash_capacity):
    # Keep header offsets, aligned zero padding and CRC coverage identical to
    # image_reader.c; validate our own output before exposing it to build rules.
    if flash_capacity < FLASH_MIN:
        raise ValueError("flash cannot contain A, B and golden slots")
    if not (2 <= len(imem) <= imem_size <= BANK_SIZE and
            0 <= len(dmem) <= dmem_size <= BANK_SIZE):
        raise ValueError("segment size out of range")
    if entry & 1 or not (IMEM_BASE <= entry and entry + 2 <= IMEM_BASE + len(imem)):
        raise ValueError("entry outside initialized instruction segment")
    ipad = bytes(align4(len(imem)) - len(imem))
    dpad = bytes(align4(len(dmem)) - len(dmem))
    payload = imem + ipad + dmem + dpad
    doff = HEADER_SIZE + len(imem) + len(ipad)
    words = [MAGIC, VERSION, HEADER_SIZE, 0, entry, len(imem), imem_size,
             len(dmem), dmem_size, HEADER_SIZE, doff, HEADER_SIZE + len(payload),
             crc32(payload), 0, 0, 0]
    words[13] = crc32(HEADER.pack(*words))
    result = HEADER.pack(*words) + payload
    validate_image(result)
    return result


def integer(text):
    return int(text, 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    pack = commands.add_parser("pack")
    pack.add_argument("--imem", type=Path, required=True)
    pack.add_argument("--dmem", type=Path, required=True)
    pack.add_argument("--entry", type=integer, required=True)
    pack.add_argument("--imem-size", type=integer, required=True)
    pack.add_argument("--dmem-size", type=integer, required=True)
    pack.add_argument("--flash-capacity", type=integer, required=True)
    pack.add_argument("--output", type=Path, required=True)
    inspect = commands.add_parser("inspect")
    inspect.add_argument("image", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "pack":
            result = pack_image(args.imem.read_bytes(), args.dmem.read_bytes(),
                                args.entry, args.imem_size, args.dmem_size,
                                args.flash_capacity)
            args.output.write_bytes(result)
            print(f"packed {len(result)} bytes")
        else:
            for key, value in validate_image(args.image.read_bytes()).items():
                print(f"{key}={value:#x}")
    except (OSError, ValueError) as error:
        parser.exit(1, f"image: {error}\n")


if __name__ == "__main__":
    main()
