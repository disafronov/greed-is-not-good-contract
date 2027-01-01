#!/usr/bin/env python3
"""Check that the staged Godot binding matches the published RPC catalog."""

from collections import defaultdict
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ADDON_PREFIX = "res://addons/contract/godot/"
SCRIPT_NAMES = {"lobby_contract.gd", "match_session_contract.gd", "network_paths.gd"}
RPC_DECLARATION = re.compile(r"^(@rpc\([^\n]+\))\n(func [^\n]+)$", re.MULTILINE)
NODE_PATH_KEYS = {
    "lobby_contract.gd": "LOBBY",
    "match_session_contract.gd": "MATCH_SESSION",
}
EXPECTED_RPC_VALUES = {
    "sync": "call_remote",
    "transfer": "reliable",
    "channel": 0,
}
DIRECTION_MODES = {
    "client_to_server": "any_peer",
    "server_to_client": "authority",
}


def main() -> None:
    """Validate the catalog RPCs against the Godot contract sources."""
    errors: list[str] = []
    catalog = json.loads(
        (ROOT / "docs/protocol/vectors/catalog.json").read_text(encoding="utf-8")
    )
    network_paths = catalog.get("network_paths", {})
    expected: defaultdict[str, list[tuple[str, str]]] = defaultdict(list)
    hooks: defaultdict[str, list[str]] = defaultdict(list)
    rpcs = catalog.get("rpcs")
    if not isinstance(rpcs, list):
        raise SystemExit("catalog.json: missing rpcs array")
    for index, rpc in enumerate(rpcs):
        if not isinstance(rpc, dict):
            errors.append(f"catalog.json: rpcs[{index}] must be an object")
            continue
        contract = rpc.get("contract")
        if not isinstance(contract, str) or not contract.startswith(ADDON_PREFIX):
            errors.append(f"catalog.json: rpcs[{index}] invalid contract path {contract!r}")
            continue
        script_name = contract.removeprefix(ADDON_PREFIX)
        if script_name not in SCRIPT_NAMES:
            errors.append(f"catalog.json: rpcs[{index}] invalid contract script {script_name!r}")
            continue
        annotation = rpc.get("annotation")
        declaration = rpc.get("declaration")
        if not isinstance(annotation, str) or not isinstance(declaration, str):
            errors.append(
                f"catalog.json: rpcs[{index}] needs string annotation and declaration"
            )
            continue
        direction = rpc.get("direction")
        mode = rpc.get("mode")
        if direction not in DIRECTION_MODES:
            errors.append(f"catalog.json: rpcs[{index}] invalid direction {direction!r}")
        elif mode != DIRECTION_MODES[direction]:
            errors.append(
                f"catalog.json: rpcs[{index}] mode {mode!r} does not match {direction!r}"
            )
        for field, expected_value in EXPECTED_RPC_VALUES.items():
            if rpc.get(field) != expected_value:
                errors.append(
                    f"catalog.json: rpcs[{index}] {field} must be {expected_value!r}"
                )
        expected_annotation = (
            f'@rpc("{mode}", "{rpc.get("sync")}", "{rpc.get("transfer")}")'
        )
        if annotation != expected_annotation:
            errors.append(
                f"catalog.json: rpcs[{index}] annotation {annotation!r} "
                f"does not match {expected_annotation!r}"
            )
        method = rpc.get("method")
        if not isinstance(method, str) or not declaration.startswith(f"func {method}("):
            errors.append(
                f"catalog.json: rpcs[{index}] declaration does not declare {method!r}"
            )
        node = rpc.get("node")
        node_key = NODE_PATH_KEYS.get(script_name)
        if node_key is not None and node != network_paths.get(node_key):
            errors.append(
                f"catalog.json: rpcs[{index}] node {node!r} does not match "
                f"network_paths.{node_key}"
            )
        hook = rpc.get("handler_hook")
        if not isinstance(hook, str) or not hook:
            errors.append(f"catalog.json: rpcs[{index}] missing handler_hook")
        else:
            hooks[script_name].append(hook)
        expected[script_name].append((annotation, declaration))

    scripts = {path.name for path in (ROOT / "godot").glob("*.gd")}
    if scripts != SCRIPT_NAMES:
        errors.append(f"Unexpected binding files: {sorted(scripts ^ SCRIPT_NAMES)}")
    for script_name in sorted(scripts):
        source = (ROOT / "godot" / script_name).read_text(encoding="utf-8")
        actual = RPC_DECLARATION.findall(source)
        if sorted(actual) != sorted(expected[script_name]) or source.count("@rpc(") != len(
            actual
        ):
            errors.append(f"RPC declarations differ from the catalog: {script_name}")
        for hook in hooks[script_name]:
            if not re.search(rf"^func {re.escape(hook)}\(", source, re.MULTILINE):
                errors.append(f"Missing contract handler hook {hook!r} in {script_name}")
        imports = re.findall(r'\b(?:preload|load)\(\s*"([^"]+)"\s*\)', source)
        if re.search(r"\bres://(?:game/|addons/game_common/)", source) or any(
            dependency not in SCRIPT_NAMES for dependency in imports
        ):
            errors.append(f"Consumer dependency in {script_name}")

    if errors:
        for error in errors:
            print(f"ERROR: {error}")
        raise SystemExit(f"RPC contract check failed: {len(errors)} error(s)")
    print(f"RPC contract check passed: {len(rpcs)} declarations")


if __name__ == "__main__":
    main()
