"""Emit a synthesizable case ROM from linked .text bytes starting at 0x80."""
import argparse
import hashlib
from pathlib import Path


def emit(data: bytes) -> str:
    if not data or len(data) > 0xFF80:
        raise ValueError("ROM text must be 1..65408 bytes")
    padded = data + bytes((-len(data)) % 4)
    lines = [
        "// Generated from boot ROM text; SHA-256 " + hashlib.sha256(data).hexdigest(),
        "`default_nettype none",
        "module soc_boot_rom(input wire [31:0] address, output logic [31:0] rdata);",
        "  always_comb begin",
        "    case (address[15:2])",
    ]
    for offset in range(0, len(padded), 4):
        word = int.from_bytes(padded[offset:offset + 4], "little")
        lines.append(f"      14'h{(0x80 + offset) // 4:04x}: rdata = 32'h{word:08x};")
    lines.extend(["      default: rdata = 32'b0;", "    endcase", "  end", "endmodule",
                  "`default_nettype wire", ""])
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_text(emit(args.binary.read_bytes()), encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
