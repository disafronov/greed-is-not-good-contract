"""Conformance vector execution and semantic allowlist checks.

Every entry in ``docs/protocol/vectors/vectors.json`` becomes its own pytest
case so a broken vector reports its category and name directly. The semantic
allowlist is pinned to exactly one documented entry and its named rule is
exercised in both directions, so a renamed rule or an accidentally broadened
allowlist fails loudly instead of hiding a schema gap.
"""

from __future__ import annotations

import pytest

from tests.helpers import (
    EXPECTED_ROOT_SCHEMAS,
    load_catalog,
    load_vectors,
    protocol_contract,
)

VECTORS = load_vectors()
VECTOR_IDS = [
    f"{index:03d}-{vector.get('category', 'unknown')}-{vector.get('name', 'unnamed')}"
    for index, vector in enumerate(VECTORS)
]


def test_conformance_vector_count_is_155():
    assert len(VECTORS) == 155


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
    # The catalog allowlist is intentionally one documented semantic-only reject.
    catalog = load_catalog()
    assert catalog["schema_validation"]["semantic_only_rejects"] == [
        {
            "category": "lobby_snapshot",
            "name": "reject: ready player not seated",
            "rule": "ready_player_ids_subset_of_player_ids",
        }
    ]


def test_semantic_allowlist_rule_accepts_seated_and_rejects_unseated():
    rule = protocol_contract.check_semantic_ready_player_ids_subset_of_player_ids
    assert rule({"player_ids": [10, 20], "ready_player_ids": [20]}) is None
    error = rule({"player_ids": [10, 20], "ready_player_ids": [30]})
    assert error is not None
    assert "not seated" in error
    assert rule("not an object") is not None
    assert rule({"player_ids": [], "ready_player_ids": [1]}) is not None


def test_allowlisted_vector_executes_through_semantic_rule(protocol):
    index, vector = next(
        (index, item)
        for index, item in enumerate(VECTORS)
        if item["category"] == "lobby_snapshot"
        and item["name"] == "reject: ready player not seated"
    )
    errors, matched = protocol_contract.evaluate_vector(
        index,
        vector,
        protocol.vectors_data["bases"],
        protocol.validators,
        protocol.allowlist,
    )
    assert errors == []
    assert matched == ("lobby_snapshot", "reject: ready player not seated")
    payload = protocol_contract.materialize_vector(
        protocol.vectors_data["bases"], vector
    )
    assert protocol.validators["lobby_snapshot"].is_valid(payload)
    assert protocol_contract.SEMANTIC_RULES[
        protocol.allowlist[matched]
    ](payload) is not None
