#!/usr/bin/env python3
"""Summarize signoff gates of native Usb-macro runs from their final states.

Usage: python3 asic/scripts/usb_macro_gate_summary.py RUN_TAG [RUN_TAG...]
Reads only the last numbered stage's state_out.json and STAPostPNR reports;
missing metrics print as UNVERIFIED rather than zero.
"""

import glob
import json
import re
import sys
from pathlib import Path

RUNS = Path(__file__).resolve().parents[1] / "librelane" / "runs"
CORNERS = [f"{r}_{p}" for r in ("nom", "min", "max")
           for p in ("tt_025C_3v30", "ff_n40C_3v60", "ss_125C_3v00")]
GLOBAL = ["route__drc_errors", "magic__drc_error__count", "klayout__drc_error__count",
          "design__lvs_error__count", "antenna__violating__nets", "antenna__violating__pins",
          "design__xor_difference__count", "magic__illegal_overlap__count",
          "design__critical_disconnected_pin__count", "design__disconnected_pin__count",
          "design__power_grid_violation__count", "design__die__area",
          "design__instance__utilization", "ir__drop__worst"]
PER = ["timing__setup__ws", "timing__setup_r2r__ws", "timing__setup_vio__count",
       "timing__hold__ws", "timing__hold_vio__count", "design__max_slew_violation__count",
       "design__max_cap_violation__count", "design__max_fanout_violation__count",
       "timing__unannotated_net__count"]


def last_state(run: Path) -> Path:
    states = [Path(p) for p in glob.glob(str(run / "[0-9]*" / "state_out.json"))]
    return max(states, key=lambda p: int(p.parent.name.split("-", 1)[0]))


def fmt(v):
    if v is None:
        return "UNVERIFIED"
    return f"{v:.3f}" if isinstance(v, float) else str(v)


def worst_endpoints(run: Path, corner: str, n: int = 6):
    rpt = next(iter(glob.glob(str(run / "*-openroad-stapostpnr" / corner / "max.rpt"))), None)
    if not rpt:
        return []
    out = []
    for block in open(rpt).read().split("Startpoint:")[1:]:
        end = re.search(r"Endpoint: (\S+)", block)
        slack = re.search(r"(-?\d+\.\d+)\s+slack \(VIOLATED\)", block)
        if end and slack:
            out.append((end.group(1), float(slack.group(1))))
    return out[:n]


for tag in sys.argv[1:]:
    run = RUNS / tag
    state = last_state(run)
    m = json.loads(state.read_text())["metrics"]
    print(f"### {tag} (last state {state.parent.name})")
    for k in GLOBAL:
        print(f"  {k} = {fmt(m.get(k))}")
    print("  corner," + ",".join(PER))
    for c in CORNERS:
        print("  " + c + "," + ",".join(fmt(m.get(f"{k}__corner:{c}")) for k in PER))
    for c in ("max_ss_125C_3v00", "max_tt_025C_3v30"):
        print(f"  worst setup endpoints {c}: {worst_endpoints(run, c)}")