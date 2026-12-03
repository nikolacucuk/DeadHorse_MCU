"""Cocotb wrapper for checked negative-configuration build evidence."""
import json
import os
from pathlib import Path
import subprocess

import cocotb


ROOT = Path(__file__).resolve().parents[4]
OUTPUT = Path(os.environ["MANCH_COVERAGE_FILE"])
RUN_TAG = os.environ.get("MANCH_INVALID_RUN_TAG", "negative-config")
HELPER = ROOT / "hw/ip/manch_10mbps_codec/test/check_invalid_parameters.py"


@cocotb.test()
async def test_arch_doc_mc10_invalid_parameter_builds_fail(dut):
    """All unsupported ratios must stop with the documented $error."""
    completed = subprocess.run(
        ["python3", str(HELPER)], cwd=ROOT, text=True,
        capture_output=True, check=False,
    )
    assert completed.returncode == 0, (
        f"invalid ratio checks failed: {completed.stdout}\n{completed.stderr}"
    )
    result = json.loads(completed.stdout.strip().splitlines()[-1])
    assert result["passed"] is True
    report = json.loads((ROOT / result["report"]).read_text(encoding="utf-8"))
    assert report["passed"] is True
    assert [item["clocks_per_bit"] for item in report["results"]] == [
        0, 1, 2, 3, 5, 6, 7
    ]
    assert all(item["expected_failure_passed"] for item in report["results"])
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    witness = {
        "test_arch_doc_mc10_invalid_parameter_builds_fail": [
            f"MC10.invalid-C{value}" for value in (0, 1, 2, 3, 5, 6, 7)
        ]
    }
    OUTPUT.write_text(json.dumps(witness, sort_keys=True), encoding="utf-8")
