#!/usr/bin/env python3
"""Write COLLATERAL_MANIFEST.json for a promoted PARTIAL candidate final tree.

Stdlib only. Walks <final-dir>, hashes every file (manifest excluded), compares
against native-final/baseline sha256sum-style receipts, pulls counts from the
tree's metrics.csv, and records the generator command line and input hashes in
--record. Example (repo root, Windows host):
  python asic/scripts/publish_candidate_manifest.py --run-tag RUN_... \
    --candidate candidate_C --initial-state <state_out.json> ...
"""
import argparse
import csv
import datetime
import hashlib
import json
import os
import sys

KEYS = [
    "timing__setup_vio__count", "timing__hold_vio__count", "timing__setup__ws",
    "timing__hold__ws", "design__max_slew_violation__count",
    "design__max_cap_violation__count", "design__max_fanout_violation__count",
    "route__drc_errors", "route__antenna_violation__count", "antenna__violating__nets",
    "antenna__violating__pins", "design__xor_difference__count", "magic__drc_error__count",
    "klayout__drc_error__count", "klayout__drc_error__count__pad_cup3_waived",
    "klayout__drc_error__count__unwaived", "design__lvs_device_difference__count",
    "design__lvs_net_difference__count", "design__lvs_property_fail__count",
    "design__lvs_error__count", "design__lvs_unmatched_device__count",
    "design__lvs_unmatched_net__count", "design__lvs_unmatched_pin__count",
    "design__disconnected_pin__count",
]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(8 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def read_receipt(path):
    out = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line:
                digest, name = line.split(None, 1)
                out[name.lstrip("*").removeprefix("./")] = digest
    return out


def read_metrics(path):
    with open(path, newline="") as f:
        return dict(csv.reader(f))


def compare(label, receipt_path, files):
    rec = read_receipt(receipt_path)
    mism = sorted(p for p in rec if p in files and files[p]["sha256"] != rec[p])
    return {
        "receipt": receipt_path, "receipt_sha256": sha256(receipt_path),
        "receipt_entries": len(rec),
        "missing_from_final": sorted(p for p in rec if p not in files),
        "final_not_in_receipt": sorted(p for p in files if p not in rec),
        "hash_mismatches": mism, "all_receipt_entries_match": not mism and all(p in files for p in rec),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--final-dir", required=True)
    ap.add_argument("--run-tag", required=True)
    ap.add_argument("--candidate", default="candidate_C")
    ap.add_argument("--baseline-dir", required=True)
    ap.add_argument("--initial-state", required=True)
    ap.add_argument("--native-source", required=True)
    ap.add_argument("--native-after-receipt", required=True)
    ap.add_argument("--pre-native-receipt", required=True)
    ap.add_argument("--staging-receipt", required=True)
    ap.add_argument("--ledger", required=True)
    ap.add_argument("--resume-log", required=True)
    ap.add_argument("--record", required=True)
    ap.add_argument("--report", default="asic/docs/candidateC_promotion_report.md")
    ap.add_argument("--first-attempt", type=int, default=100)
    ap.add_argument("--last-attempt", type=int, default=124)
    ap.add_argument("--copied-from")
    a = ap.parse_args()
    if a.first_attempt < 1 or a.last_attempt < a.first_attempt:
        ap.error("Attempt range must be positive and ordered")

    files = {}
    for root, _, names in os.walk(a.final_dir):
        for n in sorted(names):
            p = os.path.join(root, n)
            rel = os.path.relpath(p, a.final_dir).replace(os.sep, "/")
            if rel == "COLLATERAL_MANIFEST.json":
                continue
            files[rel] = {"path": rel, "size_bytes": os.path.getsize(p), "sha256": sha256(p)}
    files = dict(sorted(files.items()))

    m = read_metrics(os.path.join(a.final_dir, "metrics.csv"))
    metrics = {k: m.get(k) for k in KEYS}
    corner = {k: v for k, v in m.items() if k.startswith(("timing__setup_vio__count__corner:",
              "timing__hold_vio__count__corner:", "design__max_slew_violation__count__corner:",
              "design__max_cap_violation__count__corner:", "design__max_fanout_violation__count__corner:"))}

    base_manifest = os.path.join(a.baseline_dir, "COLLATERAL_MANIFEST.json")
    with open(base_manifest) as f:
        baseline = json.load(f)
    base_metrics = read_metrics(os.path.join(a.baseline_dir, "metrics.csv"))
    base_gds = os.path.join(a.baseline_dir, "gds", "chip_top.gds")
    new_gds = files["gds/chip_top.gds"]
    comparisons = {
        "after_promotion": compare("after", a.native_after_receipt, files),
        "staging": compare("staging", a.staging_receipt, files),
        "pre_promotion_native_baseline_receipt": compare("pre", a.pre_native_receipt, files),
    }
    for label in ("after_promotion", "staging"):
        result = comparisons[label]
        if not result["all_receipt_entries_match"] or result["final_not_in_receipt"]:
            raise ValueError(f"{label} receipt does not match all final views: {result}")
    with open(a.ledger, newline="") as f:
        attempts = [
            row for row in csv.DictReader(f)
            if a.first_attempt <= int(row["Attempt"]) <= a.last_attempt
        ]
    if [int(row["Attempt"]) for row in attempts] != list(range(a.first_attempt, a.last_attempt + 1)):
        raise ValueError("Attempt ledger does not contain the exact requested continuation range")
    setup = m["timing__setup_vio__count"]
    hold = m["timing__hold_vio__count"]
    electrical = [m[f"design__max_{check}_violation__count"] for check in ("slew", "cap", "fanout")]
    manifest = {
        "schema": "deadhorse.final-collateral.v1",
        "run_tag": a.run_tag,
        "classification": "PARTIAL",
        "candidate": a.candidate,
        "decision": "PROMOTED_PARTIAL_USER_AUTHORIZED_SETUP_HOLD_PRIORITY",
        "classification_statement": (
            f"PARTIAL, not PASS. {a.candidate} is promoted with explicit user authorization "
            "for partial timing improvement despite retained electrical violations. "
            f"Reported setup/hold counts are {setup}/{hold}; slew/cap/fanout are {'/'.join(electrical)}. "
            "Violations remain where reported "
            "and are retained, not waived or fixed. Main clock 500 ns is a diagnostic constraint, "
            "not functional-frequency closure (CPU timebase 8 MHz)."),
        "native_source": a.native_source,
        "copied_from": a.copied_from or a.native_source,
        "verification": "Every file below was hashed from the promoted tree by publish_candidate_manifest.py; "
                        "the manifest itself is excluded from its own file list.",
        "final_view_file_count": len(files),
        "final_view_size_bytes": sum(v["size_bytes"] for v in files.values()),
        "baseline": {
            "preserved_dir": os.path.relpath(a.baseline_dir).replace(os.sep, "/"),
            "gds_path": "gds/chip_top.gds",
            "gds_size_bytes": os.path.getsize(base_gds),
            "gds_sha256": sha256(base_gds),
            "old_manifest_sha256": sha256(base_manifest),
            "old_manifest_classification": baseline["classification"],
            "baseline_counts": {
                name: int(base_metrics[key]) for name, key in {
                    "setup_violations": "timing__setup_vio__count",
                    "hold_violations": "timing__hold_vio__count",
                    "max_slew": "design__max_slew_violation__count",
                    "max_cap": "design__max_cap_violation__count",
                    "max_fanout": "design__max_fanout_violation__count",
                }.items()
            },
        },
        "candidate_state_identity": {
            "initial_state": a.initial_state.replace(os.sep, "/"),
            "initial_state_sha256": sha256(a.initial_state),
            "resume_from": "OpenROAD.IRDropReport",
            "native_step_dirs": f"{attempts[0]['Directory']} .. {attempts[-1]['Directory']} ({len(attempts)} stages)",
            "stock_checker_note": "Checker.KLayoutDRC replaced by Checker.KLayoutDRCPadWaiver.",
            "resume_log": a.resume_log.replace(os.sep, "/"),
            "resume_log_sha256": sha256(a.resume_log),
            "attempt_ledger": a.ledger.replace(os.sep, "/"),
            "attempt_ledger_sha256": sha256(a.ledger),
        },
        "results": {
            "metrics": metrics,
            "per_corner_counts": corner,
            "retained_violations": {
                "setup": setup,
                "slew_cap_fanout": " / ".join(electrical) + "; retained where reported",
                "hold": hold,
            },
            "klayout_drc": "957 raw CUP.3 markers, all waived by Checker.KLayoutDRCPadWaiver; 0 unwaived; pad CUP.3 is waived, not physically corrected",
            "lvs": "See LVS metrics and the Netgen report; SRAM macro internals remain excluded. "
                   "Circuit matching does not establish absence of disconnected pins.",
        },
        "native_final_comparison": {
            **comparisons,
            "note": "pre_promotion receipt is the previous native final; hash mismatches there are expected.",
        },
        "unavailable_views": ["LEF", "CDL", "SPICE_RCX", "logical_nl", "logical_pnl", "sdf_pnl"],
        "unavailable_note": "Top-level LEF and CDL are unavailable and CDC is unsupported/unverified: the saved final state "
                            "has no such views and no conversion was run to invent them.",
        "not_verified": ["functional simulation", "CDC", "macro-internal LVS", "RTL-level equivalence",
                         "USB SS timing/slew/cap/fanout closure", "functional-frequency timing (500 ns diagnostic)"],
        "references": {"report": a.report},
        "files": list(files.values()),
    }
    out = os.path.join(a.final_dir, "COLLATERAL_MANIFEST.json")
    with open(out, "w", newline="\n") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    with open(a.record, "w", newline="\n") as f:
        f.write("publish_candidate_manifest.py record\n")
        f.write("generated_utc: %s\n" % datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"))
        f.write("command: %s\n" % " ".join(sys.argv))
        f.write("files: %d  bytes: %d\n" % (len(files), manifest["final_view_size_bytes"]))
        f.write("manifest_sha256: %s\n" % sha256(out))
        for k in ("initial_state", "resume_log", "attempt_ledger"):
            f.write("%s sha256: %s\n" % (k, manifest["candidate_state_identity"][k + "_sha256"]))
        for k in ("after_promotion", "staging", "pre_promotion_native_baseline_receipt"):
            c = manifest["native_final_comparison"][k]
            f.write("%s: receipt_sha256=%s match=%s mismatches=%d\n" % (k, c["receipt_sha256"],
                    c["all_receipt_entries_match"], len(c["hash_mismatches"])))
    print("files", len(files), "bytes", manifest["final_view_size_bytes"], "new gds", new_gds["sha256"])


if __name__ == "__main__":
    main()