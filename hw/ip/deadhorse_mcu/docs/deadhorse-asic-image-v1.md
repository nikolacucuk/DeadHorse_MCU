# Proposed integer ASIC image v1

**Unintegrated:** the host tool exists; ROM, flash selection, programming,
linkers and end-to-end boot do not. This format is not evidence of boot.

Each first-flash slot is 64 KiB: A at `0x10000`, B at `0x20000`, golden at
`0x30000`. The packer requires a reported flash capacity of at least `0x40000`
bytes. A successful image is not authenticated: CRC32 detects corruption only.

The 64-byte header is sixteen little-endian unsigned words in this order:
magic (`0x314d4844`, bytes `DHM1`), version (1), header size (64), flags (0),
absolute entry, instruction file bytes, instruction memory bytes, data file
bytes, data memory bytes, instruction offset, data offset, total image bytes,
payload CRC, header CRC, reserved zero, reserved zero.

Instruction content starts at offset 64 and is loaded at `0x20000000`; data
follows it at the next four-byte boundary and is loaded at `0x20004000`.
Zero padding through each four-byte boundary is part of the payload CRC.
Each memory size is at most 16384 (16 KiB) and at least its file size; bytes from file
size to memory size must be zero-filled by the future ROM. The instruction
file contains at least two bytes; the even entry and its first two bytes must
lie within initialized instruction content. No field or offset can extend
beyond the selected 64 KiB slot.

Both CRCs are CRC-32/ISO-HDLC (reflected polynomial `0xedb88320`, initial
and final XOR `0xffffffff`; check `123456789` = `0xcbf43926`). The payload
CRC covers bytes from offset 64 through `total-1`. The header CRC covers
all 64 header bytes with the header CRC word set to zero. Bytes after total
are not part of the image. Reserved fields, flags and padding must be zero.

The future ROM must independently validate all bounds and CRCs before
executing any application, try A then B then golden, and keep recovery usable
if all fail. The packer does not establish those properties.

`sw/boot/application-rv32imc.ld` describes split application placement, not
the ROM. It reserves no fixed stack space: a program must budget and check
its own stack usage. The tool takes raw segment binaries and explicit memory
sizes; a complete ELF-to-image build and ROM consumer are still required.
