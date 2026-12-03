"""Derive an isolated all-corner repair config without editing the saved run."""

import argparse
import json
from pathlib import Path


def derive(source: Path, output: Path, corners: list[str]) -> None:
    if output.exists() or source.resolve() == output.resolve():
        raise FileExistsError(f"Refusing to overwrite {output}")
    if not corners or len(set(corners)) != len(corners):
        raise ValueError("Provide a nonempty list of distinct repair corners")
    config = json.loads(source.read_text(encoding="utf-8"))
    step = config.get("meta", {}).get("step")
    if step not in ("OpenROAD.ResizerTimingPostCTS", "OpenROAD.GlobalRouting"):
        raise ValueError(f"Unsupported repair step: {step}")
    config["RSZ_CORNERS"] = corners
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("x", encoding="utf-8") as stream:
        json.dump(config, stream, indent=2)
        stream.write("\n")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--corners", nargs="+", required=True)
    args = parser.parse_args()
    derive(args.source, args.output, args.corners)
    print(f"Derived isolated config: {args.output}")


if __name__ == "__main__":
    main()
