"""Regression checks for Common's vendor link installer."""

import json
from pathlib import Path
import subprocess
import sys

SCRIPT = Path(__file__).resolve().parents[1] / "tools" / "sync_vendor_addons.py"


def test_sync_vendor_links(tmp_path: Path) -> None:
    project = tmp_path / "project"
    project.mkdir()
    (project / "project.godot").write_text("config_version=5\n")
    (project / "addons").mkdir()
    (project / "addons" / "common").symlink_to(SCRIPT.parent.parent, target_is_directory=True)
    common = SCRIPT.parent.parent
    manifest = json.loads((common / "vendor" / "addons.json").read_text())
    for addon in manifest["addons"]:
        assert (common / addon["source"]).is_dir()
    result = subprocess.run([sys.executable, str(SCRIPT), "--project", str(project)], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    for addon in manifest["addons"]:
        link = project / addon["target"]
        assert link.is_symlink()
        assert link.resolve() == (common / addon["source"]).resolve()
    second = subprocess.run([sys.executable, str(SCRIPT), "--project", str(project), "--check"], capture_output=True, text=True)
    assert second.returncode == 0, second.stderr


def test_does_not_replace_existing_directory(tmp_path: Path) -> None:
    project = tmp_path / "project"
    project.mkdir()
    (project / "project.godot").write_text("config_version=5\n")
    (project / "addons").mkdir()
    (project / "addons" / "common").symlink_to(SCRIPT.parent.parent, target_is_directory=True)
    occupied = project / "addons" / "ForgeJSONGD"
    occupied.mkdir(parents=True)
    result = subprocess.run([sys.executable, str(SCRIPT), "--project", str(project)], capture_output=True, text=True)
    assert result.returncode != 0
    assert occupied.is_dir() and not occupied.is_symlink()
