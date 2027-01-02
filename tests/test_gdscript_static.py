"""Static GDScript contract verification through the gdtoolkit parser.

The parser is the independent Python reading of the actual GDScript contract
sources. It cross-verifies the catalog declarations, annotations, constants
and imports against the source, while the native Godot stage exercises the
same scripts at runtime against documented expectations.
"""

from __future__ import annotations

import json

import pytest

from tests import gdscript
from tests.helpers import (
    EXPECTED_RPC_METHODS,
    EXPECTED_LOBBY_RPC_METHODS,
    EXPECTED_MATCH_RPC_METHODS,
    ROOT,
    RPC_SCRIPT_BY_NODE_KEY,
    load_catalog,
)

CATALOG = load_catalog()
SCRIPTS = {
    name: gdscript.parse_script(ROOT / "contract" / name)
    for name in (
        "lobby_contract.gd",
        "match_session_contract.gd",
        "network_paths.gd",
    )
}
RPC_CASES = [
    pytest.param(rpc, id=rpc.get("method", str(index)))
    for index, rpc in enumerate(CATALOG["rpcs"])
]


def _annotation_text(mode: str, sync: str, transfer: str, channel: int) -> str:
    """Build the canonical @rpc annotation text for catalog values."""
    arguments = [json.dumps(mode), json.dumps(sync), json.dumps(transfer)]
    if channel != 0:
        arguments.append(str(channel))
    return f"@rpc({', '.join(arguments)})"


def _expected_rpc_arguments(rpc: dict) -> tuple:
    """Return the annotation arguments implied by the catalog RPC fields."""
    arguments: list[object] = [rpc["mode"], rpc["sync"], rpc["transfer"]]
    if rpc["channel"] != 0:
        arguments.append(rpc["channel"])
    return tuple(arguments)


def test_contract_script_inventory_is_exact():
    scripts = {path.name for path in (ROOT / "contract").glob("*.gd")}
    assert scripts == set(SCRIPTS)


def test_contract_script_headers_and_inheritance():
    lobby = SCRIPTS["lobby_contract.gd"]
    match_session = SCRIPTS["match_session_contract.gd"]
    network_paths = SCRIPTS["network_paths.gd"]
    assert (lobby.class_name, lobby.extends) == ("LobbyContract", "Node")
    assert (match_session.class_name, match_session.extends) == (
        "MatchSessionContract",
        "Node",
    )
    assert (network_paths.class_name, network_paths.extends) == (
        "GameCommonNetworkPaths",
        "RefCounted",
    )


def test_contract_constant_names_and_catalog_values():
    lobby = SCRIPTS["lobby_contract.gd"]
    match_session = SCRIPTS["match_session_contract.gd"]
    network_paths = SCRIPTS["network_paths.gd"]
    assert lobby.constant_names == [
        "NETWORK_PATHS",
        "SCHEMA_VERSION",
        "DIFFICULTY_SIDES",
        "SNAPSHOT_FIELDS",
        "CHAT_ENTRY_FIELDS",
        "SYSTEM_AUTHOR",
    ]
    assert match_session.constant_names == [
        "NETWORK_PATHS",
        "SCHEMA_VERSION",
        "SNAPSHOT_FIELDS",
        "SEAT_FIELDS",
    ]
    assert lobby.constants["SCHEMA_VERSION"] == CATALOG["protocol"]["schema_version"]
    assert (
        lobby.constants["SYSTEM_AUTHOR"] == CATALOG["transport"]["system_author"]
    )
    assert (
        lobby.constants["DIFFICULTY_SIDES"] == CATALOG["enums"]["difficulty_sides"]
    )
    assert sorted(lobby.constants["SNAPSHOT_FIELDS"]) == sorted(
        CATALOG["fields"]["lobby_snapshot"]
    )
    assert sorted(lobby.constants["CHAT_ENTRY_FIELDS"]) == sorted(
        CATALOG["fields"]["chat_entry"]
    )
    assert (
        match_session.constants["SCHEMA_VERSION"]
        == CATALOG["protocol"]["schema_version"]
    )
    assert sorted(match_session.constants["SNAPSHOT_FIELDS"]) == sorted(
        CATALOG["fields"]["match_snapshot"]
    )
    assert sorted(match_session.constants["SEAT_FIELDS"]) == sorted(
        CATALOG["fields"]["seat"]
    )
    assert network_paths.constants == CATALOG["network_paths"]


def test_contract_script_function_surface():
    assert set(SCRIPTS["lobby_contract.gd"].functions) == set(
        EXPECTED_LOBBY_RPC_METHODS
    ) | {f"_handle_{method}" for method in EXPECTED_LOBBY_RPC_METHODS} | {
        "_rpc_sender_id"
    }
    assert set(SCRIPTS["match_session_contract.gd"].functions) == set(
        EXPECTED_MATCH_RPC_METHODS
    ) | {f"_handle_{method}" for method in EXPECTED_MATCH_RPC_METHODS} | {
        "_rpc_sender_id"
    }
    assert SCRIPTS["network_paths.gd"].functions == {}


def test_contract_scripts_have_only_relative_contract_imports():
    assert SCRIPTS["lobby_contract.gd"].imports == ["network_paths.gd"]
    assert SCRIPTS["match_session_contract.gd"].imports == ["network_paths.gd"]
    assert SCRIPTS["network_paths.gd"].imports == []
    for script in SCRIPTS.values():
        assert all(
            not literal.startswith("res://") for literal in script.string_literals
        ), script.path


@pytest.mark.parametrize("rpc", RPC_CASES)
def test_catalog_rpc_matches_gdscript_source(rpc):
    contract = rpc["contract"]
    script_name = contract.removeprefix("res://addons/common/contract/")
    assert contract.startswith("res://addons/common/contract/")
    assert script_name in SCRIPTS
    script = SCRIPTS[script_name]
    method = rpc["method"]
    assert method in script.functions
    function = script.functions[method]
    rpc_annotations = [
        arguments
        for name, arguments in function.annotations
        if name == "rpc"
    ]
    assert rpc_annotations == [_expected_rpc_arguments(rpc)]
    assert rpc["annotation"] == _annotation_text(
        rpc["mode"], rpc["sync"], rpc["transfer"], rpc["channel"]
    )
    declared = gdscript.parse_function_declaration(rpc["declaration"])
    assert declared.name == method
    assert function.arguments == declared.arguments
    assert function.return_type == declared.return_type
    node_key = RPC_SCRIPT_BY_NODE_KEY[script_name]
    assert rpc["node"] == CATALOG["network_paths"][node_key]
    assert rpc["node"] == SCRIPTS["network_paths.gd"].constants[node_key]
    assert method in (
        EXPECTED_LOBBY_RPC_METHODS
        if script_name == "lobby_contract.gd"
        else EXPECTED_MATCH_RPC_METHODS
    )


def test_catalog_rpc_inventory_matches_the_three_scripts():
    assert [rpc["method"] for rpc in CATALOG["rpcs"]] == EXPECTED_RPC_METHODS
