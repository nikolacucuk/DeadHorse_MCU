#!/usr/bin/env python3
"""Count max slew/cap/fanout violation lines per corner in OpenROAD STA checks.rpt files.

Name-matched USB counts are lower bounds: most violating pins are anonymous
buffers (fanoutNNN, wireNNN) whose clock domain cannot be read from the name.
"""
import json
import os
import re
import sys

PAT = re.compile(r"usb|bidir_PAD\[(33|34|35)\]|input_PAD\[8\]", re.I)


def scan(path):
    sec, res = None, {}
    with open(path, errors="replace") as f:
        for line in f:
            s = line.strip()
            if s in ("max slew", "max capacitance", "max fanout"):
                sec = s.split()[1]
                res.setdefault(sec, {"total": 0, "usb_name_matched": 0})
            elif s.startswith("max ") and "violation count" in s:
                sec = None
            elif sec and "(VIOLATED)" in line:
                res[sec]["total"] += 1
                if PAT.search(line):
                    res[sec]["usb_name_matched"] += 1
    return res


def main():
    base, out = sys.argv[1], sys.argv[2]
    data = {c: scan(os.path.join(base, c, "checks.rpt"))
            for c in sorted(os.listdir(base)) if os.path.isfile(os.path.join(base, c, "checks.rpt"))}
    with open(out, "w") as f:
        json.dump(data, f, indent=2)
    for c, v in data.items():
        print(c, json.dumps(v))


if __name__ == "__main__":
    main()