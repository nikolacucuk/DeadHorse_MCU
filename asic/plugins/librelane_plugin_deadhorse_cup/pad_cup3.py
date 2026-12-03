"""Fail-closed classifier for CUP.3 markers inherited from unchanged PDK pad cells.

The classifier never edits a KLayout report. A marker is waived only when its
edge pair equals a marker obtained by running the pinned CUP deck on a pinned
PDK pad master, after applying the placement transforms found in the chip GDS,
and only when that master's geometry in the chip GDS is identical to the PDK
view. Everything else stays an error.

Run ``python3 -m librelane_plugin_deadhorse_cup.pad_cup3 --help`` for the
isolated CLI used to validate a retained run without touching its raw report.
"""

from __future__ import annotations

import argparse
import collections
import hashlib
import json
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

RULE = "CUP.3"
DBU_PER_UM = 1000
SCHEMA = 1
DEFAULT_BASELINE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pad_cup3_baseline.json")

Marker = Tuple[int, ...]


def sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


# --- geometry primitives -----------------------------------------------------


def to_dbu(text: str) -> int:
    value = float(text) * DBU_PER_UM
    rounded = round(value)
    if abs(value - rounded) > 0.01:
        raise ValueError(f"coordinate {text!r} is off the database grid")
    return int(rounded)


@dataclass(frozen=True)
class Transform:
    """Integer (database unit) affine transform: p' = [[a, b], [c, d]] p + (dx, dy)."""

    a: int = 1
    b: int = 0
    c: int = 0
    d: int = 1
    dx: int = 0
    dy: int = 0

    @staticmethod
    def make(mirror: bool, angle: int, dx: int, dy: int) -> "Transform":
        if angle % 90 != 0:
            raise ValueError(f"non-orthogonal rotation {angle}")
        rot = {0: (1, 0, 0, 1), 90: (0, -1, 1, 0), 180: (-1, 0, 0, -1), 270: (0, 1, -1, 0)}[angle % 360]
        a, b, c, d = rot
        if mirror:  # mirror about the x axis happens before the rotation
            b, d = -b, -d
        return Transform(a, b, c, d, dx, dy)

    @staticmethod
    def parse(text: str) -> "Transform":
        """Parse a KLayout report transform such as ``m45 *1 26,4528``."""
        match = re.fullmatch(r"\s*([rm])(\d+)\s+\*1\s+(-?[\d.]+),(-?[\d.]+)\s*", text)
        if not match:
            raise ValueError(f"unsupported transform {text!r}")
        mirror = match.group(1) == "m"
        degrees = int(match.group(2))
        angle = 2 * degrees if mirror else degrees
        return Transform.make(mirror, angle % 360, to_dbu(match.group(3)), to_dbu(match.group(4)))

    def apply(self, x: int, y: int) -> Tuple[int, int]:
        return (self.a * x + self.b * y + self.dx, self.c * x + self.d * y + self.dy)

    def then(self, outer: "Transform") -> "Transform":
        """Return the transform that applies ``self`` first and ``outer`` second."""
        ox, oy = outer.apply(self.dx, self.dy)
        return Transform(
            outer.a * self.a + outer.b * self.c,
            outer.a * self.b + outer.b * self.d,
            outer.c * self.a + outer.d * self.c,
            outer.c * self.b + outer.d * self.d,
            ox,
            oy,
        )


_EDGE_PAIR = re.compile(
    r"edge-pair:\s*\(\s*(-?[\d.]+),(-?[\d.]+);(-?[\d.]+),(-?[\d.]+)\s*\)\s*\|\s*"
    r"\(\s*(-?[\d.]+),(-?[\d.]+);(-?[\d.]+),(-?[\d.]+)\s*\)"
)


def normalize(points: Sequence[int]) -> Marker:
    """Order-independent key for an edge pair given as eight database-unit ints."""
    edges = []
    for i in (0, 4):
        p, q = (points[i], points[i + 1]), (points[i + 2], points[i + 3])
        edges.append(tuple(sorted((p, q))))
    first, second = sorted(edges)
    return (*first[0], *first[1], *second[0], *second[1])


def parse_edge_pair(text: str) -> Optional[Marker]:
    match = _EDGE_PAIR.fullmatch(text.strip())
    if not match:
        return None
    try:
        return normalize([to_dbu(g) for g in match.groups()])
    except ValueError:
        return None


def transform_marker(marker: Marker, transform: Transform) -> Marker:
    out: List[int] = []
    for i in range(0, 8, 2):
        out.extend(transform.apply(marker[i], marker[i + 1]))
    return normalize(out)


# --- KLayout report model ----------------------------------------------------


@dataclass
class CellEntry:
    name: str
    variant: str
    refs: List[Tuple[str, str]]


@dataclass
class Item:
    category: str
    cell: str
    values: List[str]


@dataclass
class Report:
    top_cell: str
    cells: List[CellEntry]
    items: List[Item]


def _children(element: Optional[ET.Element]) -> List[ET.Element]:
    return list(element) if element is not None else []


def parse_lyrdb(path: str) -> Report:
    root = ET.parse(path).getroot()
    cells = []
    for cell in _children(root.find("cells")):
        refs = [(r.findtext("parent", ""), r.findtext("trans", "")) for r in _children(cell.find("references"))]
        cells.append(CellEntry(cell.findtext("name", ""), cell.findtext("variant", "") or "", refs))
    items = []
    for item in _children(root.find("items")):
        category = (item.findtext("category", "") or "").strip().strip("'")
        values = [(v.text or "") for v in _children(item.find("values"))]
        items.append(Item(category, (item.findtext("cell", "") or "").strip(), values))
    return Report(root.findtext("top-cell", ""), cells, items)


# --- baseline ----------------------------------------------------------------


@dataclass
class Baseline:
    data: dict

    @staticmethod
    def load(path: str) -> "Baseline":
        with open(path, "r", encoding="utf8") as handle:
            data = json.load(handle)
        if data.get("schema") != SCHEMA or data.get("rule") != RULE:
            raise ValueError(f"{path}: unsupported pad CUP.3 baseline schema")
        return Baseline(data)

    @property
    def pads(self) -> List[str]:
        return [n for n, m in self.data["masters"].items() if m.get("pad")]

    @property
    def cell_names(self) -> List[str]:
        names = set(self.data["masters"])
        for master in self.data["masters"].values():
            names.update(master["markers"])
            names.update(ref["cell"] for ref in master["refs"])
        return sorted(names)

    def expanded(self, pad: str) -> List[Marker]:
        """Every standalone marker of a pad master expressed in the pad's own frame."""
        master = self.data["masters"][pad]
        refs: Dict[str, List[Tuple[str, Transform]]] = collections.defaultdict(list)
        for ref in master["refs"]:
            refs[ref["cell"]].append((ref["parent"], Transform.parse(ref["trans"])))

        def to_pad(cell: str, depth: int = 0) -> List[Transform]:
            if cell == pad:
                return [Transform()]
            if depth > 8:
                raise ValueError("pad hierarchy too deep")
            return [
                trans.then(upper)
                for parent, trans in refs.get(cell, [])
                for upper in to_pad(parent, depth + 1)
            ]

        out: List[Marker] = []
        for cell, markers in master["markers"].items():
            for placement in to_pad(cell):
                out.extend(transform_marker(tuple(m), placement) for m in markers)
        return out

    def local_allowed(self, cell: str) -> "collections.Counter[Marker]":
        allowed: collections.Counter = collections.Counter()
        for master in self.data["masters"].values():
            allowed |= collections.Counter(tuple(m) for m in master["markers"].get(cell, []))
        return allowed


# --- geometry providers ------------------------------------------------------


class Geometry:
    """Chip facts the classifier relies on; ``KLayoutGeometry`` is the real source."""

    def placements(self, cell: str) -> List[Transform]:
        raise NotImplementedError

    def verified(self, cell: str) -> bool:
        raise NotImplementedError


@dataclass
class StaticGeometry(Geometry):
    placed: Dict[str, List[Transform]]
    unchanged: Iterable[str]

    def __post_init__(self):
        self.unchanged = set(self.unchanged)

    def placements(self, cell):
        return self.placed.get(cell, [])

    def verified(self, cell):
        return cell in self.unchanged


# --- classification ----------------------------------------------------------


@dataclass
class Decision:
    category: str
    cell: str
    value: str
    waived: bool
    reason: str


@dataclass
class Classification:
    total: int
    decisions: List[Decision] = field(default_factory=list)

    @property
    def waived(self) -> int:
        return sum(1 for d in self.decisions if d.waived)

    @property
    def unwaived(self) -> int:
        return self.total - self.waived


def classify(report: Report, baseline: Baseline, geometry: Geometry) -> Classification:
    pads = baseline.pads
    known_cells = set(baseline.cell_names)
    result = Classification(total=len(report.items))
    chip_expected: Optional["collections.Counter[Marker]"] = None
    local_budget: Dict[Tuple[str, str], "collections.Counter[Marker]"] = {}
    entry_verdict: Dict[str, Optional[str]] = {}

    def entry_problem(base: str, variant: str) -> Optional[str]:
        """None when the report's cell variant is one unique, genuine chip placement of ``base``."""
        key = f"{base}:{variant}"
        if key in entry_verdict:
            return entry_verdict[key]
        problem: Optional[str] = None
        entries = [e for e in report.cells if e.name == base and (e.variant or "") == variant]
        if len(entries) != 1:
            problem = f"report lists {len(entries)} cell entries for {key!r}, expected exactly 1"
        elif not entries[0].refs:
            problem = f"report cell {key!r} has no placement reference"
        else:
            placements = set(geometry.placements(base))
            try:
                orientation = Transform.parse(f"{variant} *1 0,0") if variant else None
                for parent, trans in entries[0].refs:
                    placed = Transform.parse(trans)
                    if parent != report.top_cell or placed not in placements:
                        problem = f"reference {parent!r} {trans!r} of {key!r} is not a chip placement in {report.top_cell!r}"
                        break
                    if orientation and (placed.a, placed.b, placed.c, placed.d) != (
                        orientation.a, orientation.b, orientation.c, orientation.d
                    ):
                        problem = f"variant of {key!r} disagrees with its placement orientation"
                        break
            except ValueError as error:
                problem = f"unsupported variant or reference for {key!r}: {error}"
        entry_verdict[key] = problem
        return problem

    def chip_budget() -> "collections.Counter[Marker]":
        nonlocal chip_expected
        if chip_expected is None:
            chip_expected = collections.Counter()
            for pad in pads:
                if not geometry.verified(pad):
                    continue
                markers = baseline.expanded(pad)
                for placement in geometry.placements(pad):
                    for marker in markers:
                        chip_expected[transform_marker(marker, placement)] += 1
        return chip_expected

    for item in report.items:
        value = "; ".join(item.values)

        def verdict(waived: bool, reason: str) -> None:
            result.decisions.append(Decision(item.category, item.cell, value, waived, reason))

        if not report.top_cell:
            verdict(False, "report names no top cell")
            continue
        if item.category != RULE:
            verdict(False, "not a CUP.3 marker")
            continue
        if len(item.values) != 1:
            verdict(False, "marker does not carry exactly one edge pair")
            continue
        marker = parse_edge_pair(item.values[0])
        if marker is None:
            verdict(False, "value is not an on-grid edge pair")
            continue

        if item.cell == report.top_cell:
            budget = chip_budget()
            if budget[marker] > 0:
                budget[marker] -= 1
                verdict(True, "equals a verified pad-master marker transformed by a chip placement")
            else:
                verdict(False, "no unused verified pad-master marker at this chip location")
            continue

        base, _, variant = item.cell.partition(":")
        if base not in known_cells:
            verdict(False, f"cell {base!r} is not a pinned PDK pad cell")
        elif not geometry.verified(base):
            verdict(False, f"cell {base!r} differs from or is missing against the PDK view")
        elif not geometry.placements(base):
            verdict(False, f"cell {base!r} is not placed in the chip")
        elif entry_problem(base, variant):
            verdict(False, entry_problem(base, variant))
        else:
            budget = local_budget.setdefault((base, variant), baseline.local_allowed(base))
            if budget[marker] > 0:
                budget[marker] -= 1
                verdict(True, "equals a standalone marker of the verified PDK cell")
            else:
                verdict(False, f"marker is not in the standalone {base!r} baseline")
    return result


# --- KLayout-backed geometry -------------------------------------------------


class KLayoutGeometry(Geometry):
    def __init__(self, chip_gds: str, pdk_gds: str, cells: Sequence[str], top_cell: str):
        import klayout.db as kdb

        self._kdb = kdb
        chip, pdk = kdb.Layout(), kdb.Layout()
        chip.read(chip_gds)
        pdk.read(pdk_gds)
        if round(chip.dbu * DBU_PER_UM, 6) != 1 or round(pdk.dbu * DBU_PER_UM, 6) != 1:
            raise ValueError("chip and PDK layouts must both use a 0.001 um database unit")
        self.chip, self.pdk = chip, pdk
        top = chip.cell(top_cell) if top_cell else None
        if top is None or top.cell_index() not in {c.cell_index() for c in chip.top_cells()}:
            raise ValueError(f"report top cell {top_cell!r} is not a top cell of the chip GDS")
        self.top = top
        self.detail: Dict[str, str] = {}
        self._verified = {name: self._compare(name) for name in cells}
        self._placed = self._collect(set(cells), top)

    def _compare(self, name: str) -> bool:
        kdb = self._kdb
        mine, ref = self.chip.cell(name), self.pdk.cell(name)
        if ref is None:
            self.detail[name] = "missing in PDK view"
            return False
        if mine is None:
            self.detail[name] = "missing in chip GDS"
            return False
        layers = {(i.layer, i.datatype) for i in self.chip.layer_infos()}
        layers |= {(i.layer, i.datatype) for i in self.pdk.layer_infos()}
        for layer, datatype in sorted(layers):
            regions = []
            for layout, cell in ((self.chip, mine), (self.pdk, ref)):
                index = layout.find_layer(layer, datatype)
                regions.append(kdb.Region(cell.begin_shapes_rec(index)) if index is not None else kdb.Region())
            if not (regions[0] ^ regions[1]).is_empty():
                self.detail[name] = f"geometry differs on layer {layer}/{datatype}"
                return False
        self.detail[name] = "geometry identical to the PDK view on every layer"
        return True

    def _collect(self, names: set, top) -> Dict[str, List[Transform]]:
        placed: Dict[str, List[Transform]] = collections.defaultdict(list)
        reaches: Dict[int, bool] = {}

        def reaches_names(cell) -> bool:
            index = cell.cell_index()
            if index not in reaches:
                reaches[index] = cell.name in names or any(
                    self.chip.cell(i).name in names for i in cell.called_cells()
                )
            return reaches[index]

        def walk(cell, outer: Transform) -> None:
            for inst in cell.each_inst():
                child = self.chip.cell(inst.cell_index)
                if not reaches_names(child):
                    continue
                for trans in inst.cell_inst.each_cplx_trans():
                    if abs(trans.mag - 1.0) > 1e-9 or abs(trans.angle % 90) > 1e-6:
                        raise ValueError(f"unsupported instance transform {trans} of {child.name}")
                    local = Transform.make(
                        bool(trans.is_mirror()), int(round(trans.angle)) % 360, int(trans.disp.x), int(trans.disp.y)
                    )
                    chip_trans = local.then(outer)
                    if child.name in names:
                        placed[child.name].append(chip_trans)
                    walk(child, chip_trans)

        walk(top, Transform())
        return dict(placed)

    def placements(self, cell):
        return self._placed.get(cell, [])

    def verified(self, cell):
        return self._verified.get(cell, False)


# --- baseline construction ---------------------------------------------------

PAD_MASTERS = (
    "gf180mcu_fd_io__asig_5p0",
    "gf180mcu_fd_io__bi_24t",
    "gf180mcu_fd_io__dvdd",
    "gf180mcu_fd_io__dvss",
    "gf180mcu_fd_io__in_c",
    "gf180mcu_fd_io__in_s",
)
SUBCELL_MASTERS = ("Bondpad_5LM",)


def pdk_paths(pdk_root: str, pdk: str) -> Dict[str, str]:
    base = os.path.join(pdk_root, pdk)
    return {
        "deck": os.path.join(base, "libs.tech", "klayout", "tech", "drc", "gf180mcu.drc"),
        "pad_gds": os.path.join(base, "libs.ref", "gf180mcu_fd_io", "gds", "gf180mcu_fd_io.gds"),
    }


def rule_pins(pdk_root: str, pdk: str) -> Dict[str, str]:
    """SHA-256 of the DRC deck and every Ruby file the CUP run consumes."""
    drc = os.path.join(pdk_root, pdk, "libs.tech", "klayout", "tech", "drc")
    files = ["gf180mcu.drc", "connectivity.rb", "generic_layers.rb", "helper.rb", "options.rb", "rule_framework.rb"]
    files.append(os.path.join("rule_decks", "cup.rb"))
    return {name.replace(os.sep, "/"): sha256_file(os.path.join(drc, name)) for name in files}


def run_standalone(pdk_root: str, pdk: str, cell: str, out_dir: str) -> str:
    paths = pdk_paths(pdk_root, pdk)
    os.makedirs(out_dir, exist_ok=True)
    report = os.path.join(out_dir, f"{cell}.lyrdb")
    command = [
        "klayout", "-b", "-zz", "-r", paths["deck"],
        "-rd", f"input={paths['pad_gds']}", "-rd", f"topcell={cell}", "-rd", f"report={report}",
        "-rd", "decks=cup", "-rd", f"variant={pdk}", "-rd", "workers=1", "-rd", "threads=1",
    ]  # fmt: skip
    with open(os.path.join(out_dir, f"{cell}.log"), "w", encoding="utf8") as log:
        subprocess.run(command, check=True, stdout=log, stderr=subprocess.STDOUT)
    return report


def build_baseline(pdk_root: str, pdk: str, out_dir: str, pdk_commit: str) -> dict:
    paths = pdk_paths(pdk_root, pdk)
    masters = {}
    for cell in (*PAD_MASTERS, *SUBCELL_MASTERS):
        report_path = run_standalone(pdk_root, pdk, cell, out_dir)
        report = parse_lyrdb(report_path)
        markers: Dict[str, List[List[int]]] = collections.defaultdict(list)
        for item in report.items:
            if item.category != RULE or len(item.values) != 1:
                raise ValueError(f"{cell}: unexpected non-{RULE} standalone marker")
            parsed = parse_edge_pair(item.values[0])
            if parsed is None:
                raise ValueError(f"{cell}: unparseable standalone marker {item.values[0]!r}")
            markers[item.cell].append(list(parsed))
        refs = [
            {"cell": c.name, "parent": parent, "trans": trans}
            for c in report.cells
            for parent, trans in c.refs
        ]
        masters[cell] = {
            "pad": cell in PAD_MASTERS,
            "standalone_report_sha256": sha256_file(report_path),
            "markers": {k: sorted(v) for k, v in sorted(markers.items())},
            "refs": refs,
        }
    return {
        "schema": SCHEMA,
        "rule": RULE,
        "dbu_per_um": DBU_PER_UM,
        "pdk": pdk,
        "pdk_commit": pdk_commit,
        "pad_library": "gf180mcu_fd_io",
        "deck_sha256": sha256_file(paths["deck"]),
        "pad_gds_sha256": sha256_file(paths["pad_gds"]),
        "rule_files_sha256": rule_pins(pdk_root, pdk),
        "masters": masters,
    }


# --- top-level evaluation ----------------------------------------------------


def evaluate(
    report_path: str,
    chip_gds: str,
    pdk_root: str,
    pdk: str,
    baseline_path: str = DEFAULT_BASELINE,
    geometry: Optional[Geometry] = None,
) -> dict:
    """Return a JSON-serialisable summary; ``unwaived`` is what must gate."""
    baseline = Baseline.load(baseline_path)
    paths = pdk_paths(pdk_root, pdk)
    pins = {
        "deck_sha256": sha256_file(paths["deck"]),
        "pad_gds_sha256": sha256_file(paths["pad_gds"]),
    }
    report = parse_lyrdb(report_path)
    summary = {
        "rule": RULE,
        "raw_report": report_path,
        "raw_report_sha256": sha256_file(report_path),
        "baseline": baseline_path,
        "baseline_sha256": sha256_file(baseline_path),
        "chip_gds": chip_gds,
        "raw_total": len(report.items),
        "raw_by_category": dict(collections.Counter(i.category for i in report.items)),
    }
    mismatched = [k for k, v in pins.items() if baseline.data.get(k) != v]
    try:
        if baseline.data.get("rule_files_sha256") != rule_pins(pdk_root, pdk):
            mismatched.append("rule_files_sha256")
    except OSError as error:
        mismatched.append(f"rule_files_sha256 ({error})")
    if mismatched:
        summary.update(
            waived=0,
            unwaived=len(report.items),
            refused=f"PDK pins differ from baseline: {', '.join(mismatched)}",
            master_verification={},
            decisions=[],
        )
        return summary
    if geometry is None:
        try:
            geometry = KLayoutGeometry(chip_gds, paths["pad_gds"], baseline.cell_names, report.top_cell)
        except (ValueError, RuntimeError, OSError) as error:
            summary.update(
                waived=0, unwaived=len(report.items), refused=f"chip geometry unusable: {error}",
                master_verification={}, decisions=[],
            )
            return summary
    outcome = classify(report, baseline, geometry)
    summary.update(
        waived=outcome.waived,
        unwaived=outcome.unwaived,
        waived_by_cell=dict(collections.Counter(d.cell for d in outcome.decisions if d.waived)),
        unwaived_by_reason=dict(collections.Counter(d.reason for d in outcome.decisions if not d.waived)),
        master_verification=getattr(geometry, "detail", {}),
        decisions=[vars(d) for d in outcome.decisions],
    )
    return summary


def write_outputs(summary: dict, out_dir: str) -> Tuple[str, str]:
    """Write derived files; the raw KLayout report is never modified."""
    os.makedirs(out_dir, exist_ok=True)
    json_path = os.path.join(out_dir, "pad-cup3-waiver.json")
    with open(json_path, "w", encoding="utf8") as handle:
        json.dump(summary, handle, indent=1)
    text_path = os.path.join(out_dir, "pad-cup3-waiver.txt")
    with open(text_path, "w", encoding="utf8") as handle:
        handle.write(
            "Pad-only CUP.3 waiver (derived classification; raw report unchanged)\n"
            f"raw report : {summary['raw_report']}\n"
            f"raw sha256 : {summary['raw_report_sha256']}\n"
            f"raw total  : {summary['raw_total']} {summary['raw_by_category']}\n"
            f"waived     : {summary['waived']}\n"
            f"unwaived   : {summary['unwaived']}\n"
        )
        if summary.get("refused"):
            handle.write(f"refused    : {summary['refused']}\n")
        for name, state in sorted(summary.get("master_verification", {}).items()):
            handle.write(f"master {name}: {state}\n")
        for reason, count in sorted(summary.get("unwaived_by_reason", {}).items()):
            handle.write(f"unwaived {count}: {reason}\n")
    return json_path, text_path


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    check = sub.add_parser("classify", help="classify a raw KLayout DRC report without altering it")
    check.add_argument("--report", required=True)
    check.add_argument("--gds", required=True)
    check.add_argument("--pdk-root", required=True)
    check.add_argument("--pdk", default="gf180mcuD")
    check.add_argument("--baseline", default=DEFAULT_BASELINE)
    check.add_argument("--out-dir", required=True)
    build = sub.add_parser("build-baseline", help="regenerate the pinned standalone pad baseline")
    build.add_argument("--pdk-root", required=True)
    build.add_argument("--pdk", default="gf180mcuD")
    build.add_argument("--pdk-commit", required=True)
    build.add_argument("--out-dir", required=True)
    build.add_argument("--baseline", default=DEFAULT_BASELINE)
    args = parser.parse_args(argv)

    if args.command == "build-baseline":
        data = build_baseline(args.pdk_root, args.pdk, args.out_dir, args.pdk_commit)
        with open(args.baseline, "w", encoding="utf8") as handle:
            json.dump(data, handle, indent=1)
        print(f"wrote {args.baseline}")
        return 0

    summary = evaluate(args.report, args.gds, args.pdk_root, args.pdk, args.baseline)
    json_path, _ = write_outputs(summary, args.out_dir)
    print(f"raw={summary['raw_total']} waived={summary['waived']} unwaived={summary['unwaived']} -> {json_path}")
    return 0 if summary["unwaived"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
