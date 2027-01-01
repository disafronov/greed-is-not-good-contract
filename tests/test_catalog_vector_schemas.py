"""Standard JSON Schema validation for the catalog and vector documents."""

from __future__ import annotations

import copy

import pytest
from jsonschema import Draft202012Validator

from tests.helpers import (
    CATALOG_PATH,
    CATALOG_SCHEMA_PATH,
    VECTORS_PATH,
    VECTORS_SCHEMA_PATH,
    load_json,
)

CATALOG = load_json(CATALOG_PATH)
VECTORS_DOCUMENT = load_json(VECTORS_PATH)


def _load_schema(path):
    schema = load_json(path)
    assert isinstance(schema, dict), path.name
    assert schema.get("$schema") == "https://json-schema.org/draft/2020-12/schema"
    Draft202012Validator.check_schema(schema)
    return schema


CATALOG_SCHEMA = _load_schema(CATALOG_SCHEMA_PATH)
VECTORS_SCHEMA = _load_schema(VECTORS_SCHEMA_PATH)


@pytest.mark.parametrize(
    "schema_path", [CATALOG_SCHEMA_PATH, VECTORS_SCHEMA_PATH], ids=lambda p: p.name
)
def test_meta_schema_is_valid_draft_2020_12_with_internal_refs(schema_path):
    schema = _load_schema(schema_path)
    assert "$id" in schema


def test_catalog_document_matches_catalog_schema():
    validator = Draft202012Validator(CATALOG_SCHEMA)
    assert list(validator.iter_errors(CATALOG)) == []


def test_vectors_document_matches_vectors_schema():
    validator = Draft202012Validator(VECTORS_SCHEMA)
    assert list(validator.iter_errors(VECTORS_DOCUMENT)) == []


def _catalog_mutations():
    def missing_top_level(document):
        del document["rpcs"]

    def extra_top_level(document):
        document["extra"] = True

    def malformed_audit_revision(document):
        document["protocol"]["audit_revision"] = "not-a-sha"

    def wrong_limit_type(document):
        document["limits"]["max_players"] = "four"

    def rpc_missing_declaration(document):
        del document["rpcs"][0]["declaration"]

    def rpc_bad_direction(document):
        document["rpcs"][0]["direction"] = "server_to_server"

    return [
        pytest.param(missing_top_level, (), id="catalog-missing-section"),
        pytest.param(extra_top_level, (), id="catalog-extra-section"),
        pytest.param(
            malformed_audit_revision,
            ("protocol", "audit_revision"),
            id="catalog-malformed-audit-revision",
        ),
        pytest.param(
            wrong_limit_type, ("limits", "max_players"), id="catalog-wrong-limit-type"
        ),
        pytest.param(
            rpc_missing_declaration,
            ("rpcs", 0),
            id="catalog-rpc-missing-declaration",
        ),
        pytest.param(
            rpc_bad_direction, ("rpcs", 0, "direction"), id="catalog-rpc-bad-direction"
        ),
    ]


@pytest.mark.parametrize("mutate,expected_path", _catalog_mutations())
def test_catalog_schema_rejects_malformed_documents(mutate, expected_path):
    document = copy.deepcopy(CATALOG)
    mutate(document)
    errors = list(Draft202012Validator(CATALOG_SCHEMA).iter_errors(document))
    assert errors
    assert expected_path in [tuple(error.path) for error in errors]


def _vector_mutations():
    def missing_top_level(document):
        del document["bases"]

    def vector_without_base_or_payload(document):
        vector = document["vectors"][0]
        vector.pop("base", None)
        vector.pop("payload", None)

    def vector_with_base_and_payload(document):
        vector = document["vectors"][0]
        vector["payload"] = {}

    def vector_invalid_normative(document):
        document["vectors"][0]["normative"] = "maybe"

    def vector_extra_property(document):
        document["vectors"][0]["unexpected"] = True

    def vector_bad_category(document):
        document["vectors"][0]["category"] = "unknown_category"

    return [
        pytest.param(missing_top_level, (), id="vectors-missing-section"),
        pytest.param(
            vector_without_base_or_payload,
            ("vectors", 0),
            id="vector-without-source",
        ),
        pytest.param(
            vector_with_base_and_payload,
            ("vectors", 0),
            id="vector-with-both-sources",
        ),
        pytest.param(
            vector_invalid_normative,
            ("vectors", 0, "normative"),
            id="vector-invalid-normative",
        ),
        pytest.param(
            vector_extra_property,
            ("vectors", 0),
            id="vector-extra-property",
        ),
        pytest.param(
            vector_bad_category,
            ("vectors", 0, "category"),
            id="vector-bad-category",
        ),
    ]


@pytest.mark.parametrize("mutate,expected_path", _vector_mutations())
def test_vectors_schema_rejects_malformed_documents(mutate, expected_path):
    document = copy.deepcopy(VECTORS_DOCUMENT)
    mutate(document)
    errors = list(Draft202012Validator(VECTORS_SCHEMA).iter_errors(document))
    assert errors
    assert expected_path in [tuple(error.path) for error in errors]
