"""Shared Godot export inspection, independent of product payload policy."""
from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import tempfile

from check_logs import scan_log

class ExportCheckError(RuntimeError):
    pass


def run_env() -> dict[str, str]:
    """Environment for a spawned export or client process."""
    env = dict(os.environ)
    env.setdefault("GODOT_MCP_RUNTIME", "0")
    env.setdefault("GREED_LOCALE", "en")
    work = os.environ.get("XDG_DATA_HOME")
    if work:
        env["XDG_DATA_HOME"] = work
    return env


def read_pck_paths(pck: Path) -> list[str]:
    """Mount the actual PCK with Godot, not a version-specific binary parser."""
    godot = os.environ.get("GODOT", "godot")
    inspector = Path(__file__).with_name("list_pck_files.gd").resolve()
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        root = work / "project"
        root.mkdir()
        (root / "project.godot").write_text("config_version=5\n", encoding="utf-8")
        log = work / "inspect.log"
        with log.open("w", encoding="utf-8") as output:
            result = subprocess.run(
                [godot, "--headless", "--path", str(root), "--script",
                 str(inspector), "--", str(pck.resolve())],
                cwd=root,
                env={**run_env(), "XDG_DATA_HOME": str(work / "userdata")},
                stdout=output,
                stderr=subprocess.STDOUT,
                timeout=60,
            )
        stdout = log.read_text(encoding="utf-8")
        lines = [line.removeprefix("PCK_PATHS ") for line in stdout.splitlines()
                 if line.startswith("PCK_PATHS ")]
        if result.returncode != 0 or len(lines) != 1:
            raise ExportCheckError(f"Godot could not inspect {pck}: {stdout}")
        assert_log_clean(log, "PCK inspection")
        try:
            paths = json.loads(lines[0])
        except json.JSONDecodeError as error:
            raise ExportCheckError(f"Invalid PCK path listing: {pck}") from error
        if not isinstance(paths, list) or not all(isinstance(path, str) for path in paths):
            raise ExportCheckError(f"Invalid PCK path listing: {pck}")
        return paths


HOST_LIBRARY_DIAGNOSTICS = ("Unable to load fontconfig, system font support is disabled.",)


def assert_log_clean(log: Path, context: str) -> None:
    """Reject a run that printed a script, resource, network or RPC failure."""
    faults = scan_log(log, allowed=HOST_LIBRARY_DIAGNOSTICS)
    if faults:
        raise ExportCheckError(f"{context} printed {faults[0]}; see {log}")
