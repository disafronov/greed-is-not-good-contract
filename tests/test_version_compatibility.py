"""Documented schema-version compatibility coverage."""

from __future__ import annotations

import pytest

from tests.helpers import (
    EXPECTED_SCHEMA_VERSION,
    JOIN_REJECTION_CODES,
    MISSING,
    TRANSIENT_JOIN_CODES,
    load_bases,
    modify,
)

BASES = load_bases()
SNAPSHOT_BASES = [
    pytest.param("lobby_snapshot.schema.json", "lobby_basic", id="lobby_snapshot"),
    pytest.param("match_settings.schema.json", "settings_default", id="match_settings"),
    pytest.param("match_snapshot.schema.json", "match_play", id="match_snapshot"),
]


def test_schema_version_four_is_shared_across_catalog_and_schemas(protocol):
    assert protocol.catalog["protocol"]["schema_version"] == EXPECTED_SCHEMA_VERSION
    for schema_name in (
        "lobby_snapshot.schema.json",
        "match_settings.schema.json",
        "match_snapshot.schema.json",
    ):
        schema = protocol.schemas[schema_name]
        assert schema["properties"]["schema_version"] == {"const": EXPECTED_SCHEMA_VERSION}
        assert "schema_version" in schema["required"]
        assert "schema_version" in schema["properties"]


@pytest.mark.parametrize("schema_name,base_name", SNAPSHOT_BASES)
@pytest.mark.parametrize(
    "version,valid",
    [
        pytest.param(4, True, id="v4"),
        pytest.param(3, False, id="v3"),
        pytest.param(5, False, id="v5"),
        pytest.param(4.5, False, id="fractional"),
        pytest.param("4", False, id="string"),
        pytest.param(None, False, id="null"),
        pytest.param(True, False, id="bool"),
        pytest.param(MISSING, False, id="missing"),
    ],
)
def test_snapshot_schema_accepts_only_schema_version_four(
    validate, schema_name, base_name, version, valid
):
    payload = (
        modify(BASES[base_name], ["schema_version"])
        if version is MISSING
        else modify(BASES[base_name], ["schema_version"], version)
    )
    errors = validate(schema_name, payload)
    assert (not errors) is valid, errors


def test_lobby_nested_match_config_requires_schema_version_four(validate):
    lobby = BASES["lobby_basic"]
    assert validate("lobby_snapshot.schema.json", lobby) == []
    for version in (2, 3, 4.5, "4", None):
        payload = modify(lobby, ["match_config", "schema_version"], version)
        assert validate("lobby_snapshot.schema.json", payload) != []
    payload = modify(lobby, ["match_config", "schema_version"])
    assert validate("lobby_snapshot.schema.json", payload) != []


@pytest.mark.parametrize("legacy_option", ["mod_enabled", "plus_mode", "pathless"])
def test_legacy_rule_set_options_are_rejected(validate, legacy_option):
    settings = modify(BASES["settings_default"], [legacy_option], True)
    assert validate("match_settings.schema.json", settings) != []
    lobby = modify(BASES["lobby_basic"], ["match_config", legacy_option], True)
    assert validate("lobby_snapshot.schema.json", lobby) != []


def test_request_join_carries_protocol_version_and_unsupported_version_rejection(protocol):
    rpcs = {rpc["method"]: rpc for rpc in protocol.catalog["rpcs"]}
    join = rpcs["request_join"]
    assert join["declaration"] == (
        "func request_join(player_name: String, protocol_version: int = -1) -> void:"
    )
    assert join["handler_hook"] == "_handle_request_join"
    assert "unsupported_version" in JOIN_REJECTION_CODES
    assert "unsupported_version" in protocol.catalog["join_rejection"]["codes"]
    assert "unsupported_version" not in protocol.catalog["join_rejection"]["transient"]
    assert protocol.catalog["join_rejection"]["transient"] == TRANSIENT_JOIN_CODES
