"""Catalog metadata and cross-schema consistency checks."""

from __future__ import annotations

import pytest

from tests.helpers import (
    COMMAND_KINDS,
    CONTROL_PHASES,
    CUBE_TYPES,
    DEFEAT_REASONS,
    DIFFICULTY_SIDES,
    DIRECTIONS,
    EXPECTED_AUDIT_REVISION,
    EXPECTED_CHAT_ENTRY_FIELDS,
    EXPECTED_COMMAND_REQUEST_FIELDS,
    EXPECTED_COMMAND_RESULT_FIELDS,
    EXPECTED_CONTROL_OPTIONAL_FIELDS,
    EXPECTED_CONTROL_REQUIRED_FIELDS,
    EXPECTED_LOBBY_FIELDS,
    EXPECTED_LIMITS,
    EXPECTED_MATCH_SETTINGS_FIELDS,
    EXPECTED_MATCH_SNAPSHOT_FIELDS,
    EXPECTED_NETWORK_PATHS,
    EXPECTED_NORMATIVE_DOCUMENT,
    EXPECTED_PROTOCOL_NAME,
    EXPECTED_ROOT_SCHEMAS,
    EXPECTED_RPC_METHODS,
    EXPECTED_SCHEMA_VERSION,
    EXPECTED_SEAT_FIELDS,
    EXPECTED_TABLE_SNAPSHOT_FIELDS,
    EXPECTED_TRANSPORT,
    FRAGMENT_KINDS,
    JOIN_REJECTION_CODES,
    MONSTERS,
    REJECTION_CODES,
    ROLL_REASONS,
    ROLL_REASON_NONE,
    REROLL_POLICY,
    SETTINGS_OPTIONS,
    THREAT_KINDS,
    TRANSIENT_JOIN_CODES,
    protocol_contract,
)

EXPECTED_COMMAND_ARGUMENTS = {
    "move": ["position", "charge"],
    "stay": [],
    "replace_fragment": ["position"],
    "extra_move": [],
    "end_turn": [],
    "place_turn_tile": ["exit", "rotation"],
    "place_start": ["position", "rotation"],
    "place_setup_tile": ["exit", "rotation"],
    "choose_fall_line": ["position"],
    "choose_fall_landing": ["position"],
    "scramble": ["position"],
    "place_fall_tile": ["position", "rotation"],
    "claim_key": [],
    "decline_key": [],
    "pass_key": ["recipient"],
    "resist_greed": [],
    "confirm_roll": [],
    "reroll_die": ["index"],
    "give_recovery_cube": ["type", "target"],
    "roll_recovery_cube": ["type"],
}


def _validate_metadata(context, errors):
    protocol_contract.validate_catalog_metadata(
        context.root, context.catalog, context.schemas, errors
    )


def _validate_enums(context, errors):
    protocol_contract.validate_catalog_enums(context.catalog, context.schemas, errors)


def _validate_fields(context, errors):
    protocol_contract.validate_schema_fields(context.schemas, context.catalog, errors)


def _validate_commands(context, errors):
    protocol_contract.validate_catalog_commands(
        context.schemas, context.catalog, errors
    )


CATALOG_VALIDATORS = {
    "metadata": _validate_metadata,
    "enums": _validate_enums,
    "fields": _validate_fields,
    "commands": _validate_commands,
}


@pytest.mark.parametrize("section", sorted(CATALOG_VALIDATORS))
def test_catalog_section_matches_schemas(protocol, section):
    errors = []
    CATALOG_VALIDATORS[section](protocol, errors)
    assert errors == []


def test_catalog_protocol_metadata(protocol):
    assert protocol.catalog["protocol"] == {
        "name": EXPECTED_PROTOCOL_NAME,
        "normative_document": EXPECTED_NORMATIVE_DOCUMENT,
        "audit_revision": EXPECTED_AUDIT_REVISION,
        "schema_version": EXPECTED_SCHEMA_VERSION,
    }
    assert protocol.catalog["schema_validation"]["draft"] == (
        "https://json-schema.org/draft/2020-12/schema"
    )
    assert protocol.catalog["schema_validation"]["root_schemas"] == EXPECTED_ROOT_SCHEMAS


def test_catalog_limits_and_transport(protocol):
    assert protocol.catalog["limits"] == EXPECTED_LIMITS
    assert protocol.catalog["transport"] == EXPECTED_TRANSPORT


def test_catalog_network_paths(protocol):
    assert protocol.catalog["network_paths"] == EXPECTED_NETWORK_PATHS


def test_catalog_enums(protocol):
    assert protocol.catalog["enums"] == {
        "colors": ["R", "G", "B", "Y"],
        "directions": DIRECTIONS,
        "fragment_kinds": FRAGMENT_KINDS,
        "monsters": MONSTERS,
        "cube_types": CUBE_TYPES,
        "defeat_reasons": DEFEAT_REASONS,
        "control_phase": CONTROL_PHASES,
        "roll_reason": ROLL_REASONS,
        "roll_reason_none": ROLL_REASON_NONE,
        "reroll_policy": REROLL_POLICY,
        "settings_options": SETTINGS_OPTIONS,
        "difficulty_sides": DIFFICULTY_SIDES,
        "threat_kinds": THREAT_KINDS,
    }


def test_catalog_fields(protocol):
    assert protocol.catalog["fields"] == {
        "lobby_snapshot": EXPECTED_LOBBY_FIELDS,
        "chat_entry": EXPECTED_CHAT_ENTRY_FIELDS,
        "match_snapshot": EXPECTED_MATCH_SNAPSHOT_FIELDS,
        "seat": EXPECTED_SEAT_FIELDS,
        "control_snapshot": EXPECTED_CONTROL_REQUIRED_FIELDS,
        "control_optional": EXPECTED_CONTROL_OPTIONAL_FIELDS,
        "match_settings": EXPECTED_MATCH_SETTINGS_FIELDS,
        "command_request": EXPECTED_COMMAND_REQUEST_FIELDS,
        "command_result": EXPECTED_COMMAND_RESULT_FIELDS,
        "table_snapshot": EXPECTED_TABLE_SNAPSHOT_FIELDS,
    }


def test_catalog_commands_match_documented_kinds_and_arguments(protocol):
    commands = protocol.catalog["commands"]
    assert [command["kind"] for command in commands] == COMMAND_KINDS
    for command in commands:
        kind = command["kind"]
        assert list(command["arguments"]) == EXPECTED_COMMAND_ARGUMENTS[kind]
        assert isinstance(command["phase"], str) and command["phase"]


def test_command_schema_branches_match_catalog_arguments(protocol):
    request = protocol.schemas["command_request.schema.json"]
    branches = {
        branch["properties"]["kind"]["const"]: branch for branch in request["oneOf"]
    }
    assert sorted(branches) == sorted(COMMAND_KINDS)
    for command in protocol.catalog["commands"]:
        kind = command["kind"]
        branch = branches[kind]
        properties = set(branch["properties"])
        expected = set(EXPECTED_COMMAND_REQUEST_FIELDS) | set(
            EXPECTED_COMMAND_ARGUMENTS[kind]
        )
        if kind in {"place_turn_tile", "place_setup_tile"}:
            expected.add("position")
        assert properties == expected, kind
        required = set(branch["required"])
        expected_required = set(EXPECTED_COMMAND_REQUEST_FIELDS) | {
            argument
            for argument in EXPECTED_COMMAND_ARGUMENTS[kind]
            if not (kind == "move" and argument == "charge")
        }
        assert required == expected_required, kind
        assert branch["additionalProperties"] is False


def test_catalog_rejection_codes(protocol):
    rejection = protocol.catalog["command_rejection"]
    assert rejection == {
        "codes": REJECTION_CODES,
        "accepted": "accepted",
        "engine_rejected": "engine_rejected",
    }
    assert protocol.catalog["join_rejection"] == {
        "codes": JOIN_REJECTION_CODES,
        "transient": TRANSIENT_JOIN_CODES,
    }


def test_catalog_rpc_inventory(protocol):
    rpcs = protocol.catalog["rpcs"]
    assert len(rpcs) == 13
    assert [rpc["method"] for rpc in rpcs] == EXPECTED_RPC_METHODS
    for rpc in rpcs:
        expected_direction = (
            "client_to_server"
            if rpc["method"].startswith("request_") or rpc["method"] == "submit_command"
            else "server_to_client"
        )
        assert rpc["direction"] == expected_direction
        assert rpc["mode"] == (
            "any_peer" if expected_direction == "client_to_server" else "authority"
        )
        assert rpc["sync"] == "call_remote"
        assert rpc["transfer"] == "reliable"
        assert rpc["channel"] == 0
