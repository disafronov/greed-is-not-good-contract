"""Pytest fixtures for the standalone contract regression suite."""

from __future__ import annotations

import pytest

from tests.helpers import (
    build_protocol_context,
    run_godot_check,
    validation_errors,
)


@pytest.fixture(scope="session")
def protocol():
    """Return the loaded schemas, registry, catalog and vectors."""
    return build_protocol_context()


@pytest.fixture(scope="session")
def validate(protocol):
    """Return a helper validating a payload against a schema or pointer."""

    def _validate(schema_name, payload, pointer=None):
        return validation_errors(protocol, schema_name, payload, pointer)

    return _validate


@pytest.fixture(scope="session")
def validate_common(validate):
    """Return a helper validating a payload against a common $defs entry."""

    def _validate_common(definition, payload):
        return validate("common.schema.json", payload, f"/$defs/{definition}")

    return _validate_common


@pytest.fixture(scope="session")
def godot_check(tmp_path_factory):
    """Execute the isolated headless Godot contract probe once."""
    return run_godot_check(tmp_path_factory.mktemp("godot-contract-check"))
