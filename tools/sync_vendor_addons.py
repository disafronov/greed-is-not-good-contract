#!/usr/bin/env python3
"""Synchronize a consumer project's Godot addon links from Common's vendor manifest."""

import argparse
import json
import os
from pathlib import Path, PurePosixPath
import sys


def relative_path(value: str) -> Path:
    path = PurePosixPath(value)
    if not value or path.is_absolute() or any(part in ("..", ".") for part in path.parts) or str(path) != value:
        raise ValueError(f"invalid manifest path: {value!r}")
    return Path(*path.parts)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    common = Path(__file__).resolve().parent.parent
    project = args.project.resolve()
    # Refuse an unrelated project or a stale copy of the Common submodule.
    if (project / "addons" / "common").resolve() != common.resolve():
        raise ValueError("project must mount this Common checkout at addons/common")
    if not (project / "project.godot").is_file():
        raise ValueError(f"not a Godot project: {project}")
    manifest = json.loads((common / "vendor" / "addons.json").read_text(encoding="utf-8"))
    if manifest.get("version") != 1 or not isinstance(manifest.get("addons"), list):
        raise ValueError("unsupported vendor manifest")
    seen = set()
    for item in manifest["addons"]:
        if not isinstance(item, dict) or set(item) != {"source", "target"}:
            raise ValueError(f"invalid addon entry: {item!r}")
        source = relative_path(item["source"])
        target = relative_path(item["target"])
        if source.parts[0] != "vendor" or target.parts[0] != "addons" or len(target.parts) != 2:
            raise ValueError(f"invalid addon mapping: {item!r}")
        if target in seen:
            raise ValueError(f"duplicate addon target: {target}")
        seen.add(target)
        absolute_source = common / source
        absolute_target = project / target
        if not absolute_source.is_dir():
            raise FileNotFoundError(f"nested submodule not initialized: {absolute_source}")
        if absolute_target.is_symlink():
            if absolute_target.resolve() == absolute_source.resolve():
                print(f"OK {target}")
                continue
            raise ValueError(f"conflicting symlink: {absolute_target}")
        if absolute_target.exists():
            raise FileExistsError(f"refusing to overwrite existing addon: {absolute_target}")
        if args.check:
            raise FileNotFoundError(f"addon link missing: {absolute_target}")
        absolute_target.parent.mkdir(parents=True, exist_ok=True)
        destination = os.path.relpath(absolute_source, absolute_target.parent)
        absolute_target.symlink_to(destination, target_is_directory=True)
        print(f"LINK {target} -> {destination}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"vendor links: {error}", file=sys.stderr)
        raise SystemExit(1)
