"""Validation helpers for protocol schemas, catalog and conformance vectors.

The pytest suite uses these helpers for structural schema checks, catalog
consistency and conformance vectors. The module is intentionally pure Python
and needs no Godot runtime.
"""

from __future__ import annotations

import copy
import json
from pathlib import Path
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
EXPECTED_SCHEMA_VERSION = 3
EXPECTED_NORMATIVE_DOCUMENT = "docs/protocol.md"
CONTROL_OPTIONAL_FIELDS = ["pending_tile", "pending_roll"]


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


def validate_schema_document(
    name: str,
    schema: Any,
    resources: dict[str, Resource],
    registry: Registry | None = None,
) -> tuple[int, list[str]]:
    """Validate one schema document and resolve its references."""
    errors: list[str] = []
    checked_refs = 0
    try:
        Draft202012Validator.check_schema(schema)
    except Exception as exc:  # noqa: BLE001 - report the schema failure
        errors.append(f"schema {name}: invalid draft 2020-12 schema: {exc}")
        return checked_refs, errors
    if registry is None:
        registry = Registry().with_resources(
            [(SCHEMA_BASE_URI + resource_name, resource) for resource_name, resource in resources.items()]
        )
    resolver = registry.resolver_with_root(resources[name])
    for ref in collect_refs(schema):
        checked_refs += 1
        try:
            resolver.lookup(ref)
        except Exception as exc:  # noqa: BLE001 - report unresolved ref
            errors.append(f"schema {name}: unresolved $ref {ref!r}: {exc}")
    return checked_refs, errors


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


def build_validators(
    root_schemas: dict[str, str],
    schemas: dict[str, Any],
    registry: Registry,
    errors: list[str],
) -> dict[str, Draft202012Validator]:
    """Build category validators from the documented root schema mapping."""
    validators: dict[str, Draft202012Validator] = {}
    for category, schema_name in root_schemas.items():
        if schema_name not in schemas:
            errors.append(f"catalog.json: missing schema file {schema_name}")
            continue
        validators[category] = Draft202012Validator(
            schemas[schema_name], registry=registry
        )
    return validators


def evaluate_vector(
    index: int,
    vector: Any,
    bases: dict[str, Any],
    validators: dict[str, Draft202012Validator],
    allowlist: dict[tuple[str, str], str],
) -> tuple[list[str], tuple[str, str] | None]:
    """Validate one vector and return its errors and matched allowlist key."""
    errors: list[str] = []
    if not isinstance(vector, dict):
        errors.append(f"vectors.json[{index}]: vector is not an object")
        return errors, None
    category = vector.get("category")
    name = vector.get("name")
    normative = vector.get("normative")
    if not isinstance(category, str):
        errors.append(f"vectors.json[{index}]: missing string category")
        return errors, None
    if category not in validators:
        errors.append(f"vectors.json[{index}]: unknown category {category!r}")
        return errors, None
    if not isinstance(name, str):
        errors.append(f"vectors.json[{index}]: missing string name")
        return errors, None
    if normative not in ("accept", "reject"):
        errors.append(f"vectors.json[{index}]: invalid normative {normative!r}")
        return errors, None
    validator = validators[category]
    try:
        payload = materialize_vector(bases, vector)
    except ValueError as exc:
        errors.append(f"vector {category}/{name}: {exc}")
        return errors, None
    try:
        schema_errors = list(validator.iter_errors(payload))
    except Exception as exc:  # noqa: BLE001 - report broken schema validation
        errors.append(
            f"vector {category}/{name}: schema validation failed: {exc}"
        )
        return errors, None
    schema_accepts = not schema_errors
    if normative == "accept":
        if not schema_accepts:
            message = schema_errors[0].message if schema_errors else "unknown error"
            errors.append(
                f"vector {category}/{name}: normative accept rejected by schema: "
                f"{message}"
            )
        return errors, None
    # A normative reject must be rejected structurally unless it is named in
    # the exact semantic-only allowlist; the named rule must still reject it.
    key = (category, name)
    if schema_accepts:
        if key not in allowlist:
            errors.append(
                f"vector {category}/{name}: normative reject accepted by schema "
                "and absent from schema_validation.semantic_only_rejects"
            )
            return errors, None
        rule_name = allowlist[key]
        semantic_error = SEMANTIC_RULES[rule_name](payload)
        if semantic_error is None:
            errors.append(
                f"vector {category}/{name}: semantic rule {rule_name} "
                "accepted a normative reject"
            )
        return errors, key
    if key in allowlist:
        errors.append(
            f"vector {category}/{name}: allowlisted semantic-only reject "
            "is already rejected by its schema"
        )
        return errors, key
    return errors, None


def expect_equal(actual: Any, expected: Any, label: str, errors: list[str]) -> None:
    """Compare two catalog or schema values and record a mismatch."""
    if actual != expected:
        errors.append(f"{label}: {actual!r} does not match {expected!r}")


def expect_sorted_strings(
    actual: Any, expected: Any, label: str, errors: list[str]
) -> None:
    """Compare two string collections without depending on their order."""
    if not isinstance(actual, list) or not isinstance(expected, list):
        errors.append(f"{label}: both values must be arrays")
        return
    if any(not isinstance(value, str) for value in actual):
        errors.append(f"{label}: expected only string values, got {actual!r}")
        return
    if any(not isinstance(value, str) for value in expected):
        errors.append(f"{label}: expected only string values, got {expected!r}")
        return
    if sorted(actual) != sorted(expected):
        errors.append(f"{label}: {actual!r} does not match {expected!r}")


def expect_sorted_ints(actual: Any, expected: Any, label: str, errors: list[str]) -> None:
    """Compare two integer collections without depending on their order."""
    if not isinstance(actual, list) or not isinstance(expected, list):
        errors.append(f"{label}: both values must be arrays")
        return
    if any(
        isinstance(value, bool) or not isinstance(value, int)
        for value in actual + expected
    ):
        errors.append(f"{label}: expected only integer values")
        return
    if sorted(actual) != sorted(expected):
        errors.append(f"{label}: {actual!r} does not match {expected!r}")


def validate_catalog_metadata(
    root: Path, catalog: dict[str, Any], errors: list[str]
) -> None:
    """Check catalog metadata and the normative document reference."""
    protocol = catalog.get("protocol")
    if not isinstance(protocol, dict):
        errors.append("catalog.json: missing protocol object")
        return
    expect_equal(
        protocol.get("normative_document"),
        EXPECTED_NORMATIVE_DOCUMENT,
        "catalog.json: protocol.normative_document",
        errors,
    )
    if isinstance(protocol.get("normative_document"), str):
        if not (root / protocol["normative_document"]).is_file():
            errors.append(
                f"catalog.json: normative document {protocol['normative_document']!r} "
                "does not exist"
            )
    expect_equal(
        protocol.get("schema_version"),
        EXPECTED_SCHEMA_VERSION,
        "catalog.json: protocol.schema_version",
        errors,
    )


def validate_catalog_enums(
    catalog: dict[str, Any], schemas: dict[str, Any], errors: list[str]
) -> None:
    """Check the catalog enums against the shared schema definitions."""
    enums = catalog.get("enums")
    if not isinstance(enums, dict):
        errors.append("catalog.json: missing enums object")
        return
    common = schemas.get("common.schema.json")
    defs = common.get("$defs") if isinstance(common, dict) else None
    if not isinstance(defs, dict):
        errors.append("common.schema.json: missing $defs object")
        return

    def schema_enum(name: str) -> Any:
        definition = defs.get(name)
        return definition.get("enum") if isinstance(definition, dict) else None

    colors = enums.get("colors")
    expect_equal(schema_enum("color"), colors, "common.schema.json: color enum", errors)
    if isinstance(colors, list):
        expect_equal(
            schema_enum("optionalColor"),
            [""] + colors,
            "common.schema.json: optionalColor enum",
            errors,
        )
    expect_equal(
        schema_enum("direction"),
        enums.get("directions"),
        "common.schema.json: direction enum",
        errors,
    )
    expect_equal(
        schema_enum("monster"),
        enums.get("monsters"),
        "common.schema.json: monster enum",
        errors,
    )
    expect_equal(
        schema_enum("cubeType"),
        enums.get("cube_types"),
        "common.schema.json: cubeType enum",
        errors,
    )
    expect_equal(
        schema_enum("defeatReason"),
        enums.get("defeat_reasons"),
        "common.schema.json: defeatReason enum",
        errors,
    )
    expect_equal(
        schema_enum("fragmentKind"),
        enums.get("fragment_kinds"),
        "common.schema.json: fragmentKind enum",
        errors,
    )

    commands = catalog.get("commands")
    command_kinds = (
        [
            command.get("kind")
            for command in commands
            if isinstance(command, dict) and isinstance(command.get("kind"), str)
        ]
        if isinstance(commands, list)
        else None
    )
    expect_equal(
        schema_enum("commandKind"),
        command_kinds,
        "common.schema.json: commandKind enum",
        errors,
    )

    control_phase = enums.get("control_phase")
    if isinstance(control_phase, dict):
        expect_sorted_ints(
            schema_enum("controlPhase"),
            list(control_phase.values()),
            "common.schema.json: controlPhase enum",
            errors,
        )
    else:
        errors.append("catalog.json: enums.control_phase must be an object")
    roll_reason = enums.get("roll_reason")
    if isinstance(roll_reason, dict):
        expect_sorted_ints(
            schema_enum("rollReason"),
            list(roll_reason.values()),
            "common.schema.json: rollReason enum",
            errors,
        )
        none_value = enums.get("roll_reason_none")
        if isinstance(none_value, int) and not isinstance(none_value, bool):
            expect_sorted_ints(
                schema_enum("rollReasonOrNone"),
                [none_value] + list(roll_reason.values()),
                "common.schema.json: rollReasonOrNone enum",
                errors,
            )
        else:
            errors.append("catalog.json: enums.roll_reason_none must be an integer")
    else:
        errors.append("catalog.json: enums.roll_reason must be an object")
    reroll_policy = enums.get("reroll_policy")
    if isinstance(reroll_policy, dict):
        expect_sorted_ints(
            schema_enum("rerollPolicy"),
            list(reroll_policy.values()),
            "common.schema.json: rerollPolicy enum",
            errors,
        )
    else:
        errors.append("catalog.json: enums.reroll_policy must be an object")


def validate_schema_fields(
    schemas: dict[str, Any], catalog: dict[str, Any], errors: list[str]
) -> None:
    """Check every schema's fields and enums against the catalog."""
    fields = catalog.get("fields")
    if not isinstance(fields, dict):
        errors.append("catalog.json: missing fields object")
        return
    enums = catalog.get("enums")
    if not isinstance(enums, dict):
        errors.append("catalog.json: missing enums object")
        return
    limits = catalog.get("limits")
    if not isinstance(limits, dict):
        errors.append("catalog.json: missing limits object")
        return
    rejection = catalog.get("command_rejection")
    if not isinstance(rejection, dict):
        errors.append("catalog.json: missing command_rejection object")
        return

    def schema_object(name: str) -> dict[str, Any]:
        schema = schemas.get(name)
        return schema if isinstance(schema, dict) else {}

    def field_list(name: str) -> Any:
        value = fields.get(name)
        if not isinstance(value, list):
            errors.append(f"catalog.json: fields.{name} must be an array")
            return None
        return value

    def expect_exact_fields(
        schema_name: str, required_name: str, properties_name: str | None = None
    ) -> dict[str, Any]:
        schema = schema_object(schema_name)
        required = field_list(required_name)
        if required is not None:
            expect_sorted_strings(
                schema.get("required"),
                required,
                f"{schema_name}: required fields",
                errors,
            )
        if properties_name is not None:
            properties = field_list(properties_name)
            schema_properties = schema.get("properties")
            if properties is not None and isinstance(schema_properties, dict):
                expect_sorted_strings(
                    list(schema_properties.keys()),
                    properties,
                    f"{schema_name}: property fields",
                    errors,
                )
        expect_equal(
            schema.get("additionalProperties"),
            False,
            f"{schema_name}: additionalProperties",
            errors,
        )
        return schema

    expect_exact_fields("lobby_snapshot.schema.json", "lobby_snapshot", "lobby_snapshot")
    expect_exact_fields("match_snapshot.schema.json", "match_snapshot", "match_snapshot")
    expect_exact_fields("chat_entry.schema.json", "chat_entry", "chat_entry")
    expect_exact_fields("seat.schema.json", "seat", "seat")
    expect_exact_fields("match_settings.schema.json", "match_settings", "match_settings")
    expect_exact_fields("table_snapshot.schema.json", "table_snapshot", "table_snapshot")
    expect_exact_fields("command_result.schema.json", "command_result", "command_result")

    control_snapshot = field_list("control_snapshot")
    control_optional = field_list("control_optional")
    expect_equal(
        control_optional,
        CONTROL_OPTIONAL_FIELDS,
        "catalog.json: fields.control_optional",
        errors,
    )
    control_schema = expect_exact_fields(
        "match_control.schema.json", "control_snapshot", None
    )
    control_properties = control_schema.get("properties")
    if isinstance(control_properties, dict) and control_snapshot is not None:
        if control_optional is not None:
            expect_sorted_strings(
                list(control_properties.keys()),
                control_snapshot + control_optional,
                "match_control.schema.json: property fields",
                errors,
            )

    chat_entry = schema_object("chat_entry.schema.json")
    chat_properties = chat_entry.get("properties")
    if isinstance(chat_properties, dict):
        text = chat_properties.get("text")
        author = chat_properties.get("author")
        expect_equal(
            text.get("maxLength") if isinstance(text, dict) else None,
            limits.get("chat_max_chars"),
            "chat_entry.schema.json: text maxLength",
            errors,
        )
        expect_equal(
            author.get("maxLength") if isinstance(author, dict) else None,
            limits.get("player_name_max_chars"),
            "chat_entry.schema.json: author maxLength",
            errors,
        )
    chat_journal = schema_object("chat_journal.schema.json")
    expect_equal(
        chat_journal.get("maxItems"),
        limits.get("chat_max_entries"),
        "chat_journal.schema.json: maxItems",
        errors,
    )

    settings = schema_object("match_settings.schema.json")
    settings_properties = settings.get("properties")
    if isinstance(settings_properties, dict):
        difficulty = settings_properties.get("difficulty_sides")
        if isinstance(difficulty, dict):
            expect_equal(
                difficulty.get("enum"),
                enums.get("difficulty_sides"),
                "match_settings.schema.json: difficulty_sides enum",
                errors,
            )
        level_threats = settings_properties.get("level_threat_counts")
        additional = level_threats.get("additionalProperties") if isinstance(level_threats, dict) else None
        property_names = additional.get("propertyNames") if isinstance(additional, dict) else None
        threat_enum = property_names.get("enum") if isinstance(property_names, dict) else None
        expect_equal(
            threat_enum,
            enums.get("threat_kinds"),
            "match_settings.schema.json: threat kind enum",
            errors,
        )

    result = schema_object("command_result.schema.json")
    result_properties = result.get("properties")
    if isinstance(result_properties, dict):
        code = result_properties.get("code")
        if isinstance(code, dict):
            expect_sorted_strings(
                code.get("enum"),
                rejection.get("codes"),
                "command_result.schema.json: code enum",
                errors,
            )


def validate_catalog_commands(
    schemas: dict[str, Any], catalog: dict[str, Any], errors: list[str]
) -> None:
    """Check the command catalog and rejection codes against the schemas."""
    commands = catalog.get("commands")
    if not isinstance(commands, list):
        errors.append("catalog.json: missing commands array")
        return
    fields = catalog.get("fields")
    request_fields = fields.get("command_request") if isinstance(fields, dict) else None
    if not isinstance(request_fields, list):
        errors.append("catalog.json: fields.command_request must be an array")
        return
    kinds: list[str] = []
    for index, command in enumerate(commands):
        if not isinstance(command, dict):
            errors.append(f"catalog.json: commands[{index}] must be an object")
            continue
        kind = command.get("kind")
        if not isinstance(kind, str) or not kind:
            errors.append(f"catalog.json: commands[{index}].kind must be a string")
            continue
        kinds.append(kind)
        arguments = command.get("arguments")
        if not isinstance(arguments, dict) or any(
            not isinstance(key, str) or not isinstance(value, str)
            for key, value in arguments.items()
        ):
            errors.append(
                f"catalog.json: commands[{index}].arguments must map strings to strings"
            )
        if not isinstance(command.get("phase"), str) or not command.get("phase"):
            errors.append(f"catalog.json: commands[{index}].phase must be a string")
    if len(set(kinds)) != len(kinds):
        errors.append("catalog.json: command kinds must be unique")

    request = schemas.get("command_request.schema.json")
    branches = request.get("oneOf") if isinstance(request, dict) else None
    if not isinstance(branches, list):
        errors.append("command_request.schema.json: missing oneOf array")
    else:
        expect_equal(
            len(branches),
            len(kinds),
            "command_request.schema.json: branch count",
            errors,
        )
        branch_kinds: list[str] = []
        for index, branch in enumerate(branches):
            if not isinstance(branch, dict):
                errors.append(
                    f"command_request.schema.json: oneOf[{index}] must be an object"
                )
                continue
            expect_equal(
                branch.get("additionalProperties"),
                False,
                f"command_request.schema.json: oneOf[{index}].additionalProperties",
                errors,
            )
            required = branch.get("required")
            if not isinstance(required, list):
                errors.append(
                    f"command_request.schema.json: oneOf[{index}].required must be an array"
                )
                continue
            missing = [field for field in request_fields if field not in required]
            if missing:
                errors.append(
                    f"command_request.schema.json: oneOf[{index}] misses required "
                    f"fields {missing!r}"
                )
            properties = branch.get("properties")
            kind_property = properties.get("kind") if isinstance(properties, dict) else None
            const_kind = (
                kind_property.get("const") if isinstance(kind_property, dict) else None
            )
            if not isinstance(const_kind, str):
                errors.append(
                    f"command_request.schema.json: oneOf[{index}].properties.kind.const "
                    "must be a string"
                )
                continue
            branch_kinds.append(const_kind)
        expect_sorted_strings(
            branch_kinds,
            kinds,
            "command_request.schema.json: branch kinds",
            errors,
        )

    rejection = catalog.get("command_rejection")
    if not isinstance(rejection, dict):
        errors.append("catalog.json: missing command_rejection object")
        return
    codes = rejection.get("codes")
    if not isinstance(codes, list) or any(not isinstance(code, str) for code in codes):
        errors.append("catalog.json: command_rejection.codes must be a string array")
        return
    if len(set(codes)) != len(codes):
        errors.append("catalog.json: command_rejection.codes must be unique")
    for name in ("accepted", "engine_rejected"):
        if rejection.get(name) not in codes:
            errors.append(
                f"catalog.json: command_rejection.{name} must be one of the codes"
            )
    join_rejection = catalog.get("join_rejection")
    if not isinstance(join_rejection, dict):
        errors.append("catalog.json: missing join_rejection object")
        return
    join_codes = join_rejection.get("codes")
    transient = join_rejection.get("transient")
    if not isinstance(join_codes, list) or any(
        not isinstance(code, str) for code in join_codes
    ):
        errors.append("catalog.json: join_rejection.codes must be a string array")
        return
    if len(set(join_codes)) != len(join_codes):
        errors.append("catalog.json: join_rejection.codes must be unique")
    for code in join_codes:
        if not code or not code.replace("_", "").isalnum():
            errors.append(f"catalog.json: invalid join rejection code {code!r}")
    if not isinstance(transient, list) or any(
        not isinstance(code, str) for code in transient
    ):
        errors.append("catalog.json: join_rejection.transient must be a string array")
        return
    unknown = [code for code in transient if code not in join_codes]
    if unknown:
        errors.append(
            f"catalog.json: transient join codes not in codes: {unknown!r}"
        )
