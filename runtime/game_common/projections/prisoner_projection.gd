class_name PrisonerProjection
extends RefCounted

## Public prisoner projection: the printed resources and falling marker shown
## to every recipient. No rules or server mutation live here.

const BOARD_POSITION := preload("res://addons/contract/runtime/game_common/projections/board_position_projection.gd")

var color: StringName
var stress := 0
var stress_limit := 0
var has_key := false
var fall_line: RefCounted = null
var candle_lit := true


func _init(color_value: StringName = &"") -> void:
	color = color_value


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new(StringName(str(snapshot.get("color", ""))))
	result.stress = max(0, int(snapshot.get("stress", 0)))
	result.stress_limit = max(0, int(snapshot.get("stress_limit", 0)))
	result.has_key = bool(snapshot.get("has_key", false))
	result.candle_lit = bool(snapshot.get("candle_lit", true))
	var line_snapshot: Variant = snapshot.get("fall_line")
	if line_snapshot is Dictionary:
		result.fall_line = BOARD_POSITION.from_snapshot(line_snapshot)
	return result


func to_snapshot() -> Dictionary:
	return {
		"color": str(color),
		"stress": stress,
		"stress_limit": stress_limit,
		"has_key": has_key,
		"candle_lit": candle_lit,
		"fall_line": fall_line.to_snapshot() if fall_line != null else null,
	}


func is_falling() -> bool:
	return fall_line != null
