"""Fingerprint the SoC simulation input superset, not a physical sign-off receipt.

Run from any directory before and after the same regression. The generated
compiler manifests and their whole RTL directories, verification fixtures,
firmware inputs and images, model, physical configuration, and native
generator source tree are conservatively included. Simulator executables and
container identity must be recorded separately.
"""
from hashlib import sha256
import os
from pathlib import Path

root = Path(__file__).resolve().parents[2]
native = root / "hw/ip/deadhorse_mcu"
files = set()


def add(path):
    if not path.is_file():
        raise FileNotFoundError(path)
    files.add(path)


def collect(directory, suffixes, recursive=True):
    if not directory.is_dir():
        raise FileNotFoundError(directory)
    for path in directory.rglob("*") if recursive else directory.iterdir():
        if path.is_file() and path.suffix in suffixes:
            files.add(path)


# Use a conservative source superset rather than guessing which emitted file
# or generator input a later profile selects. Presence is not a claim that each
# collected file is compiled; it prevents an unlisted integration dependency
# from leaving a frozen-input receipt unchanged.
for directory in ("asic/asic", "asic/lower-update"):
    collect(native / "build" / directory, {".sv", ".svh", ".v", ".f"})
for directory in ("hw/soc/src", "hw/soc/test"):
    collect(root / directory, {".sv", ".svh", ".v", ".f"}, False)
collect(native / "hw", {".scala", ".yaml", ".json", ".sv", ".v"})
collect(native / "sw/boot/asic", {".S", ".c", ".h", ".ld", ".py"})
collect(native / "dv/soc", {".S", ".c", ".h", ".ld", ".py"})
for name in (
    "hw/soc/Makefile", "hw/soc/source_fingerprint.py", "asic/src/chip_top.sv",
    "asic/src/chip_core.sv", "asic/src/soc_pad_adapter.sv",
    "asic/src/generated_defines.svh", "asic/src/slot_defines.svh",
    "asic/cocotb/chip_core_sim_cells.sv", "asic/librelane/config.yaml",
    "asic/librelane/chip_top.sdc", "asic/librelane/macros/macros_3v3.yaml",
    "asic/librelane/pdn/pdn_cfg.tcl", "asic/librelane/pdn/pdn_3v3_sram.tcl",
    "tools/dev/wafer_shell.ps1", "tools/dev/eda/shell.nix",
    "hw/ip/deadhorse_mcu/sw/boot/asic/Makefile",
    "hw/ip/deadhorse_mcu/sw/boot/application-rv32imc.ld",
    "hw/ip/deadhorse_mcu/sw/boot/image.py",
    "hw/ip/deadhorse_mcu/build/asic/boot_rom.sv",
    "hw/ip/deadhorse_mcu/build/asic/lite_boot.bin",
    "hw/ip/deadhorse_mcu/build/asic/lite_boot.vmem",
    "hw/ip/deadhorse_mcu/build/asic/integer-link/image.bin",
    "hw/ip/deadhorse_mcu/build/asic/update-fixture/image.bin",
    "hw/ip/deadhorse_mcu/build/asic/pad-fixture/image.bin",
):
    add(root / name)
for path in (root / "asic/ip").glob("*/vh/*.v"):
    add(path)
pdk = root / os.environ.get("PDK_ROOT", "asic/gf180mcu/gf180mcuD") / "libs.ref"
add(pdk / "gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1.v")
add(pdk / "gf180mcu_fd_io/verilog/gf180mcu_fd_io__blackbox_pp.v")

# Hash exact file bytes: comments, whitespace and line endings intentionally
# change this identity receipt. It is not a semantic/behavioral digest; compare
# language tokens or preprocessed compiler inputs separately for that claim.
records = []
def input_name(path):
    if path.is_relative_to(root):
        return path.relative_to(root).as_posix()
    return "PDK/" + path.relative_to(pdk.parent).as_posix()


for path in sorted(files, key=input_name):
    records.append(f"{sha256(path.read_bytes()).hexdigest()}  {input_name(path)}\n")
print(f"SoC input superset: {len(records)} files")
print(f"SHA256: {sha256(''.join(records).encode()).hexdigest()}")
