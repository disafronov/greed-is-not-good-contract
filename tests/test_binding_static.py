"""Static Godot binding checks for all 13 catalog RPC declarations."""

from __future__ import annotations

from collections import defaultdict

import pytest

from tests.helpers import (
    EXPECTED_RPC_METHODS,
    ROOT,
    check_binding,
    load_catalog,
)

CATALOG = load_catalog()
RPCS = CATALOG["rpcs"]
NETWORK_PATHS = CATALOG["network_paths"]
RPC_PARAMS = [pytest.param(index, rpc, id=rpc["method"]) for index, rpc in enumerate(RPCS)]


def test_repository_binding_check_passes():
    errors, count = check_binding.check_binding(ROOT)
    assert errors == []
    assert count == 13


def test_catalog_rpc_inventory_matches_documented_methods():
    assert [rpc["method"] for rpc in RPCS] == EXPECTED_RPC_METHODS


@pytest.mark.parametrize("index,rpc", RPC_PARAMS)
def test_rpc_catalog_entry_is_valid(index, rpc):
    errors, binding = check_binding.validate_rpc_entry(rpc, index, NETWORK_PATHS)
    assert errors == []
    assert binding is not None
    assert binding.index == index
    assert binding.method == rpc["method"]
    assert binding.script_name == rpc["contract"].removeprefix(check_binding.ADDON_PREFIX)
    assert binding.annotation == rpc["annotation"]
    assert binding.declaration == rpc["declaration"]
    assert binding.handler_hook == rpc["handler_hook"]


@pytest.mark.parametrize("index,rpc", RPC_PARAMS)
def test_rpc_declaration_and_hook_exist_in_contract_script(index, rpc):
    script_name = rpc["contract"].removeprefix(check_binding.ADDON_PREFIX)
    source = (ROOT / "godot" / script_name).read_text(encoding="utf-8")
    declarations = check_binding.extract_rpc_declarations(source)
    assert (rpc["annotation"], rpc["declaration"]) in declarations
    assert check_binding.has_handler_hook(source, rpc["handler_hook"])


@pytest.mark.parametrize("index,rpc", RPC_PARAMS)
def test_rpc_node_path_matches_network_paths(index, rpc):
    script_name = rpc["contract"].removeprefix(check_binding.ADDON_PREFIX)
    node_key = check_binding.NODE_PATH_KEYS[script_name]
    assert rpc["node"] == NETWORK_PATHS[node_key]
    assert rpc["node"].startswith(NETWORK_PATHS["ROOT"] + "/")


def test_contract_script_files_are_exactly_the_three_binding_scripts():
    scripts = {path.name for path in (ROOT / "godot").glob("*.gd")}
    assert scripts == check_binding.SCRIPT_NAMES


@pytest.mark.parametrize(
    "script_name",
    sorted({"lobby_contract.gd", "match_session_contract.gd", "network_paths.gd"}),
)
def test_contract_script_source_matches_catalog(script_name):
    expected: defaultdict[str, list[tuple[str, str]]] = defaultdict(list)
    hooks: defaultdict[str, list[str]] = defaultdict(list)
    for index, rpc in enumerate(RPCS):
        errors, binding = check_binding.validate_rpc_entry(rpc, index, NETWORK_PATHS)
        assert errors == []
        assert binding is not None
        expected[binding.script_name].append((binding.annotation, binding.declaration))
        hooks[binding.script_name].append(binding.handler_hook)
    source = (ROOT / "godot" / script_name).read_text(encoding="utf-8")
    errors = check_binding.validate_script_source(
        script_name, source, expected[script_name], hooks[script_name]
    )
    assert errors == []
