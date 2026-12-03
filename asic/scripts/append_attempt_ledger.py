#!/usr/bin/env python3
"""Append native LibreLane step attempts to a run-control attempt-ledger.csv.

Reads <runs-dir>/<ordinal>-<slug>/{runtime.txt,state_out.json} and writes rows
in the existing ledger convention (CRLF; existing rows untouched). The native
runs directory is on a container volume, so run this inside the container.
Default is a dry run; pass --append to modify the ledger.
"""
import argparse
import csv
import io
import json
import os
import sys


def parse_runtime(text):
    h, m, s = text.strip().split(":")
    return text.strip(), round(int(h) * 3600 + int(m) * 60 + float(s), 3)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs-dir", required=True)
    ap.add_argument("--ledger", required=True)
    ap.add_argument("--first", type=int, default=100)
    ap.add_argument("--last", type=int, default=124)
    ap.add_argument("--append", action="store_true")
    a = ap.parse_args()

    dirs = {int(d.split("-", 1)[0]): d for d in os.listdir(a.runs_dir)
            if d.split("-", 1)[0].isdigit()}
    with open(a.ledger, newline="", encoding="utf-8") as f:
        have = {int(r[0]) for r in list(csv.reader(f))[1:]}
    rows = []
    for n in range(a.first, a.last + 1):
        if n in have:
            sys.exit(f"attempt {n} already in ledger")
        d = dirs.get(n)
        if d is None:
            sys.exit(f"missing native step directory for {n}")
        p = os.path.join(a.runs_dir, d)
        with open(os.path.join(p, "config.json"), encoding="utf-8") as f:
            step = json.load(f).get("meta", {}).get("step")
        if not isinstance(step, str) or not step:
            sys.exit(f"missing configured step identity for {d}")
        rt = os.path.join(p, "runtime.txt")
        has_state = os.path.isfile(os.path.join(p, "state_out.json"))
        if os.path.isfile(rt) and has_state:
            with open(rt, encoding="utf-8") as f:
                rts, secs = parse_runtime(f.read())
            rows.append([n, d, step, rts, repr(float(secs)), "True", "",
                         "COMPLETED_STATE_CHECK_METRICS"])
        else:
            rows.append([n, d, step, "unknown", "", str(has_state),
                         "Missing output state or runtime.", "FAILED_OR_INCOMPLETE"])
    buf = io.StringIO()
    csv.writer(buf, lineterminator="\r\n").writerows(rows)
    sys.stdout.write(buf.getvalue())
    if a.append:
        with open(a.ledger, "a", newline="", encoding="utf-8") as f:
            f.write(buf.getvalue())
        print(f"appended {len(rows)} rows", file=sys.stderr)


if __name__ == "__main__":
    main()