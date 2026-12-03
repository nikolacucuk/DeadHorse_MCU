#!/usr/bin/env python3
"""Install a freshly emitted native Usb closure into the production lower-update tree.

Usage:
  python asic/scripts/usb_macro_install_rtl.py FRESH_DIR PRODUCTION_DIR BACKUP_DIR [--only A,B,...] [--apply]

FRESH_DIR is the output of deadhorse.usb.EmitUsbMacro (same firtool lowering as
EmitI1Peripherals). Production module names carry SoC-wide uniquifying suffixes
(CdcFifo_5, RegBlock_17, ...). They are recovered from the instance hierarchy:
every instance name below `Usb` is unique, so the fresh module type is mapped to
the production type of the same-named instance. Files are copied with module
names rewritten to the production names. Without --apply this only reports.
--only limits replacement to the named fresh modules (vendor files by stem), for example when a
shared CDC module differs from the SoC build only by unused ports.
Originals are copied to BACKUP_DIR (must not exist) before any file is replaced.
"""

import hashlib
import re
import shutil
import sys
from pathlib import Path

KEYWORDS = {"module", "endmodule", "wire", "reg", "assign", "input", "output", "always", "always_ff",
            "always_comb", "if", "else", "begin", "end", "case", "casez", "initial", "logic", "integer",
            "localparam", "parameter", "function", "endfunction", "generate", "endgenerate", "for", "default",
            "posedge", "negedge", "or", "and", "not", "inout", "automatic"}
INSTANCE = re.compile(r"^\s*([A-Za-z_]\w*)\s*(?:#\((?:[^;]*?)\)\s*)?([A-Za-z_]\w*)\s*\(", re.M | re.S)


def modules(directory):
    found = {}
    for path in sorted(directory.glob("*")):
        if path.suffix in (".sv", ".v") and path.is_file():
            text = path.read_text()
            for match in re.finditer(r"^\s*module\s+(\w+)", text, re.M):
                found[match.group(1)] = path
    return found


def instances(path, name):
    text = path.read_text()
    start = re.search(rf"^\s*module\s+{re.escape(name)}\b", text, re.M)
    end = text.find("endmodule", start.start())
    body = text[start.end():end]
    # Drop the port list: instances begin after the first ');'
    body = body[body.index(");") + 2:]
    return [(m.group(1), m.group(2)) for m in INSTANCE.finditer(body) if m.group(1) not in KEYWORDS]


def mapping(fresh_mods, prod_mods, top="Usb"):
    result = {top: top}
    pending = [top]
    while pending:
        current = pending.pop()
        fresh = dict((inst, kind) for kind, inst in instances(fresh_mods[current], current))
        prod = dict((inst, kind) for kind, inst in instances(prod_mods[result[current]], result[current]))
        for inst, kind in fresh.items():
            if kind not in fresh_mods:
                continue  # blackbox/vendor: same name in both trees
            if inst not in prod:
                raise SystemExit(f"instance {current}.{inst} missing in production {result[current]}")
            if kind in result and result[kind] != prod[inst]:
                raise SystemExit(f"ambiguous mapping for {kind}: {result[kind]} vs {prod[inst]}")
            if kind not in result:
                result[kind] = prod[inst]
                pending.append(kind)
    return result


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    argv = sys.argv[1:]
    apply = "--apply" in argv
    only = None
    if "--only" in argv:
        index = argv.index("--only")
        only = set(argv[index + 1].split(","))
        del argv[index:index + 2]
    args = [a for a in argv if a != "--apply"]
    if len(args) != 3:
        raise SystemExit(__doc__)
    fresh_dir, prod_dir, backup_dir = map(Path, args)
    fresh_mods, prod_mods = modules(fresh_dir), modules(prod_dir)
    names = mapping(fresh_mods, prod_mods)
    plan = []
    for kind, target in sorted(names.items()):
        source = fresh_mods[kind]
        text = source.read_text()
        for old, new in sorted(names.items(), key=lambda kv: -len(kv[0])):
            if old != new:
                text = re.sub(rf"\b{re.escape(old)}\b", new, text)
        if only is None or kind in only:
            plan.append((kind, target, prod_mods[target], source, text))
    # Vendor files (sie/phy_rx/phy_tx) are not Chisel modules in the closure map.
    vendor = [p for p in fresh_dir.glob("*") if p.suffix == ".v" and p.stem in ("sie", "phy_rx", "phy_tx")
              and (only is None or p.stem in only)]
    for kind, target, dest, source, text in plan:
        same = dest.read_text() == text
        print(f"{kind:20s} -> {dest.name:24s} {'unchanged' if same else 'CHANGED'}")
    for path in vendor:
        dest = prod_dir / path.name
        print(f"{path.name:20s} -> {dest.name:24s} {'unchanged' if dest.read_bytes() == path.read_bytes() else 'CHANGED'}")
    if not apply:
        return
    if backup_dir.exists():
        raise SystemExit(f"backup directory exists: {backup_dir}")
    backup_dir.mkdir(parents=True)
    touched = []
    for kind, target, dest, source, text in plan:
        if dest.read_text() != text:
            shutil.copy2(dest, backup_dir / dest.name)
            dest.write_bytes(text.encode())
            touched.append(dest)
    for path in vendor:
        dest = prod_dir / path.name
        if (backup_dir / dest.name).exists():
            continue  # already replaced (and backed up) through the module plan
        if dest.read_bytes() != path.read_bytes():
            shutil.copy2(dest, backup_dir / dest.name)
            shutil.copy2(path, dest)
            touched.append(dest)
    with (backup_dir / "MANIFEST.txt").open("w") as handle:
        for dest in touched:
            handle.write(f"{sha(backup_dir / dest.name)}  before  {dest.name}\n{sha(dest)}  after   {dest.name}\n")
    print(f"replaced {len(touched)} file(s); originals in {backup_dir}")


if __name__ == "__main__":
    main()
