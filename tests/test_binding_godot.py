"""Isolated headless Godot binding execution and checker failure tests.

The session fixture runs the checked-in GDScript probe inside a temporary
scratch project and reads its JSON report. The expected constants, hook events,
signals and method signatures below are written independently from the catalog
so that editing both a contract script and the catalog in the same wrong way
still breaks the contract tests. Corrupted copies of the scratch project prove
that the named per-check failures are reported, not silently dropped.
"""

from __future__ import annotations

import json

import pytest

from tests.helpers import (
    DIFFICULTY_SIDES,
    EXPECTED_CHAT_ENTRY_FIELDS,
    EXPECTED_LOBBY_FIELDS,
    EXPECTED_MATCH_SNAPSHOT_FIELDS,
    EXPECTED_NETWORK_PATHS,
    EXPECTED_RPC_METHODS,
    EXPECTED_SEAT_FIELDS,
    godot_checks_by_name,
    run_godot_check,
)

CONSTANT_EXPECTATIONS = [
    pytest.param("constant:LobbyContract.SCHEMA_VERSION", 3, id="lobby-schema-version"),
    pytest.param(
        "constant:MatchSessionContract.SCHEMA_VERSION", 3, id="match-schema-version"
    ),
    pytest.param("constant:LobbyContract.SYSTEM_AUTHOR", "Система", id="system-author"),
    pytest.param(
        "constant:LobbyContract.DIFFICULTY_SIDES", DIFFICULTY_SIDES, id="difficulty-sides"
    ),
    pytest.param(
        "constant:LobbyContract.SNAPSHOT_FIELDS",
        sorted(EXPECTED_LOBBY_FIELDS),
        id="lobby-snapshot-fields",
    ),
    pytest.param(
        "constant:LobbyContract.CHAT_ENTRY_FIELDS",
        sorted(EXPECTED_CHAT_ENTRY_FIELDS),
        id="chat-entry-fields",
    ),
    pytest.param(
        "constant:MatchSessionContract.SNAPSHOT_FIELDS",
        sorted(EXPECTED_MATCH_SNAPSHOT_FIELDS),
        id="match-snapshot-fields",
    ),
    pytest.param(
        "constant:MatchSessionContract.SEAT_FIELDS",
        sorted(EXPECTED_SEAT_FIELDS),
        id="seat-fields",
    ),
]

HOOK_EXPECTATIONS = [
    pytest.param("request_join", ["join:0:A:-1"], id="request_join"),
    pytest.param(
        "request_join:explicit_version", ["join:0:A:3"], id="request_join-explicit-version"
    ),
    pytest.param("request_lobby_ready", ["ready:0:true:7:2"], id="request_lobby_ready"),
    pytest.param(
        "request_setting", ["setting:0:difficulty:8:2"], id="request_setting"
    ),
    pytest.param("request_finish_match", ["finish:0:5"], id="request_finish_match"),
    pytest.param("request_abort_match", ["abort:0:6"], id="request_abort_match"),
    pytest.param("request_chat", ["chat:0:hi"], id="request_chat"),
    pytest.param(
        "apply_lobby_snapshot", ["snapshot:7:4"], id="apply_lobby_snapshot"
    ),
    pytest.param("apply_chat", ["entries:2:one"], id="apply_chat"),
    pytest.param("reject_join", ["rejected:lobby_full:full"], id="reject_join"),
    pytest.param("submit_command", ["submit:0:stay:7"], id="submit_command"),
    pytest.param("apply_snapshot", ["snapshot:5:4"], id="apply_snapshot"),
    pytest.param("end_match", ["end"], id="end_match"),
    pytest.param("command_result", ["result:2:accepted"], id="command_result"),
]


def _all_check_names():
    names = [param.values[0] for param in CONSTANT_EXPECTATIONS]
    names.append("constant:NetworkPaths")
    names.extend("rpc_hook:" + param.values[0] for param in HOOK_EXPECTATIONS)
    return set(names)


def test_godot_check_succeeds_and_writes_report(godot_check):
    assert godot_check.report is not None, godot_check.stderr
    assert godot_check.returncode == 0, godot_check.stdout + godot_check.stderr
    assert godot_check.report["ok"] is True
    assert godot_check.report["failures"] == []
    assert "Standalone Godot contract check passed" in godot_check.stdout


def test_godot_check_reports_every_expected_named_check(godot_check):
    checks = godot_checks_by_name(godot_check.report)
    assert set(checks) == _all_check_names()
    assert all(check["ok"] is True for check in checks.values())


def test_godot_check_covers_every_catalog_rpc_hook(godot_check):
    checks = godot_checks_by_name(godot_check.report)
    for method in EXPECTED_RPC_METHODS:
        assert f"rpc_hook:{method}" in checks


@pytest.mark.parametrize("name,expected", CONSTANT_EXPECTATIONS)
def test_godot_contract_constants(godot_check, name, expected):
    check = godot_checks_by_name(godot_check.report)[name]
    assert check["ok"] is True
    assert check["actual"] == expected
    assert check["expected"] == expected


def test_godot_network_paths_constant(godot_check):
    check = godot_checks_by_name(godot_check.report)["constant:NetworkPaths"]
    assert check["ok"] is True
    assert json.loads(check["actual"]) == EXPECTED_NETWORK_PATHS
    assert json.loads(check["expected"]) == EXPECTED_NETWORK_PATHS


@pytest.mark.parametrize("name,expected", HOOK_EXPECTATIONS)
def test_godot_rpc_hook_argument_forwarding(godot_check, name, expected):
    check = godot_checks_by_name(godot_check.report)[f"rpc_hook:{name}"]
    assert check["ok"] is True
    assert check["actual"] == expected
    assert check["expected"] == expected


def test_godot_check_fails_on_tampered_schema_version(tmp_path):
    def mutate(contract):
        path = contract / "godot" / "lobby_contract.gd"
        text = path.read_text(encoding="utf-8")
        assert "const SCHEMA_VERSION := 3" in text
        path.write_text(
            text.replace("const SCHEMA_VERSION := 3", "const SCHEMA_VERSION := 2", 1),
            encoding="utf-8",
        )

    result = run_godot_check(tmp_path, mutate=mutate)
    assert result.returncode != 0
    assert result.report is not None
    assert result.report["ok"] is False
    checks = godot_checks_by_name(result.report)
    check = checks["constant:LobbyContract.SCHEMA_VERSION"]
    assert check["ok"] is False
    assert check["actual"] == 2
    assert check["expected"] == 3
    assert any(
        "LobbyContract.SCHEMA_VERSION" in failure
        for failure in result.report["failures"]
    )


EXPECTED_SIGNALS = {
    "LobbyContract": {
        "state_changed": {"args": []},
        "chat_changed": {"args": []},
        "rejected": {"args": [{"name": "reason", "type": "String"}]},
    },
    "MatchSessionContract": {
        "state_changed": {"args": []},
        "chat_changed": {"args": []},
        "command_resolved": {"args": [{"name": "result", "type": "Dictionary"}]},
        "snapshot_rejected": {"args": [{"name": "reason", "type": "String"}]},
        "command_outcome": {
            "args": [
                {"name": "request_id", "type": "int"},
                {"name": "outcome", "type": "StringName"},
                {"name": "result", "type": "Dictionary"},
            ]
        },
    },
}

EXPECTED_METHOD_SIGNATURES = {
    "request_join": ([("player_name", "String"), ("protocol_version", "int")], [-1]),
    "request_lobby_ready": (
        [
            ("is_ready", "bool"),
            ("config_revision", "int"),
            ("lobby_cycle", "int"),
        ],
        [],
    ),
    "request_setting": (
        [("option", "String"), ("value", "Variant"), ("lobby_cycle", "int")],
        [],
    ),
    "request_finish_match": ([("match_id", "int")], []),
    "request_abort_match": ([("match_id", "int")], []),
    "request_chat": ([("text", "String")], []),
    "apply_lobby_snapshot": ([("snapshot", "Dictionary")], []),
    "apply_chat": ([("entries", "Array")], []),
    "reject_join": ([("code", "String"), ("reason", "String")], []),
    "submit_command": ([("command", "Variant")], []),
    "apply_snapshot": ([("snapshot", "Dictionary")], []),
    "end_match": ([], []),
    "command_result": ([("result", "Dictionary")], []),
}


def _assert_signal_surface(report):
    assert report["observations"]["signals"] == EXPECTED_SIGNALS


def _assert_method_signatures(report):
    methods = report["observations"]["methods"]
    assert set(methods) == {"LobbyContract", "MatchSessionContract"}
    observed = {}
    for contract in methods.values():
        observed.update(contract)
    assert set(observed) == set(EXPECTED_METHOD_SIGNATURES)
    for name, (arguments, default_args) in EXPECTED_METHOD_SIGNATURES.items():
        method = observed[name]
        assert "found" not in method, name
        assert method["args"] == [
            {"name": argument_name, "type": type_name}
            for argument_name, type_name in arguments
        ], name
        assert method["default_args"] == default_args, name
        assert method["return_type"] == "void", name


def test_godot_contract_signal_surface_matches_documentation(godot_check):
    _assert_signal_surface(godot_check.report)


def test_godot_contract_method_signatures_match_catalog(godot_check):
    _assert_method_signatures(godot_check.report)


def test_godot_check_fails_on_tampered_signal_surface(tmp_path):
    def mutate(contract):
        path = contract / "godot" / "lobby_contract.gd"
        text = path.read_text(encoding="utf-8")
        original = "signal rejected(reason: String)"
        assert original in text
        path.write_text(
            text.replace(original, "signal rejected(code: String)", 1),
            encoding="utf-8",
        )

    result = run_godot_check(tmp_path, mutate=mutate)
    assert result.report is not None
    with pytest.raises(AssertionError):
        _assert_signal_surface(result.report)


def test_godot_check_fails_on_tampered_method_signature(tmp_path):
    def mutate(contract):
        path = contract / "godot" / "lobby_contract.gd"
        text = path.read_text(encoding="utf-8")
        original = "func request_chat(text: String) -> void:"
        assert original in text
        path.write_text(
            text.replace(
                original,
                "func request_chat(text: String, extra: int = 0) -> void:",
                1,
            ),
            encoding="utf-8",
        )

    result = run_godot_check(tmp_path, mutate=mutate)
    assert result.report is not None
    with pytest.raises(AssertionError):
        _assert_method_signatures(result.report)


def test_godot_check_fails_on_tampered_hook_argument_forwarding(tmp_path):
    def mutate(contract):
        path = contract / "godot" / "lobby_contract.gd"
        text = path.read_text(encoding="utf-8")
        original = "_handle_request_chat(_rpc_sender_id(), text)"
        assert original in text
        path.write_text(
            text.replace(original, '_handle_request_chat(_rpc_sender_id(), "tampered")'),
            encoding="utf-8",
        )

    result = run_godot_check(tmp_path, mutate=mutate)
    assert result.returncode != 0
    assert result.report is not None
    check = godot_checks_by_name(result.report)["rpc_hook:request_chat"]
    assert check["ok"] is False
    assert check["actual"] == ["chat:0:tampered"]
    assert check["expected"] == ["chat:0:hi"]
    assert any(
        "rpc_hook:request_chat" in failure
        for failure in result.report["failures"]
    )


def test_godot_check_fails_on_tampered_network_paths(tmp_path):
    def mutate(contract):
        path = contract / "godot" / "network_paths.gd"
        text = path.read_text(encoding="utf-8")
        original = 'const LOBBY := "Game/Network/Lobby"'
        assert original in text
        path.write_text(
            text.replace(original, 'const LOBBY := "Game/Network/Other"', 1),
            encoding="utf-8",
        )

    result = run_godot_check(tmp_path, mutate=mutate)
    assert result.returncode != 0
    assert result.report is not None
    check = godot_checks_by_name(result.report)["constant:NetworkPaths"]
    assert check["ok"] is False
    assert "Game/Network/Other" in check["actual"]


def test_godot_check_reports_catalog_parse_failure(tmp_path):
    def mutate(contract):
        path = contract / "docs" / "protocol" / "vectors" / "catalog.json"
        path.write_text("{", encoding="utf-8")

    result = run_godot_check(tmp_path, mutate=mutate)
    assert result.returncode != 0
    assert result.report is not None
    check = godot_checks_by_name(result.report)["catalog:parse"]
    assert check["ok"] is False
    assert any("failed to parse" in failure for failure in result.report["failures"])


def test_godot_missing_executable_is_a_hard_failure(tmp_path, monkeypatch):
    monkeypatch.setenv("GODOT", "/nonexistent/godot-missing")
    with pytest.raises(AssertionError, match="Godot executable"):
        run_godot_check(tmp_path)
