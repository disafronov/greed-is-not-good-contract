class_name BoardCellProjection
extends RefCounted

## Public cell projection: its coordinate, optional fragment, public occupants
## and treasure markers. It holds no rules or authority.

const BOARD_POSITION := preload("res://addons/contract/runtime/game_common/projections/board_position_projection.gd")
const FRAGMENT := preload("res://addons/contract/runtime/game_common/projections/fragment_projection.gd")

var position: RefCounted = null
var tile: Variant = null
var occupants: Array[StringName] = []
var treasures := 0


func _init(position_value: RefCounted = null) -> void:
	position = position_value if position_value != null else BOARD_POSITION.cell(0, 0)


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new(BOARD_POSITION.from_snapshot(Dictionary(snapshot.get("position", {}))))
	var tile_snapshot: Variant = snapshot.get("tile", null)
	if tile_snapshot is Dictionary:
		result.tile = FRAGMENT.from_snapshot(tile_snapshot)
	for color: Variant in snapshot.get("occupants", []):
		var color_name := StringName(str(color))
		if not result.occupants.has(color_name):
			result.occupants.append(color_name)
	result.occupants.sort_custom(
		func(left: StringName, right: StringName) -> bool: return str(left) < str(right)
	)
	result.treasures = max(0, int(snapshot.get("treasures", 0)))
	return result


func add_occupant(color: StringName) -> bool:
	if occupants.has(color):
		return false
	occupants.append(color)
	occupants.sort_custom(
		func(left: StringName, right: StringName) -> bool: return str(left) < str(right)
	)
	return true


func remove_occupant(color: StringName) -> bool:
	var occupant_index := occupants.find(color)
	if occupant_index == -1:
		return false
	occupants.remove_at(occupant_index)
	return true


func is_empty() -> bool:
	return tile == null and occupants.is_empty() and treasures <= 0


func to_snapshot() -> Dictionary:
	var result := {
		"position": position.to_snapshot(),
		"occupants": occupants.map(func(color: StringName) -> String: return str(color)),
	}
	if tile != null:
		result["tile"] = tile.to_snapshot()
	if treasures > 0:
		result["treasures"] = treasures
	return result
