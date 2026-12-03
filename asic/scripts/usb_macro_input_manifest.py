#!/usr/bin/env python3
"""Write the frozen input manifest for one independent Usb macro run.

The manifest is written in ``sha256sum -c`` format, relative to the
LibreLane design directory. It is created atomically: every RTL source from
config.yaml, every config/profile/pin/SDC file and every Liberty corner must
exist as a nonempty regular file and hash successfully. Otherwise the script
exits nonzero and no manifest, partial or temporary, is left behind.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import sys
import tempfile
from pathlib import Path

import yaml


class ManifestError(Exception):
    pass


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def config_sources(design_dir: Path, config: str) -> list[str]:
    try:
        data = yaml.safe_load((design_dir / config).read_text(encoding="utf-8"))
    except (OSError, yaml.YAMLError) as exc:
        raise ManifestError(f"cannot read {config}: {exc}") from exc
    files = data.get("VERILOG_FILES") if isinstance(data, dict) else None
    if not isinstance(files, list) or not files:
        raise ManifestError(f"{config}: VERILOG_FILES must be a nonempty list")
    sources = []
    for entry in files:
        if not isinstance(entry, str) or not entry.startswith("dir::") or len(entry) == 5:
            raise ManifestError(f"{config}: unsupported VERILOG_FILES entry {entry!r}")
        sources.append(entry[5:])
    if len(set(sources)) != len(sources):
        raise ManifestError(f"{config}: duplicate VERILOG_FILES entry")
    return sources


def entry(design_dir: Path, name: str) -> str:
    path = Path(name) if os.path.isabs(name) else design_dir / name
    if not path.is_file():
        raise ManifestError(f"missing input file: {name}")
    if path.stat().st_size == 0:
        raise ManifestError(f"empty input file: {name}")
    if any(c in name for c in "\n\\"):
        raise ManifestError(f"unsupported input path: {name!r}")
    try:
        return f"{sha256(path)}  {name}\n"
    except OSError as exc:
        raise ManifestError(f"cannot hash {name}: {exc}") from exc


def build(args: argparse.Namespace) -> str:
    design_dir = Path(args.design_dir)
    header = (f"# RUN_TAG={args.run_tag} USB_MACRO_PROFILE={args.profile} PDK={args.pdk} "
              f"PDK_COMMIT={args.pdk_commit} SCL={args.scl}\n")
    for label, value in (("run tag", args.run_tag), ("profile", args.profile),
                         ("PDK", args.pdk), ("SCL", args.scl)):
        if not value or any(c.isspace() for c in value):
            raise ManifestError(f"invalid {label}: {value!r}")
    if not args.liberty:
        raise ManifestError("at least one --liberty file is required")
    names = [*config_sources(design_dir, args.config), args.config, *args.input, *args.liberty]
    return header + "".join(entry(design_dir, name) for name in names)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--design-dir", required=True)
    parser.add_argument("--config", required=True, help="config.yaml relative to design dir")
    parser.add_argument("--input", action="append", default=[], help="extra config/SDC file")
    parser.add_argument("--liberty", action="append", default=[], help="Liberty file (absolute)")
    parser.add_argument("--run-tag", required=True)
    parser.add_argument("--profile", required=True)
    parser.add_argument("--pdk", required=True)
    parser.add_argument("--pdk-commit", default="")
    parser.add_argument("--scl", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args(argv)

    output = Path(args.output)
    if output.exists() or output.is_symlink():
        print(f"usb_macro_input_manifest: refusing to overwrite {output}", file=sys.stderr)
        return 2
    try:
        text = build(args)
    except ManifestError as exc:
        print(f"usb_macro_input_manifest: {exc}; no manifest written", file=sys.stderr)
        return 1
    fd, temp = tempfile.mkstemp(prefix=".usb_macro_inputs.", dir=output.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.link(temp, output)  # fails, rather than replaces, if output appeared
    except OSError as exc:
        print(f"usb_macro_input_manifest: cannot write {output}: {exc}", file=sys.stderr)
        return 1
    finally:
        try:
            os.unlink(temp)
        except FileNotFoundError:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
