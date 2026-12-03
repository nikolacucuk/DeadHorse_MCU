#!/usr/bin/env python3
"""Write the stage catalog and attempt ledger for a native Usb-macro run.

Usage (inside the performance container, after the run has exited):
  python3 asic/scripts/usb_macro_run_ledger.py RUN_USB_MACRO_<tag> [cancelled-attempt-dir]

Outputs go to asic/librelane/run-control/<tag>/{stage-catalog,attempt-ledger}.csv
for tools/dev/group_librelane_run.py. Status is derived from evidence only:
a step without state_out.json is FAILED_NO_OUTPUT_STATE; a checker passes
only when its metric is present and zero. Nothing is inferred from exit codes.
"""

import csv
import json
import re
import sys
from pathlib import Path

from librelane.flows import Flow

ASIC = Path(__file__).resolve().parents[1]
RUNS = ASIC / "librelane" / "runs"
CONTROL = ASIC / "librelane" / "run-control"

# Checker step -> metric that must be zero for PASS_CHECK_CLEAR.
CHECK_METRIC = {
    "Checker.LintTimingConstructs": "design__lint_timing_construct__count",
    "Checker.LintErrors": "design__lint_error__count",
    "Checker.LintWarnings": "design__lint_warning__count",
    "Checker.YosysUnmappedCells": "design__instance_unmapped__count",
    "Checker.YosysSynthChecks": "synthesis__check_error__count",
    "Checker.PowerGridViolations": "design__power_grid_violation__count",
    "Checker.TrDRC": "route__drc_errors",
    "Checker.DisconnectedPins": "design__critical_disconnected_pin__count",
    "Checker.XOR": "design__xor_difference__count",
    "Checker.MagicDRC": "magic__drc_error__count",
    "Checker.KLayoutDRC": "klayout__drc_error__count",
    "Checker.IllegalOverlap": "magic__illegal_overlap__count",
    "Checker.LVS": "design__lvs_error__count",
    "Checker.SetupViolations": "timing__setup_vio__count",
    "Checker.HoldViolations": "timing__hold_vio__count",
    "Checker.MaxSlewViolations": "design__max_slew_violation__count",
    "Checker.MaxCapViolations": "design__max_cap_violation__count",
}


def slug(step_id: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", step_id.lower()).strip("-")


def main(tag: str, cancelled: str = "", flow_name: str = "Classic") -> None:
    run = RUNS / tag
    if not run.is_dir():
        sys.exit(f"Unknown run {run}")
    flow = Flow.factory.get(flow_name)
    resolved = json.loads((run / "resolved.json").read_text())
    steps = [s.id for s in flow.Steps]
    gates = dict(getattr(flow, "gating_config_vars", {}))
    by_slug: dict[str, str] = {slug(s): s for s in steps}

    attempts = []
    seen_steps = set()
    for d in sorted((p for p in run.iterdir() if p.is_dir() and re.match(r"^\d+-", p.name)),
                    key=lambda p: int(p.name.split("-", 1)[0])):
        step = by_slug.get(d.name.split("-", 1)[1])
        if step is None:
            sys.exit(f"Cannot map {d.name} to a {flow_name} step")
        seen_steps.add(step)
        runtime = (d / "runtime.txt").read_text().strip() if (d / "runtime.txt").exists() else ""
        state = d / "state_out.json"
        if not state.exists():
            status = "CANCELLED_NO_OUTPUT_STATE" if d.name == cancelled else "FAILED_NO_OUTPUT_STATE"
        elif step in CHECK_METRIC:
            metrics = json.loads(state.read_text()).get("metrics", {})
            value = metrics.get(CHECK_METRIC[step])
            if value is None:
                status = "CHECK_METRIC_MISSING"
            elif value == 0:
                status = "PASS_CHECK_CLEAR"
            else:
                status = f"VIOLATIONS_{value}"
        else:
            status = "COMPLETED_STATE"
        seconds = ""
        if runtime:
            h, m, s = runtime.split(":")
            seconds = f"{int(h) * 3600 + int(m) * 60 + float(s):.3f}"
        attempts.append({
            "Attempt": int(d.name.split("-", 1)[0]), "Directory": d.name, "Step": step,
            "Runtime": runtime or "unknown", "Seconds": seconds,
            "OutputState": str(state.exists()), "Error": "", "Status": status,
        })

    catalog = []
    for order, step in enumerate(steps, 1):
        vars_ = list(gates.get(step, []))
        disabled = [v for v in vars_ if resolved.get(v) is False]
        if step in seen_steps:
            status = next(a["Status"] for a in reversed(attempts) if a["Step"] == step)
        else:
            status = "SKIPPED" if disabled else "NOT_RUN"
        catalog.append({"LogicalOrder": order, "Step": step, "Status": status,
                        "Gates": ",".join(vars_), "DisabledBy": ",".join(disabled)})

    out = CONTROL / tag
    out.mkdir(parents=True, exist_ok=True)
    for name, rows in (("stage-catalog.csv", catalog), ("attempt-ledger.csv", attempts)):
        with open(out / name, "w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
        print(out / name, len(rows))


if __name__ == "__main__":
    main(*sys.argv[1:])