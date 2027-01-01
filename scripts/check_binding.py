#!/usr/bin/env python3
"""Check that the staged Godot binding matches the published RPC catalog."""

from __future__ import annotations

import argparse
from collections import defaultdict
from dataclasses import dataclass
import json
from pathlib import Path
import re
from typing import Any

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


@dataclass(frozen=True)
class RpcBinding:
    """Validated routing information for one catalog RPC entry."""

    index: int
    method: str
    script_name: str
    annotation: str
    declaration: str
    handler_hook: str


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    """Parse the optional repository root override."""
    parser = argparse.ArgumentParser(
        description="Validate the Godot RPC binding against the catalog."
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=ROOT,
        help="repository root containing docs/protocol and godot",
    )
    return parser.parse_args(argv)


def load_catalog(root: Path) -> dict[str, Any]:
    """Load the machine-readable catalog from the repository root."""
    return json.loads(
        (root / "docs/protocol/vectors/catalog.json").read_text(encoding="utf-8")
    )


def extract_rpc_declarations(source: str) -> list[tuple[str, str]]:
    """Return every adjacent @rpc annotation and func declaration pair."""
    return RPC_DECLARATION.findall(source)


def has_handler_hook(source: str, hook: str) -> bool:
    """Return whether the source declares the named handler hook function."""
    return re.search(rf"^func {re.escape(hook)}\(", source, re.MULTILINE) is not None


def validate_rpc_entry(
    rpc: Any, index: int, network_paths: Any
) -> tuple[list[str], RpcBinding | None]:
    """Validate one catalog RPC entry without reading the Godot sources."""
    errors: list[str] = []
    if not isinstance(rpc, dict):
        errors.append(f"catalog.json: rpcs[{index}] must be an object")
        return errors, None
    contract = rpc.get("contract")
    if not isinstance(contract, str) or not contract.startswith(ADDON_PREFIX):
        errors.append(f"catalog.json: rpcs[{index}] invalid contract path {contract!r}")
        return errors, None
    script_name = contract.removeprefix(ADDON_PREFIX)
    if script_name not in SCRIPT_NAMES:
        errors.append(
            f"catalog.json: rpcs[{index}] invalid contract script {script_name!r}"
        )
        return errors, None
    annotation = rpc.get("annotation")
    declaration = rpc.get("declaration")
    if not isinstance(annotation, str) or not isinstance(declaration, str):
        errors.append(
            f"catalog.json: rpcs[{index}] needs string annotation and declaration"
        )
        return errors, None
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
        return errors, None
    return errors, RpcBinding(
        index=index,
        method=method if isinstance(method, str) else "",
        script_name=script_name,
        annotation=annotation,
        declaration=declaration,
        handler_hook=hook,
    )


def validate_script_source(
    script_name: str,
    source: str,
    expected_declarations: list[tuple[str, str]],
    hooks: list[str],
) -> list[str]:
    """Validate one Godot contract script against the catalog expectations."""
    errors: list[str] = []
    actual = extract_rpc_declarations(source)
    if sorted(actual) != sorted(expected_declarations) or source.count(
        "@rpc("
    ) != len(actual):
        errors.append(f"RPC declarations differ from the catalog: {script_name}")
    for hook in hooks:
        if not has_handler_hook(source, hook):
            errors.append(f"Missing contract handler hook {hook!r} in {script_name}")
    imports = re.findall(r'\b(?:preload|load)\(\s*"([^"]+)"\s*\)', source)
    if re.search(r"\bres://(?:game/|addons/game_common/)", source) or any(
        dependency not in SCRIPT_NAMES for dependency in imports
    ):
        errors.append(f"Consumer dependency in {script_name}")
    return errors


def check_binding(root: Path = ROOT) -> tuple[list[str], int]:
    """Validate the catalog RPCs against the Godot contract sources."""
    errors: list[str] = []
    catalog = load_catalog(root)
    network_paths = catalog.get("network_paths", {})
    expected: defaultdict[str, list[tuple[str, str]]] = defaultdict(list)
    hooks: defaultdict[str, list[str]] = defaultdict(list)
    rpcs = catalog.get("rpcs")
    if not isinstance(rpcs, list):
        raise SystemExit("catalog.json: missing rpcs array")
    for index, rpc in enumerate(rpcs):
        entry_errors, binding = validate_rpc_entry(rpc, index, network_paths)
        errors.extend(entry_errors)
        if binding is not None:
            expected[binding.script_name].append(
                (binding.annotation, binding.declaration)
            )
            hooks[binding.script_name].append(binding.handler_hook)

    scripts = {path.name for path in (root / "godot").glob("*.gd")}
    if scripts != SCRIPT_NAMES:
        errors.append(f"Unexpected binding files: {sorted(scripts ^ SCRIPT_NAMES)}")
    for script_name in sorted(scripts):
        source = (root / "godot" / script_name).read_text(encoding="utf-8")
        errors.extend(
            validate_script_source(
                script_name, source, expected[script_name], hooks[script_name]
            )
        )
    return errors, len(rpcs)


def main(argv: list[str] | None = None) -> int:
    """Validate the catalog RPCs against the Godot contract sources."""
    args = parse_args(argv)
    root = args.root.resolve()
    errors, count = check_binding(root)
    if errors:
        for error in errors:
            print(f"ERROR: {error}")
        raise SystemExit(f"RPC contract check failed: {len(errors)} error(s)")
    print(f"RPC contract check passed: {count} declarations")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
