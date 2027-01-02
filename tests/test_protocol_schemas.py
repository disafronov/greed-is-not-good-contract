"""Schema regression coverage across all eleven protocol schemas.

Every case is a named pytest parameter with an independent ``valid`` boolean,
so a failure identifies the schema and boundary immediately. Complex payloads
start from a documented vector base and are narrowed with ``modify`` (one key
replaced, added or removed) instead of maintaining a second copy of the full
payload table. Accept cases pin the exact boundaries, while reject cases name
the violation they introduce.
"""

from __future__ import annotations

import copy
import json

import pytest

from tests.helpers import (
    CUBE_TYPES,
    COLORS,
    CONTROL_PHASES,
    DEFEAT_REASONS,
    DIFFICULTY_SIDES,
    DIRECTIONS,
    EXPECTED_COMMAND_REQUEST_FIELDS,
    EXPECTED_COMMAND_RESULT_FIELDS,
    EXPECTED_CONTROL_OPTIONAL_FIELDS,
    EXPECTED_CONTROL_REQUIRED_FIELDS,
    EXPECTED_LOBBY_FIELDS,
    EXPECTED_MATCH_SETTINGS_FIELDS,
    EXPECTED_MATCH_SNAPSHOT_FIELDS,
    EXPECTED_SEAT_FIELDS,
    EXPECTED_TABLE_SNAPSHOT_FIELDS,
    FRAGMENT_KINDS,
    MISSING,
    MONSTERS,
    OPTIONAL_COLORS,
    REJECTION_CODES,
    ROLL_REASONS,
    ROLL_REASON_NONE,
    REROLL_POLICY,
    SCHEMA_DIR,
    SCHEMA_FILES,
    COMMAND_KINDS,
    load_bases,
    load_json,
    modify,
    protocol_contract,
)

BASES = load_bases()
LOBBY = BASES["lobby_basic"]
SETTINGS = BASES["settings_default"]
SETTINGS_THREATS = BASES["settings_threats"]
MATCH = BASES["match_play"]
TABLE = MATCH["table"]
CONTROL = MATCH["control"]
SEAT = MATCH["seats"][0]
CHAT_ENTRY = BASES["chat_entry"]
CHAT_JOURNAL = BASES["chat_journal"]
RESULT_ACCEPTED = BASES["result_accepted"]
RESULT_REJECTED = BASES["result_rejected"]

CELL = {"area": "cell", "row": 0, "column": 0}
CELL_EDGE = {"area": "cell", "row": 5, "column": 5}
LINE = {"area": "line", "side": "north", "index": 0}
LINE_EDGE = {"area": "line", "side": "west", "index": 5}
FRAGMENT = {
    "kind": "start",
    "rotation": 0,
    "is_armed": True,
    "is_pit": False,
    "has_key": False,
    "monster": "",
    "crumbling_variant": False,
}
PENDING_ROLL = {
    "spec": {
        "actor": "R",
        "dice_count": 1,
        "sides": 6,
        "reason": 0,
        "context": {},
        "reroll_policy": 0,
    },
    "dice": [{"raw": 1, "sides": 6, "rerolled": False, "effective": 1}],
    "sum": 1,
    "resolved": False,
    "confirmed": False,
    "can_reroll": False,
}

ENUM_DEFINITIONS = [
    ("color", COLORS, ["", "X", 1, None]),
    ("optionalColor", OPTIONAL_COLORS, ["R ", "X", 0, None]),
    ("direction", DIRECTIONS, ["up", "North", "", 1]),
    ("monster", MONSTERS, ["dragon", "Worm", None, 1]),
    ("cubeType", CUBE_TYPES, ["attack", "", None, 1]),
    ("defeatReason", DEFEAT_REASONS, ["dead", "isolated ", None, 1]),
    ("fragmentKind", FRAGMENT_KINDS, ["empty", "Start", "", 1]),
    ("controlPhase", list(CONTROL_PHASES.values()), [-1, 15, "2", True, None]),
    ("rollReason", list(ROLL_REASONS.values()), [-1, 8, "0", True, None]),
    (
        "rollReasonOrNone",
        [ROLL_REASON_NONE] + list(ROLL_REASONS.values()),
        [-2, 8, "-1", True, None],
    ),
    ("rerollPolicy", list(REROLL_POLICY.values()), [-1, 2, "0", True, None]),
    ("commandKind", COMMAND_KINDS, ["unknown", "", "Move", 1, None]),
]


def _enum_cases():
    cases = []
    for definition, valid_values, invalid_values in ENUM_DEFINITIONS:
        for value in valid_values:
            cases.append(
                pytest.param(
                    definition, value, True, id=f"{definition}-valid-{value!r}"
                )
            )
        for value in invalid_values:
            cases.append(
                pytest.param(
                    definition, value, False, id=f"{definition}-invalid-{value!r}"
                )
            )
    return cases


@pytest.mark.parametrize("definition,value,valid", _enum_cases())
def test_common_enum_definitions(validate_common, definition, value, valid):
    errors = validate_common(definition, value)
    assert (not errors) is valid, errors


def _common_shape_cases():
    cases = []

    def add(definition, label, payload, valid):
        cases.append(pytest.param(definition, payload, valid, id=label))

    add("cellPosition", "cell-min", CELL, True)
    add("cellPosition", "cell-max", CELL_EDGE, True)
    add("cellPosition", "cell-missing-row", {"area": "cell", "column": 0}, False)
    add("cellPosition", "cell-missing-column", {"area": "cell", "row": 0}, False)
    add("cellPosition", "cell-extra", {**CELL, "extra": 1}, False)
    add("cellPosition", "cell-line-area", {**CELL, "area": "line"}, False)
    add("cellPosition", "cell-row-negative", {**CELL, "row": -1}, False)
    add("cellPosition", "cell-row-high", {**CELL, "row": 6}, False)
    add("cellPosition", "cell-column-negative", {**CELL, "column": -1}, False)
    add("cellPosition", "cell-column-high", {**CELL, "column": 6}, False)
    add("cellPosition", "cell-row-fractional", {**CELL, "row": 1.5}, False)
    add("cellPosition", "cell-row-bool", {**CELL, "row": True}, False)
    add("cellPosition", "cell-row-string", {**CELL, "row": "0"}, False)

    add("linePosition", "line-min", LINE, True)
    add("linePosition", "line-max", LINE_EDGE, True)
    for side in DIRECTIONS:
        add("linePosition", f"line-side-{side}", {**LINE, "side": side}, True)
    add("linePosition", "line-missing-side", {"area": "line", "index": 0}, False)
    add("linePosition", "line-missing-index", {"area": "line", "side": "north"}, False)
    add("linePosition", "line-extra", {**LINE, "row": 0}, False)
    add("linePosition", "line-cell-area", {**LINE, "area": "cell"}, False)
    add("linePosition", "line-side-invalid", {**LINE, "side": "up"}, False)
    add("linePosition", "line-index-negative", {**LINE, "index": -1}, False)
    add("linePosition", "line-index-high", {**LINE, "index": 6}, False)
    add("linePosition", "line-index-fractional", {**LINE, "index": 0.5}, False)

    add("position", "position-cell", CELL, True)
    add("position", "position-line", LINE, True)
    add("position", "position-missing", {"area": "cell"}, False)
    add("position", "position-invalid", {"area": "line", "row": 0}, False)
    add("position", "position-string", "cell", False)

    for key in FRAGMENT:
        add("fragment", f"fragment-missing-{key}", modify(FRAGMENT, [key]), False)
    for kind in FRAGMENT_KINDS:
        add("fragment", f"fragment-kind-{kind}", {**FRAGMENT, "kind": kind}, True)
    for monster in MONSTERS:
        add(
            "fragment",
            f"fragment-monster-{monster or 'empty'}",
            {**FRAGMENT, "monster": monster},
            True,
        )
    add("fragment", "fragment-rotation-3", {**FRAGMENT, "rotation": 3}, True)
    add("fragment", "fragment-rotation-negative", {**FRAGMENT, "rotation": -1}, False)
    add("fragment", "fragment-rotation-high", {**FRAGMENT, "rotation": 4}, False)
    add("fragment", "fragment-kind-invalid", {**FRAGMENT, "kind": "empty"}, False)
    add("fragment", "fragment-armed-string", {**FRAGMENT, "is_armed": "yes"}, False)
    add("fragment", "fragment-extra", {**FRAGMENT, "extra": True}, False)

    add("target", "target-minimal", {"position": CELL}, True)
    add(
        "target",
        "target-full",
        {
            "position": LINE,
            "charge": False,
            "exit": "east",
            "direction": "west",
            "rotation": 3,
            "rotations": [0, 1, 2, 3],
        },
        True,
    )
    add("target", "target-missing-position", {"rotation": 0}, False)
    add("target", "target-extra", {"position": CELL, "extra": 1}, False)
    add("target", "target-rotation-high", {"position": CELL, "rotation": 4}, False)
    add("target", "target-rotations-duplicate", {"position": CELL, "rotations": [1, 1]}, False)
    add("target", "target-rotations-long", {"position": CELL, "rotations": [0, 1, 2, 3, 0]}, False)
    add("target", "target-rotations-invalid", {"position": CELL, "rotations": [4]}, False)
    add("target", "target-exit-invalid", {"position": CELL, "exit": "up"}, False)
    add("target", "target-direction-invalid", {"position": CELL, "direction": "up"}, False)
    add("target", "target-charge-string", {"position": CELL, "charge": "no"}, False)
    add("target", "target-position-invalid", {"position": {"area": "cell"}}, False)

    add("emptyArguments", "empty-arguments", {}, True)
    add("emptyArguments", "empty-arguments-extra", {"extra": 1}, False)
    add("emptyArguments", "empty-arguments-array", [], False)

    add("positionArguments", "position-arguments-cell", {"position": CELL}, True)
    add("positionArguments", "position-arguments-line", {"position": LINE}, True)
    add("positionArguments", "position-arguments-missing", {}, False)
    add("positionArguments", "position-arguments-extra", {"position": CELL, "x": 1}, False)
    add("positionArguments", "position-arguments-invalid", {"position": {}}, False)

    add("moveArguments", "move-arguments-minimal", {"position": CELL}, True)
    add("moveArguments", "move-arguments-charge-true", {"position": CELL, "charge": True}, True)
    add("moveArguments", "move-arguments-charge-false", {"position": CELL, "charge": False}, True)
    add("moveArguments", "move-arguments-charge-string", {"position": CELL, "charge": 1}, False)
    add("moveArguments", "move-arguments-extra", {"position": CELL, "x": 1}, False)
    add("moveArguments", "move-arguments-missing", {"charge": True}, False)

    add(
        "rotationPositionArguments",
        "rotation-position-min",
        {"position": CELL, "rotation": 0},
        True,
    )
    add(
        "rotationPositionArguments",
        "rotation-position-max",
        {"position": LINE, "rotation": 3},
        True,
    )
    add(
        "rotationPositionArguments",
        "rotation-position-negative",
        {"position": CELL, "rotation": -1},
        False,
    )
    add(
        "rotationPositionArguments",
        "rotation-position-high",
        {"position": CELL, "rotation": 4},
        False,
    )
    add(
        "rotationPositionArguments",
        "rotation-position-missing-rotation",
        {"position": CELL},
        False,
    )
    add(
        "rotationPositionArguments",
        "rotation-position-extra",
        {"position": CELL, "rotation": 0, "x": 1},
        False,
    )

    add(
        "exitRotationArguments",
        "exit-rotation-min",
        {"position": CELL, "exit": "north", "rotation": 0},
        True,
    )
    add(
        "exitRotationArguments",
        "exit-rotation-max",
        {"position": LINE, "exit": "west", "rotation": 3},
        True,
    )
    add(
        "exitRotationArguments",
        "exit-rotation-exit-invalid",
        {"position": CELL, "exit": "up", "rotation": 0},
        False,
    )
    add(
        "exitRotationArguments",
        "exit-rotation-high",
        {"position": CELL, "exit": "north", "rotation": 4},
        False,
    )
    add(
        "exitRotationArguments",
        "exit-rotation-missing-position",
        {"exit": "north", "rotation": 0},
        False,
    )
    add(
        "exitRotationArguments",
        "exit-rotation-extra",
        {"position": CELL, "exit": "north", "rotation": 0, "x": 1},
        False,
    )

    add(
        "exitRotationPlacementArguments",
        "placement-min",
        {"exit": "east", "rotation": 2},
        True,
    )
    add(
        "exitRotationPlacementArguments",
        "placement-position-extra",
        {"position": CELL, "exit": "east", "rotation": 2},
        False,
    )
    add(
        "exitRotationPlacementArguments",
        "placement-exit-invalid",
        {"exit": "up", "rotation": 2},
        False,
    )
    add(
        "exitRotationPlacementArguments",
        "placement-rotation-high",
        {"exit": "east", "rotation": 4},
        False,
    )
    add(
        "exitRotationPlacementArguments",
        "placement-missing-rotation",
        {"exit": "east"},
        False,
    )

    add("dieIndexArguments", "die-index-zero", {"index": 0}, True)
    add("dieIndexArguments", "die-index-high", {"index": 10}, True)
    add("dieIndexArguments", "die-index-negative", {"index": -1}, False)
    add("dieIndexArguments", "die-index-fractional", {"index": 0.5}, False)
    add("dieIndexArguments", "die-index-missing", {}, False)
    add("dieIndexArguments", "die-index-extra", {"index": 0, "x": 1}, False)

    add("cubeTypeArguments", "cube-type-heal", {"type": "heal"}, True)
    add("cubeTypeArguments", "cube-type-develop", {"type": "develop"}, True)
    add("cubeTypeArguments", "cube-type-invalid", {"type": "attack"}, False)
    add("cubeTypeArguments", "cube-type-missing", {}, False)
    add("cubeTypeArguments", "cube-type-extra", {"type": "heal", "x": 1}, False)

    add(
        "cubeTransferArguments",
        "cube-transfer-valid",
        {"type": "heal", "target": "R"},
        True,
    )
    add(
        "cubeTransferArguments",
        "cube-transfer-target-invalid",
        {"type": "heal", "target": ""},
        False,
    )
    add(
        "cubeTransferArguments",
        "cube-transfer-type-invalid",
        {"type": "attack", "target": "R"},
        False,
    )
    add("cubeTransferArguments", "cube-transfer-missing", {"type": "heal"}, False)
    add(
        "cubeTransferArguments",
        "cube-transfer-extra",
        {"type": "heal", "target": "R", "x": 1},
        False,
    )

    add("passKeyArguments", "pass-key-valid", {"recipient": "Y"}, True)
    add("passKeyArguments", "pass-key-invalid", {"recipient": ""}, False)
    add("passKeyArguments", "pass-key-missing", {}, False)
    add("passKeyArguments", "pass-key-extra", {"recipient": "R", "x": 1}, False)

    argument_shapes = [
        {},
        {"position": CELL},
        {"position": CELL, "charge": True},
        {"position": CELL, "rotation": 0},
        {"position": CELL, "exit": "north", "rotation": 0},
        {"index": 0},
        {"type": "heal"},
        {"type": "heal", "target": "R"},
        {"recipient": "R"},
    ]
    for index, arguments in enumerate(argument_shapes):
        add("actionArguments", f"action-arguments-shape-{index}", arguments, True)
    add("actionArguments", "action-arguments-invalid", {"unknown": 1}, False)
    add(
        "actionArguments",
        "action-arguments-extra",
        {"position": CELL, "rotation": 0, "extra": 1},
        False,
    )

    add(
        "availableAction",
        "available-action-minimal",
        {"kind": "stay", "arguments": {}},
        True,
    )
    add(
        "availableAction",
        "available-action-full",
        {
            "kind": "move",
            "arguments": {"position": CELL, "charge": True},
            "note": "stay in place",
            "rotation_options": [0, 1, 2, 3],
        },
        True,
    )
    add(
        "availableAction",
        "available-action-missing-kind",
        {"arguments": {}},
        False,
    )
    add(
        "availableAction",
        "available-action-missing-arguments",
        {"kind": "stay"},
        False,
    )
    add(
        "availableAction",
        "available-action-kind-invalid",
        {"kind": "unknown", "arguments": {}},
        False,
    )
    add(
        "availableAction",
        "available-action-arguments-invalid",
        {"kind": "stay", "arguments": {"x": 1}},
        False,
    )
    add(
        "availableAction",
        "available-action-note-empty",
        {"kind": "stay", "arguments": {}, "note": ""},
        False,
    )
    add(
        "availableAction",
        "available-action-rotation-duplicate",
        {"kind": "stay", "arguments": {}, "rotation_options": [0, 0]},
        False,
    )
    add(
        "availableAction",
        "available-action-rotation-high",
        {"kind": "stay", "arguments": {}, "rotation_options": [4]},
        False,
    )
    add(
        "availableAction",
        "available-action-extra",
        {"kind": "stay", "arguments": {}, "extra": 1},
        False,
    )
    return cases


@pytest.mark.parametrize("definition,payload,valid", _common_shape_cases())
def test_common_shape_definitions(validate_common, definition, payload, valid):
    errors = validate_common(definition, payload)
    assert (not errors) is valid, errors


def test_schema_file_set_is_exactly_the_published_schemas():
    actual = sorted(path.name for path in SCHEMA_DIR.glob("*.schema.json"))
    assert actual == SCHEMA_FILES


def test_load_schemas_validates_source_metadata_before_replacing_id(tmp_path):
    schema_dir = tmp_path / "schemas"
    schema_dir.mkdir()
    (schema_dir / "invalid_id.schema.json").write_text(
        json.dumps(
            {
                "$schema": "https://json-schema.org/draft/2020-12/schema",
                "$id": 123,
                "type": "object",
            }
        ),
        encoding="utf-8",
    )
    with pytest.raises(
        ValueError,
        match="invalid_id.schema.json: invalid draft 2020-12 schema",
    ):
        protocol_contract.load_schemas(schema_dir)


@pytest.mark.parametrize("schema_name", SCHEMA_FILES)
def test_schema_documents_are_valid_draft_2020_12_with_local_refs(protocol, schema_name):
    document = load_json(SCHEMA_DIR / schema_name)
    assert isinstance(document, dict), schema_name
    assert document.get("$schema") == "https://json-schema.org/draft/2020-12/schema"
    refs = protocol_contract.collect_refs(document)
    assert all(
        not ref.startswith(("http://", "https://")) for ref in refs
    ), f"{schema_name}: external ref in {refs!r}"
    checked_refs, errors = protocol_contract.validate_schema_document(
        schema_name, protocol.schemas[schema_name], protocol.resources
    )
    assert not errors, errors
    assert checked_refs == len(refs)


def _seat_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("seat-positive", SEAT, True)
    add(
        "seat-boundaries",
        {"peer_id": 1, "color": "Y", "player_name": "A" * 24},
        True,
    )
    add(
        "seat-minimal-name",
        {"peer_id": 2, "color": "R", "player_name": "A"},
        True,
    )
    for field in EXPECTED_SEAT_FIELDS:
        add(f"seat-missing-{field}", modify(SEAT, [field]), False)
    add("seat-extra", modify(SEAT, ["extra"], 1), False)
    add("seat-peer-zero", modify(SEAT, ["peer_id"], 0), False)
    add("seat-peer-negative", modify(SEAT, ["peer_id"], -1), False)
    add("seat-peer-string", modify(SEAT, ["peer_id"], "10"), False)
    add("seat-peer-fractional", modify(SEAT, ["peer_id"], 10.5), False)
    add("seat-color-invalid", modify(SEAT, ["color"], "X"), False)
    add("seat-color-empty", modify(SEAT, ["color"], ""), False)
    add("seat-name-empty", modify(SEAT, ["player_name"], ""), False)
    add("seat-name-too-long", modify(SEAT, ["player_name"], "A" * 25), False)
    add("seat-name-string-type", modify(SEAT, ["player_name"], 1), False)
    return cases


@pytest.mark.parametrize("payload,valid", _seat_cases())
def test_seat_schema(validate, payload, valid):
    errors = validate("seat.schema.json", payload)
    assert (not errors) is valid, errors


def _table_snapshot_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("table-positive", TABLE, True)
    for field in EXPECTED_TABLE_SNAPSHOT_FIELDS:
        add(f"table-missing-{field}", modify(TABLE, [field]), False)
    add("table-extra", modify(TABLE, ["rng_state"], 1), False)
    add("table-events-extra", modify(TABLE, ["events"], []), False)
    add("table-gold-negative", modify(TABLE, ["gold"], -1), False)
    add("table-artifacts-negative", modify(TABLE, ["artifacts"], -1), False)

    add("table-board-missing-cells", modify(TABLE, ["board", "cells"]), False)
    add("table-board-cells-type", modify(TABLE, ["board", "cells"], {}), False)
    add("table-cell-extra", modify(TABLE, ["board", "cells", 0, "extra"], 1), False)
    add(
        "table-cell-missing-position",
        modify(TABLE, ["board", "cells", 0, "position"]),
        False,
    )
    add(
        "table-cell-missing-occupants",
        modify(TABLE, ["board", "cells", 0, "occupants"]),
        False,
    )
    add(
        "table-cell-occupant-duplicate",
        modify(TABLE, ["board", "cells", 0, "occupants"], ["R", "R"]),
        False,
    )
    add(
        "table-cell-occupant-invalid",
        modify(TABLE, ["board", "cells", 0, "occupants"], ["X"]),
        False,
    )
    add(
        "table-cell-position-invalid",
        modify(TABLE, ["board", "cells", 0, "position"], {"area": "cell"}),
        False,
    )
    add(
        "table-cell-tile-invalid",
        modify(TABLE, ["board", "cells", 0, "tile"], {**FRAGMENT, "kind": "empty"}),
        False,
    )
    add("table-cell-treasures-zero", modify(TABLE, ["board", "cells", 0, "treasures"], 0), False)
    add("table-cell-treasures-negative", modify(TABLE, ["board", "cells", 0, "treasures"], -1), False)
    add("table-cell-treasures-one", modify(TABLE, ["board", "cells", 0, "treasures"], 1), True)

    add(
        "table-looters-three",
        modify(TABLE, ["looters"], copy.deepcopy(TABLE["looters"][:3])),
        False,
    )
    add(
        "table-looters-five",
        modify(
            TABLE,
            ["looters"],
            copy.deepcopy(TABLE["looters"] + [TABLE["looters"][0]]),
        ),
        False,
    )
    for field in ["color", "stress", "stress_limit", "has_key", "fall_line"]:
        add(
            f"table-looter-missing-{field}",
            modify(TABLE, ["looters", 0, field]),
            False,
        )
    add(
        "table-looter-legacy-candle-lit",
        modify(TABLE, ["looters", 0, "candle_lit"], True),
        False,
    )
    add("table-looter-stress-negative", modify(TABLE, ["looters", 0, "stress"], -1), False)
    add(
        "table-looter-limit-negative",
        modify(TABLE, ["looters", 0, "stress_limit"], -1),
        False,
    )
    add(
        "table-looter-fall-line-cell",
        modify(TABLE, ["looters", 0, "fall_line"], CELL),
        False,
    )
    add(
        "table-looter-extra",
        modify(TABLE, ["looters", 0, "extra"], 1),
        False,
    )
    add(
        "table-looter-duplicate",
        modify(TABLE, ["looters", 1], copy.deepcopy(TABLE["looters"][0])),
        False,
    )

    for field in ["number", "gold_cap", "initial_gold_cap", "deck"]:
        add(f"table-level-missing-{field}", modify(TABLE, ["level", field]), False)
    add("table-level-number-zero", modify(TABLE, ["level", "number"], 0), False)
    add("table-level-gold-cap-negative", modify(TABLE, ["level", "gold_cap"], -1), False)
    add(
        "table-level-initial-gold-cap-negative",
        modify(TABLE, ["level", "initial_gold_cap"], -1),
        False,
    )
    for field in ["draw_count", "discard_pile", "initial_counts"]:
        add(f"table-deck-missing-{field}", modify(TABLE, ["level", "deck", field]), False)
    add("table-deck-draw-count-negative", modify(TABLE, ["level", "deck", "draw_count"], -1), False)
    add("table-deck-draw-count-zero", modify(TABLE, ["level", "deck", "draw_count"], 0), True)
    add(
        "table-deck-discard-invalid",
        modify(TABLE, ["level", "deck", "discard_pile", 0, "kind"], "empty"),
        False,
    )
    add(
        "table-deck-initial-counts-key-invalid",
        modify(TABLE, ["level", "deck", "initial_counts", "unknown"], 1),
        False,
    )
    add(
        "table-deck-initial-count-negative",
        modify(TABLE, ["level", "deck", "initial_counts", "t"], -1),
        False,
    )
    add("table-deck-extra", modify(TABLE, ["level", "deck", "draw_pile"], []), False)

    for field in ["round_queue", "round_number"]:
        add(f"table-turn-missing-{field}", modify(TABLE, ["turn", field]), False)
    add("table-turn-round-zero", modify(TABLE, ["turn", "round_number"], 0), False)
    for field in ["players", "order", "cursor"]:
        add(f"table-round-queue-missing-{field}", modify(TABLE, ["turn", "round_queue", field]), False)
    add(
        "table-round-queue-players-three",
        modify(TABLE, ["turn", "round_queue", "players"], ["R", "G", "B"]),
        False,
    )
    add(
        "table-round-queue-players-duplicate",
        modify(TABLE, ["turn", "round_queue", "players"], ["R", "R", "B", "Y"]),
        False,
    )
    add(
        "table-round-queue-order-invalid",
        modify(TABLE, ["turn", "round_queue", "order"], ["R", "G", "B", "X"]),
        False,
    )
    add("table-round-queue-cursor-negative", modify(TABLE, ["turn", "round_queue", "cursor"], -1), False)
    add("table-round-queue-cursor-high", modify(TABLE, ["turn", "round_queue", "cursor"], 5), False)
    add(
        "table-round-queue-current-index-extra",
        modify(TABLE, ["turn", "round_queue", "current_index"], 0),
        False,
    )
    return cases


@pytest.mark.parametrize("payload,valid", _table_snapshot_cases())
def test_table_snapshot_schema(validate, payload, valid):
    errors = validate("table_snapshot.schema.json", payload)
    assert (not errors) is valid, errors


def _match_control_cases():
    cases = []
    control_with_roll = {**copy.deepcopy(CONTROL), "pending_roll": copy.deepcopy(PENDING_ROLL)}

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("control-positive", CONTROL, True)
    for phase in CONTROL_PHASES.values():
        add(f"control-phase-{phase}", modify(CONTROL, ["phase"], phase), True)
    for reason in [ROLL_REASON_NONE] + list(ROLL_REASONS.values()):
        add(f"control-roll-reason-{reason}", modify(CONTROL, ["roll_reason"], reason), True)
    for color in OPTIONAL_COLORS:
        add(
            f"control-active-color-{color or 'empty'}",
            modify(CONTROL, ["active_color"], color),
            True,
        )
    add("control-pending-tile-valid", modify(CONTROL, ["pending_tile"], FRAGMENT), True)
    add("control-pending-roll-valid", modify(CONTROL, ["pending_roll"], PENDING_ROLL), True)
    add(
        "control-pending-tile-and-roll",
        {**CONTROL, "pending_tile": FRAGMENT, "pending_roll": PENDING_ROLL},
        True,
    )
    for field in EXPECTED_CONTROL_REQUIRED_FIELDS:
        add(f"control-missing-{field}", modify(CONTROL, [field]), False)
    add("control-extra", modify(CONTROL, ["extra"], 1), False)
    for field in EXPECTED_CONTROL_OPTIONAL_FIELDS:
        add(f"control-null-{field}", modify(CONTROL, [field], None), False)

    add("control-phase-negative", modify(CONTROL, ["phase"], -1), False)
    add("control-phase-high", modify(CONTROL, ["phase"], 15), False)
    add("control-phase-string", modify(CONTROL, ["phase"], "2"), False)
    add("control-active-color-invalid", modify(CONTROL, ["active_color"], "X"), False)
    add("control-roll-owner-invalid", modify(CONTROL, ["roll_owner"], "X"), False)
    add("control-roll-reason-low", modify(CONTROL, ["roll_reason"], -2), False)
    add("control-roll-reason-high", modify(CONTROL, ["roll_reason"], 8), False)
    add("control-roll-monster-invalid", modify(CONTROL, ["roll_monster"], "dragon"), False)
    add("control-roll-color-invalid", modify(CONTROL, ["roll_color"], "X"), False)
    for field in [
        "can_end_turn",
        "can_stay",
        "can_resist_greed",
        "can_extra_move",
        "recovery_can_give",
        "moved_this_turn",
        "victory",
    ]:
        add(f"control-{field}-string", modify(CONTROL, [field], "true"), False)
    for field in [
        "victory_threshold",
        "initial_stress_limit",
        "setup_index",
        "revision",
    ]:
        add(f"control-{field}-negative", modify(CONTROL, [field], -1), False)
    add(
        "control-recovery-targets-duplicate",
        modify(CONTROL, ["recovery_give_targets"], ["R", "R"]),
        False,
    )
    add(
        "control-recovery-targets-invalid",
        modify(CONTROL, ["recovery_give_targets"], ["X"]),
        False,
    )
    add(
        "control-remaining-exits-duplicate",
        modify(CONTROL, ["remaining_exits"], ["north", "north"]),
        False,
    )
    add(
        "control-remaining-exits-invalid",
        modify(CONTROL, ["remaining_exits"], ["up"]),
        False,
    )
    add("control-targets-not-array", modify(CONTROL, ["targets"], {}), False)
    add(
        "control-target-invalid",
        modify(CONTROL, ["targets"], [{"position": {"area": "cell"}}]),
        False,
    )
    add(
        "control-key-offers-key-invalid",
        modify(CONTROL, ["key_offers"], {"X": ["R"]}),
        False,
    )
    add(
        "control-key-offers-value-duplicate",
        modify(CONTROL, ["key_offers"], {"R": ["G", "G"]}),
        False,
    )
    add(
        "control-key-offers-value-invalid",
        modify(CONTROL, ["key_offers"], {"R": ["X"]}),
        False,
    )
    for field in ["claim_key_color", "key_pickup_decision", "recovery_active_color"]:
        add(f"control-{field}-invalid", modify(CONTROL, [field], "X"), False)
    add("control-attack-hits-invalid", modify(CONTROL, ["attack_hits"], ["X"]), False)
    add(
        "control-attack-hit-monsters-invalid",
        modify(CONTROL, ["attack_hit_monsters"], ["dragon"]),
        False,
    )
    add("control-attack-monster-invalid", modify(CONTROL, ["attack_monster"], "dragon"), False)
    add(
        "control-recovery-order-duplicate",
        modify(CONTROL, ["recovery_order"], ["R", "R"]),
        False,
    )
    add("control-recovery-round-zero", modify(CONTROL, ["recovery_round"], 0), False)
    for field in ["recovery_heal", "recovery_develop"]:
        add(f"control-{field}-key-invalid", modify(CONTROL, [field], {"X": 1}), False)
        add(f"control-{field}-value-zero", modify(CONTROL, [field], {"R": 0}), False)
    add("control-defeat-reason-invalid", modify(CONTROL, ["defeat_reason"], "dead"), False)
    add("control-result-verdict-number", modify(CONTROL, ["result_verdict"], 1), False)
    add("control-result-summary-number", modify(CONTROL, ["result_summary"], 1), False)
    add(
        "control-available-actions-invalid",
        modify(CONTROL, ["available_actions"], [{"kind": "stay"}]),
        False,
    )
    add(
        "control-pending-tile-rotations-duplicate",
        modify(CONTROL, ["pending_tile_rotations"], [1, 1]),
        False,
    )
    add(
        "control-pending-tile-rotations-high",
        modify(CONTROL, ["pending_tile_rotations"], [4]),
        False,
    )
    add("control-pending-tile-invalid", modify(CONTROL, ["pending_tile"], {**FRAGMENT, "kind": "empty"}), False)
    add(
        "control-pending-roll-reason-invalid",
        modify(control_with_roll, ["pending_roll", "spec", "reason"], 8),
        False,
    )
    add(
        "control-pending-roll-sides-invalid",
        modify(control_with_roll, ["pending_roll", "spec", "sides"], 5),
        False,
    )
    add(
        "control-pending-roll-no-dice",
        modify(control_with_roll, ["pending_roll", "dice"], []),
        False,
    )
    add(
        "control-pending-roll-sum-negative",
        modify(control_with_roll, ["pending_roll", "sum"], -1),
        False,
    )
    add(
        "control-pending-roll-context-extra",
        modify(control_with_roll, ["pending_roll", "spec", "context", "extra"], 1),
        False,
    )
    add(
        "control-pending-roll-die-extra",
        modify(control_with_roll, ["pending_roll", "dice", 0, "extra"], 1),
        False,
    )
    return cases


@pytest.mark.parametrize("payload,valid", _match_control_cases())
def test_match_control_schema(validate, payload, valid):
    errors = validate("match_control.schema.json", payload)
    assert (not errors) is valid, errors


def _match_snapshot_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("match-positive", MATCH, True)
    add("match-waiting-valid", modify(MATCH, ["waiting"], [10]), True)
    add("match-state-revision-zero", modify(MATCH, ["state_revision"], 0), True)
    for field in EXPECTED_MATCH_SNAPSHOT_FIELDS:
        add(f"match-missing-{field}", modify(MATCH, [field]), False)
    add("match-extra", modify(MATCH, ["extra"], 1), False)
    for version in [2, 3, 4.5, "4", None]:
        add(f"match-version-{version!r}", modify(MATCH, ["schema_version"], version), False)
    for value in [0, -1, "1", 1.5]:
        add(f"match-id-{value!r}", modify(MATCH, ["match_id"], value), False)
    for value in [-1, 0.5, "0"]:
        add(f"match-revision-{value!r}", modify(MATCH, ["state_revision"], value), False)
    for value in ["", "X", 1]:
        add(f"match-local-color-{value!r}", modify(MATCH, ["local_color"], value), False)
    add("match-seats-three", modify(MATCH, ["seats"], copy.deepcopy(MATCH["seats"][:3])), False)
    add(
        "match-seats-five",
        modify(MATCH, ["seats"], copy.deepcopy(MATCH["seats"] + [MATCH["seats"][0]])),
        False,
    )
    add(
        "match-seats-duplicate",
        modify(MATCH, ["seats", 1], copy.deepcopy(MATCH["seats"][0])),
        False,
    )
    add(
        "match-seat-invalid",
        modify(MATCH, ["seats", 0, "color"], "X"),
        False,
    )
    for value in [[0], [-1], ["10"], [10, 10]]:
        add(f"match-waiting-{value!r}", modify(MATCH, ["waiting"], value), False)
    add("match-table-invalid", modify(MATCH, ["table", "gold"], -1), False)
    add("match-control-invalid", modify(MATCH, ["control", "phase"], 15), False)
    return cases


@pytest.mark.parametrize("payload,valid", _match_snapshot_cases())
def test_match_snapshot_schema(validate, payload, valid):
    errors = validate("match_snapshot.schema.json", payload)
    assert (not errors) is valid, errors


def _match_settings_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("settings-positive", SETTINGS, True)
    add("settings-threats-positive", SETTINGS_THREATS, True)
    for sides in DIFFICULTY_SIDES:
        add(f"settings-difficulty-{sides}", modify(SETTINGS, ["difficulty_sides"], sides), True)
    for target in [-1, 0, 100]:
        add(f"settings-target-{target}", modify(SETTINGS, ["victory_artifact_target"], target), True)
    for field in EXPECTED_MATCH_SETTINGS_FIELDS:
        add(f"settings-missing-{field}", modify(SETTINGS, [field]), False)
    for legacy in ["mod_enabled", "plus_mode", "pathless"]:
        add(f"settings-legacy-{legacy}", modify(SETTINGS, [legacy], True), False)
    add("settings-extra", modify(SETTINGS, ["extra"], 1), False)
    for version in [2, 3, 4.5, "4", None]:
        add(f"settings-version-{version!r}", modify(SETTINGS, ["schema_version"], version), False)
    for sides in [0, 5, "6", None]:
        add(
            f"settings-difficulty-invalid-{sides!r}",
            modify(SETTINGS, ["difficulty_sides"], sides),
            False,
        )
    for flag in [0, "true", None]:
        add(f"settings-fragile-{flag!r}", modify(SETTINGS, ["fragile_t"], flag), False)
    for target in [-2, -1.5, "3"]:
        add(
            f"settings-target-invalid-{target!r}",
            modify(SETTINGS, ["victory_artifact_target"], target),
            False,
        )
    for value in [[], None, "counts"]:
        add(
            f"settings-threats-type-{value!r}",
            modify(SETTINGS, ["level_threat_counts"], value),
            False,
        )
    for key in ["0", "01", "abc"]:
        add(
            f"settings-threat-key-{key}",
            modify(SETTINGS, ["level_threat_counts"], {key: {}}),
            False,
        )
    add(
        "settings-threat-key-valid",
        modify(SETTINGS, ["level_threat_counts"], {"10": {"worm": 0}}),
        True,
    )
    add(
        "settings-threat-kind-invalid",
        modify(SETTINGS, ["level_threat_counts"], {"1": {"dragon": 1}}),
        False,
    )
    for count in [-1, 1.5, "1"]:
        add(
            f"settings-threat-count-invalid-{count!r}",
            modify(SETTINGS, ["level_threat_counts"], {"1": {"worm": count}}),
            False,
        )
    add("settings-threat-count-non-object", modify(SETTINGS, ["level_threat_counts"], {"1": []}), False)
    return cases


@pytest.mark.parametrize("payload,valid", _match_settings_cases())
def test_match_settings_schema(validate, payload, valid):
    errors = validate("match_settings.schema.json", payload)
    assert (not errors) is valid, errors


def _lobby_snapshot_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("lobby-positive", LOBBY, True)
    add(
        "lobby-empty-players",
        modify(
            LOBBY,
            ["player_ids"],
            [],
        )
        | {"ready_player_ids": [], "player_names": {}},
        True,
    )
    add(
        "lobby-boundaries",
        {
            **LOBBY,
            "player_ids": [1, 2, 3, 4],
            "ready_player_ids": [1, 2, 3, 4],
            "player_names": {"1": "A", "2": "B" * 24, "3": "C", "4": "D"},
            "locked_options": ["difficulty", "fragile_t", "level_threat_counts"],
        },
        True,
    )
    for field in EXPECTED_LOBBY_FIELDS:
        add(f"lobby-missing-{field}", modify(LOBBY, [field]), False)
    add("lobby-extra", modify(LOBBY, ["extra"], 1), False)
    for version in [2, 3, 4.5, "4", None]:
        add(f"lobby-version-{version!r}", modify(LOBBY, ["schema_version"], version), False)
    for field in ["revision", "config_revision", "lobby_cycle"]:
        for value in [-1, "0", 0.5]:
            add(
                f"lobby-{field}-{value!r}",
                modify(LOBBY, [field], value),
                False,
            )
    add("lobby-player-ids-empty-valid", modify(LOBBY, ["player_ids"], []), True)
    for value in ["players", None]:
        add(f"lobby-player-ids-type-{value!r}", modify(LOBBY, ["player_ids"], value), False)
    add("lobby-player-ids-five", modify(LOBBY, ["player_ids"], [1, 2, 3, 4, 5]), False)
    add("lobby-player-ids-duplicate", modify(LOBBY, ["player_ids"], [1, 1]), False)
    for value in [0, -1, "1", 1.5]:
        add(
            f"lobby-player-id-invalid-{value!r}",
            modify(LOBBY, ["player_ids"], [value]),
            False,
        )
    add("lobby-ready-ids-empty-valid", modify(LOBBY, ["ready_player_ids"], []), True)
    for value in ["ready", None]:
        add(
            f"lobby-ready-ids-type-{value!r}",
            modify(LOBBY, ["ready_player_ids"], value),
            False,
        )
    add(
        "lobby-ready-ids-five",
        modify(LOBBY, ["ready_player_ids"], [1, 2, 3, 4, 5]),
        False,
    )
    add(
        "lobby-ready-ids-duplicate",
        modify(LOBBY, ["ready_player_ids"], [1, 1]),
        False,
    )
    for value in [0, -1, "1", 1.5]:
        add(
            f"lobby-ready-id-invalid-{value!r}",
            modify(LOBBY, ["ready_player_ids"], [value]),
            False,
        )
    for value in [[], "names", None]:
        add(f"lobby-player-names-type-{value!r}", modify(LOBBY, ["player_names"], value), False)
    for key in ["0", "01", "abc", "-1"]:
        add(
            f"lobby-player-name-key-{key}",
            modify(LOBBY, ["player_names"], {key: "A"}),
            False,
        )
    add(
        "lobby-player-name-empty",
        modify(LOBBY, ["player_names", "10"], ""),
        False,
    )
    add(
        "lobby-player-name-too-long",
        modify(LOBBY, ["player_names", "10"], "A" * 25),
        False,
    )
    add(
        "lobby-player-name-number",
        modify(LOBBY, ["player_names", "10"], 1),
        False,
    )
    add(
        "lobby-match-config-legacy",
        modify(LOBBY, ["match_config", "mod_enabled"], True),
        False,
    )
    add(
        "lobby-match-config-version",
        modify(LOBBY, ["match_config", "schema_version"], 3),
        False,
    )
    add("lobby-locked-options-empty-valid", modify(LOBBY, ["locked_options"], []), True)
    for value in ["options", None]:
        add(
            f"lobby-locked-options-type-{value!r}",
            modify(LOBBY, ["locked_options"], value),
            False,
        )
    add(
        "lobby-locked-options-duplicate",
        modify(LOBBY, ["locked_options"], ["difficulty", "difficulty"]),
        False,
    )
    add(
        "lobby-locked-options-invalid",
        modify(LOBBY, ["locked_options"], ["unknown"]),
        False,
    )
    return cases


@pytest.mark.parametrize("payload,valid", _lobby_snapshot_cases())
def test_lobby_snapshot_schema(validate, payload, valid):
    errors = validate("lobby_snapshot.schema.json", payload)
    assert (not errors) is valid, errors


def _chat_entry_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("chat-positive-player", CHAT_ENTRY, True)
    add("chat-positive-system", CHAT_JOURNAL[1], True)
    add(
        "chat-boundaries",
        {
            "sequence": 1,
            "timestamp": 0,
            "author": "A" * 24,
            "text": "T" * 500,
            "system": True,
            "color": "",
        },
        True,
    )
    add("chat-minimal", {"sequence": 1, "timestamp": 0, "author": "A", "text": "T", "system": False, "color": "Y"}, True)
    for field in ["sequence", "timestamp", "author", "text", "system", "color"]:
        add(f"chat-missing-{field}", modify(CHAT_ENTRY, [field]), False)
    add("chat-extra", modify(CHAT_ENTRY, ["extra"], 1), False)
    for value in [0, -1, 1.5, "1", True]:
        add(f"chat-sequence-{value!r}", modify(CHAT_ENTRY, ["sequence"], value), False)
    for value in [-1, 1.5, "0", True]:
        add(f"chat-timestamp-{value!r}", modify(CHAT_ENTRY, ["timestamp"], value), False)
    for value in ["", "A" * 25, 1, None]:
        add(f"chat-author-{value!r}", modify(CHAT_ENTRY, ["author"], value), False)
    for value in ["", "T" * 501, 1, None]:
        add(f"chat-text-{value!r}", modify(CHAT_ENTRY, ["text"], value), False)
    for value in [0, "true", None]:
        add(f"chat-system-{value!r}", modify(CHAT_ENTRY, ["system"], value), False)
    for color in COLORS:
        add(f"chat-color-{color}", modify(CHAT_ENTRY, ["color"], color), True)
    for value in ["X", None, 1]:
        add(f"chat-color-invalid-{value!r}", modify(CHAT_ENTRY, ["color"], value), False)
    return cases


@pytest.mark.parametrize("payload,valid", _chat_entry_cases())
def test_chat_entry_schema(validate, payload, valid):
    errors = validate("chat_entry.schema.json", payload)
    assert (not errors) is valid, errors


def _chat_journal_cases():
    entries_50 = []
    for index in range(50):
        entries_50.append(
            {
                **CHAT_ENTRY,
                "sequence": index + 1,
            }
        )
    cases = [
        pytest.param(CHAT_JOURNAL, True, id="journal-positive"),
        pytest.param([], True, id="journal-empty"),
        pytest.param(entries_50, True, id="journal-fifty"),
        pytest.param(entries_50 + [entries_50[0]], False, id="journal-fifty-one"),
        pytest.param({}, False, id="journal-not-array-object"),
        pytest.param("journal", False, id="journal-not-array-string"),
        pytest.param(None, False, id="journal-null"),
        pytest.param([modify(CHAT_ENTRY, ["color"], "X")], False, id="journal-invalid-entry"),
        pytest.param(["not-an-entry"], False, id="journal-entry-not-object"),
    ]
    return cases


@pytest.mark.parametrize("payload,valid", _chat_journal_cases())
def test_chat_journal_schema(validate, payload, valid):
    errors = validate("chat_journal.schema.json", payload)
    assert (not errors) is valid, errors


COMMAND_ARGUMENTS = {
    "move": {"position": CELL},
    "stay": {},
    "replace_fragment": {"position": CELL},
    "extra_move": {},
    "end_turn": {},
    "place_turn_tile": {"exit": "north", "rotation": 0},
    "place_start": {"position": CELL, "rotation": 0},
    "place_setup_tile": {"exit": "north", "rotation": 0},
    "choose_fall_line": {"position": LINE},
    "choose_fall_landing": {"position": CELL},
    "scramble": {"position": CELL},
    "place_fall_tile": {"position": CELL, "rotation": 0},
    "claim_key": {},
    "decline_key": {},
    "pass_key": {"recipient": "R"},
    "resist_greed": {},
    "confirm_roll": {},
    "reroll_die": {"index": 0},
    "give_recovery_cube": {"type": "heal", "target": "R"},
    "roll_recovery_cube": {"type": "heal"},
}


def _command_request(command_kind, **overrides):
    payload = {
        "match_id": 1,
        "state_revision": 0,
        "request_id": 1,
        "kind": command_kind,
        **copy.deepcopy(COMMAND_ARGUMENTS[command_kind]),
    }
    payload.update(overrides)
    return payload


def _command_request_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    for kind in COMMAND_KINDS:
        add(f"request-positive-{kind}", _command_request(kind), True)
    add(
        "request-move-charge-true",
        _command_request("move", charge=True),
        True,
    )
    add(
        "request-move-charge-false",
        _command_request("move", charge=False),
        True,
    )
    add(
        "request-place-turn-tile-position",
        _command_request("place_turn_tile", position=CELL),
        True,
    )
    add(
        "request-place-setup-tile-position",
        _command_request("place_setup_tile", position=CELL),
        True,
    )
    add(
        "request-boundary-values",
        {
            "match_id": 1,
            "state_revision": 0,
            "request_id": 1,
            "kind": "place_fall_tile",
            "position": CELL_EDGE,
            "rotation": 3,
        },
        True,
    )
    for bad in [[], "command", None, 1]:
        add(f"request-not-object-{type(bad).__name__}", bad, False)
    for field in EXPECTED_COMMAND_REQUEST_FIELDS:
        add(f"request-stay-missing-{field}", modify(_command_request("stay"), [field]), False)
        add(f"request-move-missing-{field}", modify(_command_request("move"), [field]), False)
    for kind in COMMAND_KINDS:
        payload = _command_request(kind)
        for key in COMMAND_ARGUMENTS[kind]:
            add(
                f"request-{kind}-missing-{key}",
                modify(payload, [key]),
                False,
            )
        add(f"request-{kind}-extra-arg", modify(payload, ["unexpected"], 1), False)
    for extra in ["_actor", "_auto", "unknown"]:
        add(
            f"request-extra-{extra}",
            modify(_command_request("move"), [extra], 1),
            False,
        )
    for value in [0, -1, 1.5, "1", True, None]:
        add(
            f"request-request-id-{value!r}",
            _command_request("stay", request_id=value),
            False,
        )
    for value in [-1, 0.5, "0", True]:
        add(
            f"request-state-revision-{value!r}",
            _command_request("stay", state_revision=value),
            False,
        )
    for value in ["1", 1.5, True, None]:
        add(
            f"request-match-id-{value!r}",
            _command_request("stay", match_id=value),
            False,
        )
    for kind in ["", "unknown", 1, None]:
        add(f"request-kind-{kind!r}", _command_request("stay", kind=kind), False)
    add("request-move-position-line", _command_request("move", position=LINE), False)
    add("request-move-position-invalid", _command_request("move", position={"area": "cell"}), False)
    add("request-move-charge-string", _command_request("move", charge="true"), False)
    add("request-place-turn-tile-exit-invalid", _command_request("place_turn_tile", exit="up"), False)
    add("request-place-turn-tile-rotation-high", _command_request("place_turn_tile", rotation=4), False)
    add("request-place-turn-tile-position-line", _command_request("place_turn_tile", position=LINE), False)
    add("request-place-start-rotation-negative", _command_request("place_start", rotation=-1), False)
    add("request-place-start-position-line", _command_request("place_start", position=LINE), False)
    add("request-place-setup-tile-exit-invalid", _command_request("place_setup_tile", exit="up"), False)
    add("request-place-setup-tile-rotation-high", _command_request("place_setup_tile", rotation=4), False)
    add("request-place-setup-tile-position-line", _command_request("place_setup_tile", position=LINE), False)
    add("request-choose-fall-line-cell", _command_request("choose_fall_line", position=CELL), False)
    add("request-choose-fall-line-side-invalid", _command_request("choose_fall_line", position={**LINE, "side": "up"}), False)
    add("request-choose-fall-landing-line", _command_request("choose_fall_landing", position=LINE), False)
    add("request-scramble-line", _command_request("scramble", position=LINE), False)
    add("request-place-fall-tile-rotation-high", _command_request("place_fall_tile", rotation=4), False)
    add("request-place-fall-tile-position-line", _command_request("place_fall_tile", position=LINE), False)
    for kind in [k for k in COMMAND_KINDS if not COMMAND_ARGUMENTS[k]]:
        add(f"request-{kind}-unexpected-position", _command_request(kind, position=CELL), False)
    add("request-pass-key-recipient-invalid", _command_request("pass_key", recipient="X"), False)
    add("request-pass-key-recipient-empty", _command_request("pass_key", recipient=""), False)
    add("request-reroll-die-index-negative", _command_request("reroll_die", index=-1), False)
    add("request-reroll-die-index-fractional", _command_request("reroll_die", index=0.5), False)
    add("request-give-cube-type-invalid", _command_request("give_recovery_cube", type="attack"), False)
    add("request-give-cube-target-invalid", _command_request("give_recovery_cube", target="X"), False)
    add("request-roll-cube-type-invalid", _command_request("roll_recovery_cube", type="attack"), False)
    return cases


@pytest.mark.parametrize("payload,valid", _command_request_cases())
def test_command_request_schema(validate, payload, valid):
    errors = validate("command_request.schema.json", payload)
    assert (not errors) is valid, errors


def _command_result_cases():
    cases = []

    def add(label, payload, valid):
        cases.append(pytest.param(payload, valid, id=label))

    add("result-accepted-positive", RESULT_ACCEPTED, True)
    add("result-rejected-positive", RESULT_REJECTED, True)
    for kind in COMMAND_KINDS:
        add(
            f"result-accepted-kind-{kind}",
            {**RESULT_ACCEPTED, "kind": kind},
            True,
        )
    for code in REJECTION_CODES:
        accepted = code == "accepted"
        add(
            f"result-code-{code}",
            {**RESULT_REJECTED, "accepted": accepted, "code": code},
            True,
        )
    add(
        "result-boundaries",
        {
            "match_id": 0,
            "authoritative_match_id": 0,
            "request_id": 1,
            "kind": "",
            "accepted": False,
            "code": "no_active_match",
            "state_revision": 0,
        },
        True,
    )
    for field in EXPECTED_COMMAND_RESULT_FIELDS:
        add(f"result-missing-{field}", modify(RESULT_ACCEPTED, [field]), False)
    add("result-extra", modify(RESULT_ACCEPTED, ["extra"], 1), False)
    for value in [0, -1, 1.5, "1", True, None]:
        add(
            f"result-request-id-{value!r}",
            modify(RESULT_ACCEPTED, ["request_id"], value),
            False,
        )
    for field in ["match_id", "authoritative_match_id", "state_revision"]:
        for value in [-1, "0", 0.5, True]:
            add(
                f"result-{field}-{value!r}",
                modify(RESULT_ACCEPTED, [field], value),
                False,
            )
    for value in [1, None, []]:
        add(f"result-kind-{value!r}", modify(RESULT_REJECTED, ["kind"], value), False)
    add("result-kind-unknown-accepted", modify(RESULT_ACCEPTED, ["kind"], "unknown"), False)
    for value in [0, "true", None]:
        add(
            f"result-accepted-{value!r}",
            modify(RESULT_ACCEPTED, ["accepted"], value),
            False,
        )
    for value in ["unknown", "", 1, None]:
        add(
            f"result-code-invalid-{value!r}",
            modify(RESULT_ACCEPTED, ["code"], value),
            False,
        )
    add(
        "result-accepted-true-code-rejected",
        modify(RESULT_ACCEPTED, ["code"], "engine_rejected"),
        False,
    )
    add(
        "result-accepted-false-code-accepted",
        modify(RESULT_REJECTED, ["code"], "accepted"),
        False,
    )
    return cases


@pytest.mark.parametrize("payload,valid", _command_result_cases())
def test_command_result_schema(validate, payload, valid):
    errors = validate("command_result.schema.json", payload)
    assert (not errors) is valid, errors
