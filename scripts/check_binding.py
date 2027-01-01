#!/usr/bin/env python3
"""Check that the staged Godot binding matches the published RPC catalog."""

from collections import defaultdict
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ADDON_PREFIX = "res://addons/greed_contract/godot/"
SCRIPT_NAMES = {"lobby_contract.gd", "match_session_contract.gd", "network_paths.gd"}
RPC_DECLARATION = re.compile(r"^(@rpc\([^\n]+\))\n(func [^\n]+)$", re.MULTILINE)


def main() -> None:
    catalog = json.loads((ROOT / "docs/protocol/vectors/catalog.json").read_text())
    expected = defaultdict(list)
    for rpc in catalog["rpcs"]:
        script_name = rpc["contract"].removeprefix(ADDON_PREFIX)
        if script_name not in SCRIPT_NAMES or rpc["contract"] != ADDON_PREFIX + script_name:
            raise SystemExit(f"Invalid contract script path: {rpc['contract']}")
        expected[script_name].append((rpc["annotation"], rpc["declaration"]))

    scripts = {path.name for path in (ROOT / "godot").glob("*.gd")}
    if scripts != SCRIPT_NAMES:
        raise SystemExit(f"Unexpected binding files: {sorted(scripts ^ SCRIPT_NAMES)}")
    for script_name in sorted(scripts):
        source = (ROOT / "godot" / script_name).read_text()
        actual = RPC_DECLARATION.findall(source)
        if sorted(actual) != sorted(expected[script_name]) or source.count("@rpc(") != len(actual):
            raise SystemExit(f"RPC declarations differ from the catalog: {script_name}")
        imports = re.findall(r'\b(?:preload|load)\(\s*"([^"]+)"\s*\)', source)
        if re.search(r"\bres://(?:game/|addons/game_common/)", source) or any(
            dependency not in SCRIPT_NAMES for dependency in imports
        ):
            raise SystemExit(f"Consumer dependency in {script_name}")

    print(f"RPC contract check passed: {len(catalog['rpcs'])} declarations")


if __name__ == "__main__":
    main()
