"""Run the real Checker.KLayoutDRCPadWaiver step on a saved checker state, outside any flow.

Nothing in the retained run is modified: the raw report, saved state and GDS are read-only inputs.
"""
import argparse
import json
import os
import sys

from librelane.common import Path
from librelane.flows import Flow
from librelane.state import DesignFormat, State
from librelane.steps.step import DeferredStepError, StepError

from . import step as pad_step


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--state-in", required=True, help="saved Checker.KLayoutDRC state_in.json (metrics source)")
    ap.add_argument("--report", required=True, help="raw drc.klayout.lyrdb; its sibling COMMANDS names the DRC input")
    ap.add_argument("--gds", required=True, help="the checked GDS; must be byte-identical to the report's original DRC input")
    ap.add_argument("--out-dir", required=True, help="new step directory (written to; must not be the raw report's)")
    ap.add_argument("--pdk-root", required=True)
    ap.add_argument("--pdk", default="gf180mcuD")
    ap.add_argument("--scl", default="gf180mcu_fd_sc_mcu7t5v0")
    ap.add_argument("--pad", default="gf180mcu_fd_io")
    ap.add_argument("--design-dir", required=True)
    ap.add_argument("config_files", nargs="+")
    args = ap.parse_args(argv)

    with open(args.state_in, "r", encoding="utf8") as handle:
        saved = json.load(handle)
    saved_gds = saved["gds"]
    metrics = saved["metrics"]

    flow_cls = Flow.factory.get("Chip")
    config_file = next(f for f in args.config_files if f.endswith("config.yaml"))
    import yaml  # LibreLane dependency

    with open(config_file, "r", encoding="utf8") as handle:
        flow_cls = flow_cls.Substitute(yaml.safe_load(handle)["meta"]["substituting_steps"])
    flow = flow_cls(
        list(args.config_files), pdk=args.pdk, pdk_root=args.pdk_root, scl=args.scl, pad=args.pad,
        design_dir=args.design_dir,
    )
    step_cls = next((s for s in flow.Steps if s.id == pad_step.KLayoutDRCPadWaiver.id), None)
    if step_cls is None:
        print("flow does not contain Checker.KLayoutDRCPadWaiver: substitution not applied", file=sys.stderr)
        return 3

    report = os.path.abspath(args.report)
    out_dir = os.path.abspath(args.out_dir)
    if os.path.commonpath([out_dir, os.path.dirname(report)]) == os.path.dirname(report):
        print("--out-dir must not be inside the raw report directory", file=sys.stderr)
        return 3
    os.makedirs(out_dir, exist_ok=True)

    state = State({DesignFormat.GDS: Path(args.gds)}, metrics=metrics)
    step = step_cls(flow.config, state_in=state)
    step.step_dir = out_dir
    step._find_report = lambda: report
    result = {"report": report, "gds": args.gds, "saved_state_gds": saved_gds, "metrics_in": {
        "klayout__drc_error__count": metrics.get("klayout__drc_error__count")}}
    try:
        _, out_metrics = step.run(state)
        result.update(status="PASSED", metrics_out=out_metrics)
        code = 0
    except DeferredStepError as error:
        result.update(status="FAILED_UNWAIVED", error=str(error))
        code = 1
    except StepError as error:
        result.update(status="REFUSED_OR_ERROR", error=str(error))
        code = 2
    with open(os.path.join(out_dir, "isolated-step-result.json"), "w", encoding="utf8") as handle:
        json.dump(result, handle, indent=1)
    print(json.dumps(result))
    return code


if __name__ == "__main__":
    sys.exit(main())
