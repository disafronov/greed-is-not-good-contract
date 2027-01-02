class_name BoardProjection
extends RefCounted

## Public board projection keyed by coordinate. Mutation helpers only maintain
## this local table-of-record for fixtures and presentation; they never
## evaluate rules or authorize gameplay.

const BOARD_CELL := preload("res://addons/contract/runtime/game_common/projections/board_cell_projection.gd")
const BOARD_POSITION := preload("res://addons/contract/runtime/game_common/projections/board_position_projection.gd")
const FRAGMENT := preload("res://addons/contract/runtime/game_common/projections/fragment_projection.gd")

var _cells: Dictionary = {}


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new()
	for cell_snapshot: Variant in snapshot.get("cells", []):
		var cell = BOARD_CELL.from_snapshot(Dictionary(cell_snapshot))
		if not cell.is_empty():
			result._cells[cell.position.key()] = cell
	return result


func cell_at(position: Variant) -> Variant:
	return _cells.get(_position_key(position))


func place_tile(position: Variant, tile: Variant) -> void:
	var cell = _cell_or_create(position)
	cell.tile = _fragment_from(tile)


func remove_tile(position: Variant) -> Variant:
	var cell = cell_at(position)
	if cell == null:
		return null
	var tile = cell.tile
	cell.tile = null
	_remove_if_empty(cell)
	return tile


func add_treasure(position: Variant, count := 1) -> void:
	if count <= 0:
		return
	_cell_or_create(position).treasures += count


func treasure_count_at(position: Variant) -> int:
	var cell = cell_at(position)
	return cell.treasures if cell != null else 0


func remove_treasure(position: Variant) -> bool:
	var cell = cell_at(position)
	if cell == null or cell.treasures <= 0:
		return false
	cell.treasures -= 1
	_remove_if_empty(cell)
	return true


func move_occupant(color: StringName, destination: Variant) -> void:
	for current in _cells.values():
		current.remove_occupant(color)
		_remove_if_empty(current)
	_cell_or_create(destination).add_occupant(color)


func position_of(color: StringName) -> Variant:
	for current in _cells.values():
		if current.occupants.has(color):
			return current.position
	return null


func to_snapshot() -> Dictionary:
	var keys := _cells.keys()
	keys.sort()
	var cell_snapshots: Array[Dictionary] = []
	for key: String in keys:
		cell_snapshots.append(_cells[key].to_snapshot())
	return {"cells": cell_snapshots}


func _cell_or_create(position: Variant) -> Variant:
	var key := _position_key(position)
	var current: Variant = _cells.get(key)
	if current == null:
		current = BOARD_CELL.new(_position_from(position))
		_cells[key] = current
	return current


func _remove_if_empty(cell: Variant) -> void:
	if cell.is_empty():
		_cells.erase(cell.position.key())


static func _fragment_from(value: Variant) -> Variant:
	if value == null:
		return null
	if value is Dictionary:
		return FRAGMENT.from_snapshot(value)
	if value.get_script() == FRAGMENT:
		return value
	if value.has_method("to_snapshot"):
		return FRAGMENT.from_snapshot(Dictionary(value.call("to_snapshot")))
	return FRAGMENT.from_snapshot(Dictionary(value))


static func _position_from(value: Variant) -> RefCounted:
	if value == null:
		return BOARD_POSITION.cell(0, 0)
	if value is RefCounted and value.get_script() == BOARD_POSITION:
		return value
	if value.has_method("to_snapshot"):
		return BOARD_POSITION.from_snapshot(Dictionary(value.call("to_snapshot")))
	return BOARD_POSITION.from_snapshot(Dictionary(value))


static func _position_key(value: Variant) -> String:
	if value == null:
		return ""
	if value is Dictionary:
		return BOARD_POSITION.from_snapshot(value).key()
	if value.has_method("key"):
		return str(value.call("key"))
	return str(value)
