"""Conformance vector execution and semantic invariant checks.

Every entry in ``docs/protocol/vectors/vectors.json`` becomes its own pytest
case so a broken vector reports its category and name directly. Semantic
invariants that the documented wire protocol requires beyond the structural
JSON Schemas are applied to every structurally valid vector, including
positive vectors. The semantic-only reject allowlist is pinned to its
documented entries and every named rule is exercised in both directions.
"""

from __future__ import annotations

import copy

import pytest

from tests.helpers import (
    EXPECTED_ROOT_SCHEMAS,
    load_bases,
    load_catalog,
    load_vectors,
    modify,
    protocol_contract,
)

VECTORS = load_vectors()
BASES = load_bases()
VECTOR_IDS = [
    f"{index:03d}-{vector.get('category', 'unknown')}-{vector.get('name', 'unnamed')}"
    for index, vector in enumerate(VECTORS)
]
EXPECTED_SEMANTIC_ALLOWLIST = [
    {
        "category": "lobby_snapshot",
        "name": "reject: ready player not seated",
        "rule": "ready_player_ids_subset_of_player_ids",
    },
    {
        "category": "lobby_snapshot",
        "name": "reject: player_ids not ascending",
        "rule": "player_ids_sorted_ascending",
    },
    {
        "category": "lobby_snapshot",
        "name": "reject: ready_player_ids not ascending",
        "rule": "ready_player_ids_sorted_ascending",
    },
]


def test_conformance_vector_categories_match_documented_root_schemas():
    categories = {vector["category"] for vector in VECTORS}
    assert categories == set(EXPECTED_ROOT_SCHEMAS)


def test_conformance_vector_categories_and_names_are_unique():
    keys = [(vector["category"], vector["name"]) for vector in VECTORS]
    assert len(keys) == len(set(keys))


def test_conformance_vectors_cover_accept_and_reject_outcomes():
    outcomes = {vector["normative"] for vector in VECTORS}
    assert outcomes == {"accept", "reject"}


@pytest.mark.parametrize(
    "index,vector",
    list(enumerate(VECTORS)),
    ids=VECTOR_IDS,
)
def test_conformance_vector_matches_normative_outcome(protocol, index, vector):
    errors, _matched = protocol_contract.evaluate_vector(
        index,
        vector,
        protocol.vectors_data["bases"],
        protocol.validators,
        protocol.allowlist,
    )
    assert errors == []


def test_semantic_only_reject_allowlist_is_exact():
    # Every entry is a documented payload-local semantic reject accepted by the
    # structural schema; the list is intentionally closed and explicit.
    catalog = load_catalog()
    assert (
        catalog["schema_validation"]["semantic_only_rejects"]
        == EXPECTED_SEMANTIC_ALLOWLIST
    )


@pytest.mark.parametrize(
    "entry",
    EXPECTED_SEMANTIC_ALLOWLIST,
    ids=lambda entry: f"{entry['category']}/{entry['name']}",
)
def test_allowlisted_vector_executes_through_semantic_rule(protocol, entry):
    index, vector = next(
        (index, item)
        for index, item in enumerate(VECTORS)
        if item["category"] == entry["category"] and item["name"] == entry["name"]
    )
    errors, matched = protocol_contract.evaluate_vector(
        index,
        vector,
        protocol.vectors_data["bases"],
        protocol.validators,
        protocol.allowlist,
    )
    assert errors == []
    assert matched == (entry["category"], entry["name"])
    payload = protocol_contract.materialize_vector(
        protocol.vectors_data["bases"], vector
    )
    assert protocol.validators[entry["category"]].is_valid(payload)
    assert protocol_contract.SEMANTIC_RULES[entry["rule"]](payload) is not None


@pytest.mark.parametrize(
    "name,rule_name",
    [
        ("reject: ready player not seated", "ready_player_ids_subset_of_player_ids"),
        ("reject: player_ids not ascending", "player_ids_sorted_ascending"),
        ("reject: ready_player_ids not ascending", "ready_player_ids_sorted_ascending"),
    ],
)
def test_normative_accept_applies_semantic_invariants(protocol, name, rule_name):
    vector = copy.deepcopy(
        next(
            item
            for item in VECTORS
            if item["category"] == "lobby_snapshot" and item["name"] == name
        )
    )
    vector["normative"] = "accept"
    errors, matched = protocol_contract.evaluate_vector(
        0,
        vector,
        protocol.vectors_data["bases"],
        protocol.validators,
        protocol.allowlist,
    )
    assert matched is None
    assert errors
    assert f"normative accept violates semantic rule {rule_name}" in errors[0]


def test_normative_accept_still_requires_structural_validation(protocol):
    vector = copy.deepcopy(
        next(
            item
            for item in VECTORS
            if item["category"] == "lobby_snapshot"
            and item["name"] == "reject: missing schema_version"
        )
    )
    vector["normative"] = "accept"
    errors, _matched = protocol_contract.evaluate_vector(
        0,
        vector,
        protocol.vectors_data["bases"],
        protocol.validators,
        protocol.allowlist,
    )
    assert errors
    assert "normative accept rejected by schema:" in errors[0]


def test_every_semantic_rule_is_assigned_to_a_category():
    assigned = {
        name
        for names in protocol_contract.CATEGORY_SEMANTIC_RULES.values()
        for name in names
    }
    assert set(protocol_contract.SEMANTIC_RULES) == assigned


def test_semantic_allowlist_rule_accepts_seated_and_rejects_unseated():
    rule = protocol_contract.SEMANTIC_RULES["ready_player_ids_subset_of_player_ids"]
    assert rule({"player_ids": [10, 20], "ready_player_ids": [20]}) is None
    error = rule({"player_ids": [10, 20], "ready_player_ids": [30]})
    assert error is not None
    assert "not seated" in error
    assert rule("not an object") is not None
    assert rule({"player_ids": [], "ready_player_ids": [1]}) is not None


def test_lobby_semantic_rules_accept_documented_ordering_and_names():
    player_ids_rule = protocol_contract.SEMANTIC_RULES[
        "player_ids_sorted_ascending"
    ]
    assert player_ids_rule({"player_ids": []}) is None
    assert player_ids_rule({"player_ids": [2, 10]}) is None
    assert player_ids_rule({"player_ids": [10, 2]}) is not None
    assert player_ids_rule({"player_ids": [10, 10]}) is not None
    assert player_ids_rule({"player_ids": "bad"}) is not None
    assert player_ids_rule("not an object") is not None

    ready_rule = protocol_contract.SEMANTIC_RULES[
        "ready_player_ids_sorted_ascending"
    ]
    assert ready_rule({"ready_player_ids": []}) is None
    assert ready_rule({"ready_player_ids": [10, 30]}) is None
    assert ready_rule({"ready_player_ids": [30, 10]}) is not None
    assert ready_rule({"ready_player_ids": [10, 10]}) is not None
    assert ready_rule({"ready_player_ids": "bad"}) is not None
    assert ready_rule("not an object") is not None

    names_rule = protocol_contract.SEMANTIC_RULES["player_names_match_player_ids"]
    assert (
        names_rule(
            {"player_ids": [10, 20], "player_names": {"10": "A", "20": "B"}}
        )
        is None
    )
    assert (
        names_rule({"player_ids": [10, 20], "player_names": {"10": "A"}})
        is not None
    )
    assert (
        names_rule(
            {
                "player_ids": [10, 20],
                "player_names": {"10": "A", "20": "B", "30": "C"},
            }
        )
        is not None
    )
    assert names_rule({"player_ids": [], "player_names": {}}) is None
    assert names_rule("not an object") is not None


def test_chat_semantic_rules_preserve_system_markers_and_sequence_order():
    system_entry = BASES["chat_journal"][1]
    entry_rule = protocol_contract.SEMANTIC_RULES["chat_entry_system_marker"]
    assert entry_rule(system_entry) is None
    assert entry_rule(BASES["chat_entry"]) is None
    assert entry_rule({**system_entry, "author": "NotSystem"}) is not None
    assert entry_rule({**system_entry, "color": "R"}) is not None
    assert entry_rule("not an object") is not None

    journal = BASES["chat_journal"]
    journal_record_rule = protocol_contract.SEMANTIC_RULES[
        "chat_journal_system_marker"
    ]
    assert journal_record_rule(journal) is None
    bad_journal = copy.deepcopy(journal)
    bad_journal[1]["color"] = "R"
    assert journal_record_rule(bad_journal) is not None
    assert journal_record_rule("not an array") is not None

    sequence_rule = protocol_contract.SEMANTIC_RULES[
        "chat_journal_sequence_ascending"
    ]
    assert sequence_rule(journal) is None
    assert sequence_rule([]) is None
    assert sequence_rule(list(reversed(journal))) is not None
    duplicate = copy.deepcopy(journal)
    duplicate[1]["sequence"] = duplicate[0]["sequence"]
    assert sequence_rule(duplicate) is not None
    assert sequence_rule("not an array") is not None


def test_match_snapshot_semantic_rules_cover_documented_ordering():
    match = BASES["match_play"]
    seats_rule = protocol_contract.SEMANTIC_RULES["seats_sorted_by_peer_id"]
    assert seats_rule(match) is None
    unsorted_seats = modify(
        match, ["seats"], list(reversed(copy.deepcopy(match["seats"])))
    )
    assert seats_rule(unsorted_seats) is not None

    seats_color_rule = protocol_contract.SEMANTIC_RULES["seats_unique_colors"]
    reconnected = modify(
        match,
        ["seats"],
        [
            {"peer_id": 20, "color": "G", "player_name": "Green"},
            {"peer_id": 30, "color": "B", "player_name": "Blue"},
            {"peer_id": 40, "color": "Y", "player_name": "Yellow"},
            {"peer_id": 50, "color": "R", "player_name": "Red"},
        ],
    )
    assert seats_rule(reconnected) is None
    assert seats_color_rule(reconnected) is None
    duplicate_colors = copy.deepcopy(match)
    duplicate_colors["seats"][1]["color"] = duplicate_colors["seats"][0]["color"]
    assert seats_color_rule(duplicate_colors) is not None
    missing_color = copy.deepcopy(match)
    missing_color["seats"][0]["color"] = "X"
    assert seats_color_rule(missing_color) is not None

    waiting_rule = protocol_contract.SEMANTIC_RULES["waiting_sorted_ascending"]
    assert waiting_rule(modify(match, ["waiting"], [10, 20])) is None
    assert waiting_rule(modify(match, ["waiting"], [20, 10])) is not None
    assert waiting_rule(modify(match, ["waiting"], [20, 20])) is not None

    waiting_subset_rule = protocol_contract.SEMANTIC_RULES[
        "waiting_subset_of_seat_peer_ids"
    ]
    assert waiting_subset_rule(modify(match, ["waiting"], [10, 20])) is None
    assert waiting_subset_rule(modify(match, ["waiting"], [99])) is not None

    cells_rule = protocol_contract.SEMANTIC_RULES["board_cells_sorted_by_position"]
    assert cells_rule(match) is None
    unsorted_cells = copy.deepcopy(match)
    unsorted_cells["table"]["board"]["cells"].reverse()
    assert cells_rule(unsorted_cells) is not None
    repeated_position = modify(
        match,
        ["table", "board", "cells"],
        [
            copy.deepcopy(match["table"]["board"]["cells"][0]),
            {
                "position": {"area": "cell", "row": 0, "column": 0},
                "occupants": ["G"],
            },
        ],
    )
    assert cells_rule(repeated_position) is not None

    non_empty_rule = protocol_contract.SEMANTIC_RULES["board_cells_non_empty"]
    assert non_empty_rule(match) is None
    empty_cell = modify(
        match,
        ["table", "board", "cells"],
        [{"position": {"area": "cell", "row": 0, "column": 0}, "occupants": []}],
    )
    assert non_empty_rule(empty_cell) is not None

    occupants_rule = protocol_contract.SEMANTIC_RULES[
        "cell_occupants_sorted_unique"
    ]
    assert occupants_rule(match) is None
    unsorted_occupants = modify(
        match, ["table", "board", "cells", 0, "occupants"], ["R", "G"]
    )
    assert occupants_rule(unsorted_occupants) is not None
    duplicate_occupants = modify(
        match, ["table", "board", "cells", 0, "occupants"], ["R", "R"]
    )
    assert occupants_rule(duplicate_occupants) is not None
    sorted_occupants = modify(
        match, ["table", "board", "cells", 0, "occupants"], ["G", "R"]
    )
    assert occupants_rule(sorted_occupants) is None

    prisoners_rule = protocol_contract.SEMANTIC_RULES["prisoners_sorted_by_color"]
    assert prisoners_rule(match) is None
    reversed_prisoners = modify(
        match,
        ["table", "prisoners"],
        list(reversed(copy.deepcopy(match["table"]["prisoners"]))),
    )
    assert prisoners_rule(reversed_prisoners) is not None

    players_rule = protocol_contract.SEMANTIC_RULES[
        "round_queue_players_seat_order"
    ]
    assert players_rule(match) is None
    wrong_order = modify(
        match,
        ["table", "turn", "round_queue", "players"],
        ["R", "G", "Y", "B"],
    )
    assert players_rule(wrong_order) is not None

    hits_rule = protocol_contract.SEMANTIC_RULES[
        "attack_hit_monsters_match_attack_hits"
    ]
    assert hits_rule(match) is None
    assert hits_rule(modify(match, ["control", "attack_hits"], ["R"])) is not None
    assert (
        hits_rule(
            modify(
                match,
                ["control"],
                {
                    **copy.deepcopy(match["control"]),
                    "attack_hits": ["R"],
                    "attack_hit_monsters": ["worm"],
                },
            )
        )
        is None
    )
