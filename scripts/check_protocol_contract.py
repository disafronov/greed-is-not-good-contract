#!/usr/bin/env python3
"""Validate the normative protocol JSON Schemas and conformance vectors.

This is an independent contract check: it reads only docs/protocol/ and needs
no Godot runtime, so it can run in CI and against a future standalone contract
repository. Dependencies are pinned by the caller (jsonschema==4.26.0 and
referencing==0.37.0); the check never downloads anything from Godot tests.

Checks performed:
- every schema document is a valid JSON Schema draft 2020-12 document;
- every $ref in every schema resolves through the local schema registry;
- every vector in a documented category is materialized from its base and
  RFC 7386 merge patch (or its own payload), including vectors that carry an
  authorization peer_id, and is structurally validated by its category schema;
- normative accept vectors pass their schema;
- normative reject vectors are rejected by their schema, except for the exact
  semantic-only allowlist documented in catalog.json under
  schema_validation.semantic_only_rejects, whose named semantic rule must
  reject the payload.
"""

from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path
import sys
from typing import Any

from jsonschema import Draft202012Validator
from referencing import Registry, Resource
from referencing.jsonschema import DRAFT202012

SCHEMA_BASE_URI = "https://local.test/protocol/schemas/"
EXPECTED_ROOT_SCHEMAS = {
    "lobby_snapshot": "lobby_snapshot.schema.json",
    "match_settings": "match_settings.schema.json",
    "match_snapshot": "match_snapshot.schema.json",
    "chat_entry": "chat_entry.schema.json",
    "chat_journal": "chat_journal.schema.json",
    "command_request": "command_request.schema.json",
    "command_result": "command_result.schema.json",
}


def check_semantic_ready_player_ids_subset_of_player_ids(
    payload: Any,
) -> str | None:
    """Return an error when ready_player_ids is not a subset of player_ids."""
    if not isinstance(payload, dict):
        return "lobby snapshot is not an object"
    player_ids = payload.get("player_ids")
    ready_player_ids = payload.get("ready_player_ids")
    if not isinstance(player_ids, list) or not isinstance(ready_player_ids, list):
        return "player_ids and ready_player_ids must be arrays"
    unknown = [value for value in ready_player_ids if value not in player_ids]
    if unknown:
        return f"ready_player_ids not seated: {unknown}"
    return None


SEMANTIC_RULES = {
    "ready_player_ids_subset_of_player_ids": (
        check_semantic_ready_player_ids_subset_of_player_ids
    ),
}


def parse_args() -> argparse.Namespace:
    """Parse the optional repository root override."""
    parser = argparse.ArgumentParser(
        description="Validate protocol schemas and conformance vectors."
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parents[1],
        help="repository root containing docs/protocol",
    )
    return parser.parse_args()


def load_json(path: Path) -> Any:
    """Load one UTF-8 JSON document."""
    return json.loads(path.read_text(encoding="utf-8"))


def merge_patch(target: Any, patch: Any) -> Any:
    """Apply an RFC 7386 JSON Merge Patch."""
    if not isinstance(patch, dict):
        return copy.deepcopy(patch)
    result = copy.deepcopy(target) if isinstance(target, dict) else {}
    for key, value in patch.items():
        if value is None:
            result.pop(key, None)
        else:
            result[key] = merge_patch(result.get(key), value)
    return result


def materialize_vector(bases: dict[str, Any], vector: dict[str, Any]) -> Any:
    """Materialize one vector payload from its base and patch or own payload."""
    if "payload" in vector:
        return copy.deepcopy(vector["payload"])
    base_name = vector.get("base")
    if base_name not in bases:
        raise ValueError(f"unknown base: {base_name!r}")
    value = copy.deepcopy(bases[base_name])
    if "patch" in vector:
        value = merge_patch(value, vector["patch"])
    return value


def collect_refs(value: Any) -> list[str]:
    """Collect every $ref string in a schema document."""
    refs: list[str] = []
    if isinstance(value, dict):
        for key, item in value.items():
            if key == "$ref" and isinstance(item, str):
                refs.append(item)
            else:
                refs.extend(collect_refs(item))
    elif isinstance(value, list):
        for item in value:
            refs.extend(collect_refs(item))
    return refs


def load_schemas(schema_dir: Path) -> tuple[dict[str, Any], Registry, dict[str, Resource]]:
    """Load schemas and build a local registry with deterministic URIs."""
    schemas: dict[str, Any] = {}
    resources: dict[str, Resource] = {}
    registry_resources: list[tuple[str, Resource]] = []
    for path in sorted(schema_dir.glob("*.json")):
        data = load_json(path)
        if not isinstance(data, dict):
            raise ValueError(f"schema is not an object: {path.name}")
        uri = SCHEMA_BASE_URI + path.name
        data["$id"] = uri
        resource = Resource.from_contents(data, default_specification=DRAFT202012)
        schemas[path.name] = data
        resources[path.name] = resource
        registry_resources.append((uri, resource))
        registry_resources.append((path.name, resource))
    return schemas, Registry().with_resources(registry_resources), resources


def validate_schema_documents(
    schemas: dict[str, Any], resources: dict[str, Resource], errors: list[str]
) -> int:
    """Check draft 2020-12 validity and resolve every reference."""
    checked_refs = 0
    registry = Registry().with_resources(
        [(SCHEMA_BASE_URI + name, resource) for name, resource in resources.items()]
    )
    for name, schema in schemas.items():
        try:
            Draft202012Validator.check_schema(schema)
        except Exception as exc:  # noqa: BLE001 - report the schema failure
            errors.append(f"schema {name}: invalid draft 2020-12 schema: {exc}")
            continue
        resolver = registry.resolver_with_root(resources[name])
        for ref in collect_refs(schema):
            checked_refs += 1
            try:
                resolver.lookup(ref)
            except Exception as exc:  # noqa: BLE001 - report unresolved ref
                errors.append(f"schema {name}: unresolved $ref {ref!r}: {exc}")
    return checked_refs


def validate_allowlist(
    catalog: dict[str, Any], root_schemas: dict[str, str], errors: list[str]
) -> dict[tuple[str, str], str]:
    """Parse and validate the documented semantic-only reject allowlist."""
    allowlist: dict[tuple[str, str], str] = {}
    section = catalog.get("schema_validation")
    if not isinstance(section, dict):
        errors.append("catalog.json: missing schema_validation object")
        return allowlist
    entries = section.get("semantic_only_rejects")
    if not isinstance(entries, list):
        errors.append("catalog.json: schema_validation.semantic_only_rejects must be a list")
        return allowlist
    for index, entry in enumerate(entries):
        if not isinstance(entry, dict):
            errors.append(
                "catalog.json: semantic_only_rejects[%d] must be an object" % index
            )
            continue
        category = entry.get("category")
        name = entry.get("name")
        rule = entry.get("rule")
        if not isinstance(category, str) or not isinstance(name, str):
            errors.append(
                "catalog.json: semantic_only_rejects[%d] needs string category and name"
                % index
            )
            continue
        if category not in root_schemas:
            errors.append(
                "catalog.json: semantic_only_rejects[%d] unknown category %r"
                % (index, category)
            )
            continue
        if rule not in SEMANTIC_RULES:
            errors.append(
                "catalog.json: semantic_only_rejects[%d] unknown rule %r"
                % (index, rule)
            )
            continue
        key = (category, name)
        if key in allowlist:
            errors.append(
                "catalog.json: duplicate semantic_only_rejects entry %s/%s"
                % (category, name)
            )
            continue
        allowlist[key] = rule
    return allowlist


def validate_vectors(
    root: Path,
    root_schemas: dict[str, str],
    schemas: dict[str, Any],
    registry: Registry,
    allowlist: dict[tuple[str, str], str],
    errors: list[str],
) -> tuple[int, int, int]:
    """Validate every vector; return counts for vectors, accepts and rejects."""
    vectors_path = root / "docs/protocol/vectors/vectors.json"
    vector_data = load_json(vectors_path)
    bases = vector_data.get("bases")
    vectors = vector_data.get("vectors")
    if not isinstance(bases, dict) or not isinstance(vectors, list):
        errors.append("vectors.json: missing bases object or vectors array")
        return 0, 0, 0

    validators: dict[str, Draft202012Validator] = {}
    for category, schema_name in root_schemas.items():
        if schema_name not in schemas:
            errors.append(f"catalog.json: missing schema file {schema_name}")
            continue
        validators[category] = Draft202012Validator(
            schemas[schema_name], registry=registry
        )

    accept_count = 0
    reject_count = 0
    seen_allowlist: set[tuple[str, str]] = set()
    for index, vector in enumerate(vectors):
        if not isinstance(vector, dict):
            errors.append(f"vectors.json[{index}]: vector is not an object")
            continue
        category = vector.get("category")
        name = vector.get("name")
        normative = vector.get("normative")
        if not isinstance(category, str):
            errors.append(f"vectors.json[{index}]: missing string category")
            continue
        if category not in root_schemas:
            errors.append(
                f"vectors.json[{index}]: unknown category {category!r}"
            )
            continue
        if not isinstance(name, str):
            errors.append(f"vectors.json[{index}]: missing string name")
            continue
        if normative not in ("accept", "reject"):
            errors.append(
                f"vectors.json[{index}]: invalid normative {normative!r}"
            )
            continue
        validator = validators.get(category)
        if validator is None:
            continue
        try:
            payload = materialize_vector(bases, vector)
        except ValueError as exc:
            errors.append(f"vector {category}/{name}: {exc}")
            continue
        schema_accepts = not list(validator.iter_errors(payload))
        if normative == "accept":
            accept_count += 1
            if not schema_accepts:
                schema_errors = list(validator.iter_errors(payload))
                message = schema_errors[0].message if schema_errors else "unknown error"
                errors.append(
                    f"vector {category}/{name}: normative accept rejected by schema: "
                    f"{message}"
                )
            continue
        reject_count += 1
        key = (category, name)
        if schema_accepts:
            if key not in allowlist:
                errors.append(
                    f"vector {category}/{name}: normative reject accepted by schema "
                    "and absent from schema_validation.semantic_only_rejects"
                )
                continue
            rule_name = allowlist[key]
            semantic_error = SEMANTIC_RULES[rule_name](payload)
            if semantic_error is None:
                errors.append(
                    f"vector {category}/{name}: semantic rule {rule_name} "
                    "accepted a normative reject"
                )
            else:
                seen_allowlist.add(key)
        elif key in allowlist:
            seen_allowlist.add(key)
            errors.append(
                f"vector {category}/{name}: allowlisted semantic-only reject "
                "is already rejected by its schema"
            )
    for category, name in sorted(set(allowlist) - seen_allowlist):
        errors.append(
            f"allowlist entry {category}/{name}: no matching normative reject "
            "accepted by its schema"
        )
    return len(vectors), accept_count, reject_count


def main() -> int:
    """Run the complete protocol contract check."""
    args = parse_args()
    root = args.root.resolve()
    docs_dir = root / "docs/protocol"
    schema_dir = docs_dir / "schemas"
    catalog_path = docs_dir / "vectors/catalog.json"
    errors: list[str] = []
    catalog = load_json(catalog_path)
    if not isinstance(catalog, dict):
        print("catalog.json: document is not an object", file=sys.stderr)
        return 1
    section = catalog.get("schema_validation")
    root_schemas = (
        section.get("root_schemas", {})
        if isinstance(section, dict) and isinstance(section.get("root_schemas"), dict)
        else {}
    )
    if root_schemas != EXPECTED_ROOT_SCHEMAS:
        errors.append(
            "catalog.json: schema_validation.root_schemas must match the "
            "documented category mapping"
        )
    root_schemas = EXPECTED_ROOT_SCHEMAS
    try:
        schemas, registry, resources = load_schemas(schema_dir)
    except Exception as exc:  # noqa: BLE001 - report load failure
        print(f"failed to load schemas: {exc}", file=sys.stderr)
        return 1
    checked_refs = validate_schema_documents(schemas, resources, errors)
    allowlist = validate_allowlist(catalog, root_schemas, errors)

    total_vectors, accepts, rejects = validate_vectors(
        root, root_schemas, schemas, registry, allowlist, errors
    )
    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        print(
            f"protocol contract check failed: {len(errors)} error(s), "
            f"{total_vectors} vectors checked",
            file=sys.stderr,
        )
        return 1
    print(
        f"protocol contract check passed: {len(schemas)} schemas, "
        f"{checked_refs} refs, {total_vectors} vectors "
        f"({accepts} accept, {rejects} reject), "
        f"{len(allowlist)} semantic-only reject(s)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
