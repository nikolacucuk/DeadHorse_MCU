"""Package saved final views losslessly without changing their original bytes."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import zipfile

GIT_FILE_LIMIT = 100_000_000


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def package(final_dir: Path, limit: int = GIT_FILE_LIMIT) -> dict:
    manifest = final_dir / "ARCHIVES.json"
    if manifest.exists() or (final_dir / "archives").exists():
        raise FileExistsError(f"Refusing to replace existing publication: {final_dir}")
    sources = []
    for line in (final_dir / "VIEWS.sha256").read_text().splitlines():
        fields = line.split(maxsplit=2)
        if len(fields) == 3 and fields[1].isdigit():
            expected, size, name = fields
            if (final_dir / name).stat().st_size != int(size):
                raise ValueError(f"View byte count mismatch: {name}")
        else:
            expected, name = line.split(maxsplit=1)
        if Path(name).is_absolute() or ".." in Path(name).parts or "\\" in name:
            raise ValueError(f"Noncanonical view path: {name}")
        source = final_dir / name
        if not source.resolve().is_relative_to(final_dir.resolve()):
            raise ValueError(f"View escapes final directory: {name}")
        if digest(source) != expected:
            raise ValueError(f"View hash mismatch: {name}")
        sources.append((name, source, expected))
    if not sources or len({name for name, _, _ in sources}) != len(sources):
        raise ValueError("Empty or duplicate final view receipt")
    records = []
    for name, source, expected in sources:
        archive = final_dir / "archives" / f"{name}.zip"
        archive.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(archive, "x", compression=zipfile.ZIP_DEFLATED) as output:
            info = zipfile.ZipInfo(name)
            info.compress_type = zipfile.ZIP_DEFLATED
            with source.open("rb") as data, output.open(info, "w", force_zip64=True) as member:
                shutil.copyfileobj(data, member)
        with zipfile.ZipFile(archive) as output, output.open(name) as member:
            actual = hashlib.file_digest(member, "sha256").hexdigest()
        if actual != expected:
            raise ValueError(f"Archive round-trip mismatch: {name}")
        size = archive.stat().st_size
        publication = "git"
        if size >= limit:
            release = final_dir / "release-assets" / f"{name}.zip"
            release.parent.mkdir(parents=True, exist_ok=True)
            archive.rename(release)
            archive = release
            publication = "release-upload-pending"
        records.append({
            "path": name, "bytes": source.stat().st_size, "sha256": expected,
            "archive": archive.relative_to(final_dir).as_posix(),
            "archive_bytes": size, "archive_sha256": digest(archive),
            "publication": publication,
        })
    result = {
        "run_tag": final_dir.name,
        "qualification": "Saved physical-flow evidence, not tapeout approval",
        "git_file_limit_bytes": limit,
        "files": records,
    }
    with manifest.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--final-dir", required=True, type=Path)
    args = parser.parse_args()
    result = package(args.final_dir)
    pending = sum(row["publication"] != "git" for row in result["files"])
    print(f"Verified {len(result['files'])} archives; {pending} Release uploads pending.")


if __name__ == "__main__":
    main()
