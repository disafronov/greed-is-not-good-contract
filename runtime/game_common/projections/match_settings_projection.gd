class_name MatchSettingsProjection
extends RefCounted

## Public standalone settings projection shared by the lobby snapshot, the
## rules reference and the MCP observations. Validation ranges, normalization
## and authoritative configuration checks stay on the server.

const FRAGMENT := preload("res://addons/contract/runtime/game_common/projections/fragment_projection.gd")
const PROTOCOL_VALIDATOR := preload("res://addons/contract/runtime/game_common/network/protocol_validator.gd")

const SCHEMA_VERSION := 3
const DEFAULT_DIFFICULTY_SIDES := 6
const SUPPORTED_DIFFICULTY_SIDES := [4, 6, 8, 10, 12, 20]
const UNCONFIGURED_VICTORY_TARGET := -1
## Fragment kinds that a level threat count may request. The server catalog
## reads this same list so a lobby never accepts a kind the engine rejects.
const SUPPORTED_THREAT_KINDS: Array[StringName] = [
	FRAGMENT.WORM,
	FRAGMENT.ABOMINATION,
	FRAGMENT.STRAIGHT_FISSURE,
	FRAGMENT.DIAGONAL_FISSURE,
	FRAGMENT.INSTABILITY_POINT,
]
const SNAPSHOT_FIELDS: Array[String] = [
	"schema_version",
	"difficulty_sides",
	"fragile_t",
	"victory_artifact_target",
	"level_threat_counts",
]

var difficulty_sides: int = DEFAULT_DIFFICULTY_SIDES
var fragile_t := false
var victory_artifact_target := UNCONFIGURED_VICTORY_TARGET
var level_threat_counts: Dictionary = {}


func _init(difficulty_value: int = DEFAULT_DIFFICULTY_SIDES, fragile := false) -> void:
	difficulty_sides = difficulty_value
	fragile_t = fragile


## Message describing an incompatible settings snapshot, or an empty string.
static func validate_snapshot(snapshot: Dictionary) -> String:
	return PROTOCOL_VALIDATOR.validate_match_settings(snapshot)


static func validate_level_threat_counts(raw: Variant) -> String:
	return PROTOCOL_VALIDATOR.validate_level_threat_counts(raw)


static func normalized_level_threat_counts(raw: Dictionary) -> Dictionary:
	var result := {}
	var levels: Array[String] = []
	for level_key: Variant in raw:
		levels.append(str(level_key))
	levels.sort_custom(func(a: String, b: String) -> bool: return int(a) < int(b))
	for level_text: String in levels:
		var source: Variant = raw.get(level_text, raw.get(int(level_text), {}))
		var counts := {}
		if source is Dictionary:
			for kind: Variant in source:
				counts[str(kind)] = int(source[kind])
		result[level_text] = counts
	return result


static func _is_integral(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		return value == floor(value)
	return false


## Strict decoder: null for a legacy or malformed settings snapshot.
static func from_snapshot(snapshot: Dictionary) -> MatchSettingsProjection:
	if not validate_snapshot(snapshot).is_empty():
		return null
	var result := MatchSettingsProjection.new(
		int(snapshot.get("difficulty_sides")), bool(snapshot.get("fragile_t"))
	)
	result.victory_artifact_target = int(snapshot.get("victory_artifact_target"))
	result.level_threat_counts = normalized_level_threat_counts(
		Dictionary(snapshot.get("level_threat_counts", {}))
	)
	return result


func to_snapshot() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"difficulty_sides": difficulty_sides,
		"fragile_t": fragile_t,
		"victory_artifact_target": victory_artifact_target,
		"level_threat_counts": normalized_level_threat_counts(level_threat_counts),
	}
