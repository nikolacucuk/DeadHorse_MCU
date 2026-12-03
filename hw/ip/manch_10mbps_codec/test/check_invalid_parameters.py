"""Verify that every unsupported CLOCKS_PER_BIT value fails elaboration/run."""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import uuid


ROOT = Path(__file__).resolve().parents[4]
OUTPUT = ROOT / "tools/verification/runs/manch_10mbps_codec"
INVALID = (0, 1, 2, 3, 5, 6, 7)
MESSAGE = "CLOCKS_PER_BIT must be a multiple of four and at least four"


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    run_stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_stamp += "-" + uuid.uuid4().hex[:8]
    results = []
    for clocks in INVALID:
        tag = f"negative-c{clocks}"
        command = [
            "make", "-C", "hw/ip/manch_10mbps_codec/test", "SIM=verilator",
            f"CLOCKS_PER_BIT={clocks}", f"RUN_TAG={tag}", "FRESH_BUILD=1", "-j2",
        ]
        completed = subprocess.run(
            command, cwd=ROOT, text=True, capture_output=True, check=False
        )
        log = completed.stdout + completed.stderr
        log_path = OUTPUT / f"manch_10mbps_codec-{tag}-{run_stamp}.log"
        log_path.write_text(log, encoding="utf-8")
        passed = completed.returncode != 0 and MESSAGE in log
        results.append({
            "clocks_per_bit": clocks,
            "command": command,
            "exit_code": completed.returncode,
            "expected_error_observed": MESSAGE in log,
            "expected_failure_passed": passed,
            "log": log_path.relative_to(ROOT).as_posix(),
            "log_sha256": hashlib.sha256(log_path.read_bytes()).hexdigest(),
        })
    report = {
        "ip": "manch_10mbps_codec",
        "recorded_utc": datetime.now(timezone.utc).isoformat(),
        "invalid_values": list(INVALID),
        "results": results,
        "passed": all(item["expected_failure_passed"] for item in results),
    }
    report_path = OUTPUT / f"manch_10mbps_codec-invalid-config-{run_stamp}.json"
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n",
                           encoding="utf-8")
    print(json.dumps({
        "passed": report["passed"],
        "report": report_path.relative_to(ROOT).as_posix(),
        "results": results,
    }, sort_keys=True))
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
