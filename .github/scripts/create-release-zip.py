#!/usr/bin/env python3
from __future__ import annotations

import subprocess
import sys
import zipfile
from pathlib import Path


def read_asset_paths(assets_file: Path) -> list[Path]:
    if not assets_file.is_file():
        raise SystemExit(f"Missing release assets file: {assets_file}")

    paths: list[Path] = []
    for raw_line in assets_file.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        path = Path(line)
        if not path.is_file():
            raise SystemExit(f"Missing release asset: {line}")
        paths.append(path)

    if not paths:
        raise SystemExit(f"No release assets listed in {assets_file}")
    return paths


def create_zip(zip_path: Path, asset_paths: list[Path]) -> None:
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    if zip_path.exists():
        zip_path.unlink()

    with zipfile.ZipFile(zip_path, mode="w", compression=zipfile.ZIP_DEFLATED) as archive:
        for asset_path in asset_paths:
            archive.write(asset_path, arcname=asset_path.name)


def verify_zip_entries(zip_path: Path, asset_paths: list[Path]) -> None:
    completed = subprocess.run(
        ["unzip", "-Z1", str(zip_path)],
        check=True,
        capture_output=True,
        text=True,
    )
    entries = [line for line in completed.stdout.splitlines() if line]
    for asset_path in asset_paths:
        base_name = asset_path.name
        if base_name not in entries:
            joined = "\n".join(entries)
            raise SystemExit(f"Missing ZIP entry: {base_name}\nZIP entries:\n{joined}")


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        raise SystemExit("usage: create-release-zip.py <assets-file> <zip-path>")

    assets_file = Path(argv[1])
    zip_path = Path(argv[2])
    asset_paths = read_asset_paths(assets_file)
    create_zip(zip_path, asset_paths)
    verify_zip_entries(zip_path, asset_paths)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
