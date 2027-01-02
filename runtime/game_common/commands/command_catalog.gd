class_name CommandCatalog
extends RefCounted

## Public gameplay command identities, argument documentation and the command
## request/result envelope fields shared by both ends of the network contract.
## This file defines protocol shapes only; legality and rule validation remain
## server-side.

const COMMAND_REJECTION := preload("res://addons/contract/runtime/game_common/network/command_rejection.gd")
const PROTOCOL_VALIDATOR := preload("res://addons/contract/runtime/game_common/network/protocol_validator.gd")

## Correlation fields carried by one gameplay command request. Additional
## command arguments are merged into the same dictionary.
const REQUEST_FIELDS: Array[String] = ["match_id", "state_revision", "request_id", "kind"]

## Fields carried by one authoritative command result acknowledgement.
const RESULT_FIELDS: Array[String] = [
	"match_id",
	"authoritative_match_id",
	"request_id",
	"kind",
	"accepted",
	"code",
	"state_revision",
]

## Complete supported command surface, in stable presentation order.
const KINDS: Array[StringName] = [
	&"move",
	&"stay",
	&"replace_fragment",
	&"extra_move",
	&"end_turn",
	&"place_turn_tile",
	&"place_start",
	&"place_setup_tile",
	&"choose_fall_line",
	&"choose_fall_landing",
	&"scramble",
	&"place_fall_tile",
	&"claim_key",
	&"decline_key",
	&"pass_key",
	&"resist_greed",
	&"confirm_roll",
	&"reroll_die",
	&"give_recovery_cube",
	&"roll_recovery_cube",
]

## Argument names and phase descriptions for the public command documentation.
const DOCUMENTATION: Dictionary = {
	"move":
	{
		"arguments": {"position": "board position object", "charge": "optional bool"},
		"phase": "PLAY, PLAY_GREED, PLAY_EXTRA_MOVE",
	},
	"stay": {"arguments": {}, "phase": "PLAY"},
	"end_turn": {"arguments": {}, "phase": "PLAY, PLAY_EXTRA_MOVE_CHOICE, PLAY_EXTRA_MOVE"},
	"extra_move": {"arguments": {}, "phase": "PLAY, PLAY_EXTRA_MOVE_CHOICE"},
	"resist_greed": {"arguments": {}, "phase": "PLAY_GREED, PLAY_EXTRA_MOVE"},
	"place_start":
	{
		"arguments": {"position": "board position object", "rotation": "int 0..3"},
		"phase": "SETUP_PLACE_START",
	},
	"place_setup_tile":
	{
		"arguments": {"exit": "north|east|south|west", "rotation": "int 0..3"},
		"phase": "SETUP_REVEAL_EXIT",
	},
	"place_turn_tile":
	{
		"arguments": {"exit": "north|east|south|west", "rotation": "int 0..3"},
		"phase": "PLAY_REVEAL_EXIT",
	},
	"replace_fragment":
	{
		"arguments": {"position": "board position object"},
		"phase": "PLAY_CHOOSE_REPLACEMENT",
	},
	"scramble": {"arguments": {"position": "board position object"}, "phase": "PLAY_SCRAMBLE"},
	"choose_fall_line":
	{
		"arguments": {"position": "line position object"},
		"phase": "PLAY_CHOOSE_FALL_LINE",
	},
	"choose_fall_landing":
	{
		"arguments": {"position": "board position object"},
		"phase": "PLAY_FALL_LANDING",
	},
	"place_fall_tile":
	{
		"arguments": {"position": "board position object", "rotation": "int 0..3"},
		"phase": "PLAY_FALL_PLACE_TILE",
	},
	"reroll_die": {"arguments": {"index": "int die index"}, "phase": "local pending roll"},
	"confirm_roll": {"arguments": {}, "phase": "local pending roll"},
	"claim_key": {"arguments": {}, "phase": "key pickup decision"},
	"decline_key": {"arguments": {}, "phase": "key pickup decision"},
	"pass_key": {"arguments": {"recipient": "colour R|G|B|Y"}, "phase": "key pass offer"},
	"roll_recovery_cube": {"arguments": {"type": "heal|develop"}, "phase": "RECOVERY"},
	"give_recovery_cube":
	{
		"arguments": {"type": "heal|develop", "target": "colour R|G|B|Y"},
		"phase": "RECOVERY",
	},
}


## Whether the shared network contract recognizes this command kind.
static func is_supported(kind: StringName) -> bool:
	return KINDS.has(kind)


## Public command documentation entries in stable order.
static func entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for kind: StringName in KINDS:
		var documented: Dictionary = DOCUMENTATION.get(str(kind), {})
		(
			result
			. append(
				{
					"kind": str(kind),
					"arguments": Dictionary(documented.get("arguments", {})),
					"phase": str(documented.get("phase", "")),
				}
			)
		)
	return result


## Adds the observed match identity and state revision to one command without
## overwriting fields the caller already bound.
static func bind_command(command: Dictionary, match_id: int, state_revision: int) -> Dictionary:
	var result := command.duplicate(true)
	if not result.has("match_id"):
		result["match_id"] = match_id
	if not result.has("state_revision"):
		result["state_revision"] = state_revision
	return result


## Base authoritative result envelope before validation fills correlation and
## outcome fields.
static func command_result_base() -> Dictionary:
	return {
		"match_id": 0,
		"authoritative_match_id": 0,
		"request_id": 0,
		"kind": "",
		"accepted": false,
		"code": COMMAND_REJECTION.INVALID_COMMAND,
		"state_revision": 0,
	}


## Validates and normalizes one command result acknowledgement. Malformed
## payloads return an empty dictionary instead of synthetic defaults.
static func normalize_command_result(result: Dictionary) -> Dictionary:
	return PROTOCOL_VALIDATOR.normalize_command_result(result)
