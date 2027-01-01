"""Shared fixtures and helpers for the standalone contract tests.

The expected constants in this module are written from the normative document
and contract inventory, not read from the catalog under test, so the catalog,
schemas, contract scripts and bindings have to agree with an independent
expectation.
"""

from __future__ import annotations

import copy
from dataclasses import dataclass
import json
from pathlib import Path
from typing import Any

from jsonschema import Draft202012Validator

from tests import protocol_contract

ROOT = Path(__file__).resolve().parents[1]
SCHEMA_DIR = ROOT / "docs/protocol/schemas"
CATALOG_PATH = ROOT / "docs/protocol/vectors/catalog.json"
VECTORS_PATH = ROOT / "docs/protocol/vectors/vectors.json"
CATALOG_SCHEMA_PATH = ROOT / "docs/protocol/vectors/catalog.schema.json"
VECTORS_SCHEMA_PATH = ROOT / "docs/protocol/vectors/vectors.schema.json"

SCHEMA_FILES = [
    "chat_entry.schema.json",
    "chat_journal.schema.json",
    "command_request.schema.json",
    "command_result.schema.json",
    "common.schema.json",
    "lobby_snapshot.schema.json",
    "match_control.schema.json",
    "match_settings.schema.json",
    "match_snapshot.schema.json",
    "seat.schema.json",
    "table_snapshot.schema.json",
]
EXPECTED_ROOT_SCHEMAS = protocol_contract.EXPECTED_ROOT_SCHEMAS
EXPECTED_SCHEMA_VERSION = protocol_contract.EXPECTED_SCHEMA_VERSION
EXPECTED_NORMATIVE_DOCUMENT = protocol_contract.EXPECTED_NORMATIVE_DOCUMENT
EXPECTED_PROTOCOL_NAME = "greed-is-not-good"

COLORS = ["R", "G", "B", "Y"]
OPTIONAL_COLORS = [""] + COLORS
DIRECTIONS = ["north", "east", "south", "west"]
FRAGMENT_KINDS = [
    "start",
    "straight",
    "t",
    "cross",
    "worm",
    "abomination",
    "straight_fissure",
    "diagonal_fissure",
    "instability_point",
    "key",
    "gate",
]
MONSTERS = ["", "worm", "abomination"]
CUBE_TYPES = ["heal", "develop"]
DEFEAT_REASONS = ["", "isolated", "stress_limit"]
CONTROL_PHASES = {
    "SETUP_PLACE_START": 0,
    "SETUP_REVEAL_EXIT": 1,
    "PLAY": 2,
    "PLAY_REVEAL_EXIT": 3,
    "PLAY_EXTRA_MOVE_CHOICE": 4,
    "PLAY_EXTRA_MOVE": 5,
    "PLAY_CHOOSE_FALL_LINE": 6,
    "PLAY_FALL_LANDING": 7,
    "PLAY_FALL_PLACE_TILE": 8,
    "PLAY_SCRAMBLE": 9,
    "PLAY_CHOOSE_REPLACEMENT": 10,
    "RESOLVE_MONSTER_ATTACK": 11,
    "PLAY_GREED": 12,
    "RECOVERY": 13,
    "GAME_OVER": 14,
}
ROLL_REASONS = {
    "SCALE_CHECK": 0,
    "MONSTER_ATTACK": 1,
    "TREASURE_SEARCH": 2,
    "GREED_RESIST": 3,
    "RECOVERY_EFFECT": 4,
    "GOLD_CAP": 5,
    "TREASURE_PLACEMENT": 6,
    "TREASURE_PICKUP": 7,
}
ROLL_REASON_NONE = -1
REROLL_POLICY = {"ALLOWED": 0, "FORBIDDEN": 1}
SETTINGS_OPTIONS = ["difficulty", "fragile_t", "level_threat_counts"]
DIFFICULTY_SIDES = [4, 6, 8, 10, 12, 20]
THREAT_KINDS = [
    "worm",
    "abomination",
    "straight_fissure",
    "diagonal_fissure",
    "instability_point",
]
COMMAND_KINDS = [
    "move",
    "stay",
    "replace_fragment",
    "extra_move",
    "end_turn",
    "place_turn_tile",
    "place_start",
    "place_setup_tile",
    "choose_fall_line",
    "choose_fall_landing",
    "scramble",
    "place_fall_tile",
    "claim_key",
    "decline_key",
    "pass_key",
    "resist_greed",
    "confirm_roll",
    "reroll_die",
    "give_recovery_cube",
    "roll_recovery_cube",
]
REJECTION_CODES = [
    "accepted",
    "no_active_match",
    "match_paused",
    "not_seated",
    "stale_match",
    "stale_revision",
    "invalid_command",
    "engine_rejected",
]
JOIN_REJECTION_CODES = [
    "invalid_peer",
    "lobby_full",
    "seat_unavailable",
    "match_started",
    "ambiguous_identity",
    "identity_connected",
    "seat_not_restored",
    "unsupported_version",
]
TRANSIENT_JOIN_CODES = ["identity_connected", "lobby_full", "seat_not_restored"]
EXPECTED_LIMITS = {
    "max_players": 4,
    "min_players": 4,
    "chat_max_chars": 500,
    "chat_max_entries": 50,
    "player_name_max_chars": 24,
    "max_request_outcomes": 64,
    "reconnect_attempts": 5,
    "reconnect_delay_seconds": 2.0,
}
EXPECTED_TRANSPORT = {
    "default_port": 9999,
    "default_max_clients": 4,
    "tls_ca_env": "GREED_TLS_CA",
    "auth_timeout_seconds": 5.0,
    "auth_max_token_bytes": 256,
    "empty_match_grace_seconds": 120.0,
    "system_author": "Система",
}
EXPECTED_NETWORK_PATHS = {
    "ROOT": "Game",
    "NETWORK": "Game/Network",
    "LOBBY": "Game/Network/Lobby",
    "MATCH_SESSION": "Game/Network/MatchSession",
    "NETWORK_RELATIVE": "Network",
    "LOBBY_RELATIVE": "Network/Lobby",
    "MATCH_SESSION_RELATIVE": "Network/MatchSession",
    "LOBBY_FROM_NETWORK": "Lobby",
    "MATCH_SESSION_FROM_NETWORK": "MatchSession",
    "LOBBY_SIBLING": "../Lobby",
    "MATCH_SESSION_SIBLING": "../MatchSession",
    "MATCH_SESSION_FROM_LOBBY": "../MatchSession",
    "LOBBY_FROM_MATCH_SESSION": "../Lobby",
}
EXPECTED_LOBBY_FIELDS = [
    "schema_version",
    "revision",
    "config_revision",
    "lobby_cycle",
    "player_ids",
    "ready_player_ids",
    "player_names",
    "match_config",
    "locked_options",
]
EXPECTED_MATCH_SNAPSHOT_FIELDS = [
    "schema_version",
    "table",
    "match_id",
    "state_revision",
    "local_color",
    "control",
    "seats",
    "waiting",
]
EXPECTED_CHAT_ENTRY_FIELDS = [
    "sequence",
    "timestamp",
    "author",
    "text",
    "system",
    "color",
]
EXPECTED_SEAT_FIELDS = ["peer_id", "color", "player_name"]
EXPECTED_TABLE_SNAPSHOT_FIELDS = [
    "board",
    "prisoners",
    "level",
    "turn",
    "gold",
    "artifacts",
]
EXPECTED_MATCH_SETTINGS_FIELDS = [
    "schema_version",
    "difficulty_sides",
    "fragile_t",
    "victory_artifact_target",
    "level_threat_counts",
]
EXPECTED_COMMAND_REQUEST_FIELDS = [
    "match_id",
    "state_revision",
    "request_id",
    "kind",
]
EXPECTED_COMMAND_RESULT_FIELDS = [
    "match_id",
    "authoritative_match_id",
    "request_id",
    "kind",
    "accepted",
    "code",
    "state_revision",
]
EXPECTED_CONTROL_REQUIRED_FIELDS = [
    "phase",
    "active_color",
    "roll_owner",
    "roll_reason",
    "roll_monster",
    "roll_color",
    "can_end_turn",
    "can_stay",
    "can_resist_greed",
    "can_extra_move",
    "victory_threshold",
    "initial_stress_limit",
    "recovery_can_give",
    "recovery_give_targets",
    "setup_index",
    "remaining_exits",
    "targets",
    "key_offers",
    "claim_key_color",
    "key_pickup_decision",
    "attack_hits",
    "attack_hit_monsters",
    "attack_monster",
    "moved_this_turn",
    "recovery_order",
    "recovery_round",
    "recovery_heal",
    "recovery_develop",
    "recovery_active_color",
    "victory",
    "defeat_reason",
    "revision",
    "result_verdict",
    "result_summary",
    "available_actions",
    "pending_tile_rotations",
]
EXPECTED_CONTROL_OPTIONAL_FIELDS = ["pending_tile", "pending_roll"]
EXPECTED_RPC_METHODS = [
    "request_join",
    "request_lobby_ready",
    "request_setting",
    "request_finish_match",
    "request_abort_match",
    "request_chat",
    "apply_lobby_snapshot",
    "apply_chat",
    "reject_join",
    "submit_command",
    "apply_snapshot",
    "end_match",
    "command_result",
]
EXPECTED_LOBBY_RPC_METHODS = EXPECTED_RPC_METHODS[:9]
EXPECTED_MATCH_RPC_METHODS = EXPECTED_RPC_METHODS[9:]
RPC_SCRIPT_BY_NODE_KEY = {
    "lobby_contract.gd": "LOBBY",
    "match_session_contract.gd": "MATCH_SESSION",
}


class _Missing:
    """Sentinel that removes a dictionary key or list item."""


MISSING = _Missing()


def modify(base: Any, path: list[Any], value: Any = MISSING) -> Any:
    """Return a deep copy of base with one value changed or removed."""
    payload = copy.deepcopy(base)
    target = payload
    for key in path[:-1]:
        target = target[key]
    last = path[-1]
    if isinstance(value, _Missing):
        del target[last]
    else:
        target[last] = copy.deepcopy(value)
    return payload


def load_json(path: Path) -> Any:
    """Load one UTF-8 JSON document."""
    return json.loads(path.read_text(encoding="utf-8"))


def load_catalog() -> dict[str, Any]:
    """Load the machine-readable catalog."""
    return load_json(CATALOG_PATH)


def load_vectors_data() -> dict[str, Any]:
    """Load the conformance vector document."""
    return load_json(VECTORS_PATH)


def load_vectors() -> list[dict[str, Any]]:
    """Return the conformance vector list."""
    return load_vectors_data()["vectors"]


def load_bases() -> dict[str, Any]:
    """Return the conformance vector base payloads."""
    return load_vectors_data()["bases"]


@dataclass
class ProtocolContext:
    """Loaded schema registry and catalog validation context."""

    root: Path
    schemas: dict[str, Any]
    registry: Any
    resources: dict[str, Any]
    catalog: dict[str, Any]
    vectors_data: dict[str, Any]
    root_schemas: dict[str, str]
    allowlist: dict[tuple[str, str], str]
    validators: dict[str, Draft202012Validator]


def build_protocol_context() -> ProtocolContext:
    """Load every protocol schema, catalog and vector document once."""
    schemas, registry, resources = protocol_contract.load_schemas(ROOT / "docs/protocol/schemas")
    catalog = load_catalog()
    vectors_data = load_vectors_data()
    errors: list[str] = []
    allowlist = protocol_contract.validate_allowlist(
        catalog, EXPECTED_ROOT_SCHEMAS, errors
    )
    validators = protocol_contract.build_validators(
        EXPECTED_ROOT_SCHEMAS, schemas, registry, errors
    )
    assert not errors, errors
    return ProtocolContext(
        root=ROOT,
        schemas=schemas,
        registry=registry,
        resources=resources,
        catalog=catalog,
        vectors_data=vectors_data,
        root_schemas=EXPECTED_ROOT_SCHEMAS,
        allowlist=allowlist,
        validators=validators,
    )


def validation_errors(
    context: ProtocolContext,
    schema_name: str,
    payload: Any,
    pointer: str | None = None,
) -> list[str]:
    """Validate a payload against one schema or a JSON pointer inside it."""
    if pointer is None:
        schema = context.schemas[schema_name]
    else:
        schema = {
            "$ref": f"{protocol_contract.SCHEMA_BASE_URI}{schema_name}#{pointer}"
        }
    validator = Draft202012Validator(schema, registry=context.registry)
    return [error.message for error in validator.iter_errors(payload)]
