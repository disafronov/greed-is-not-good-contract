class_name MatchTableProjection
extends RefCounted

## Public open-table projection received by a client. It contains only the
## published table facts; never RNG or the ordered draw pile or
## engine internals.

const BOARD := preload("res://addons/contract/runtime/game_common/projections/board_projection.gd")
const LEVEL := preload("res://addons/contract/runtime/game_common/projections/level_projection.gd")
const TURN := preload("res://addons/contract/runtime/game_common/projections/turn_projection.gd")
const PRISONER := preload("res://addons/contract/runtime/game_common/projections/prisoner_projection.gd")

var board: RefCounted = BOARD.new()
var prisoners: Dictionary = {}
var level: RefCounted = LEVEL.new()
var turn: RefCounted = TURN.new()
var gold := 0
var artifacts := 0


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new()
	result.apply_snapshot(snapshot)
	return result


func apply_snapshot(snapshot: Dictionary) -> void:
	board = BOARD.from_snapshot(Dictionary(snapshot.get("board", {})))
	level = LEVEL.from_snapshot(Dictionary(snapshot.get("level", {})))
	turn = TURN.from_snapshot(Dictionary(snapshot.get("turn", {})))
	gold = maxi(0, int(snapshot.get("gold", 0)))
	artifacts = maxi(0, int(snapshot.get("artifacts", 0)))
	prisoners.clear()
	for prisoner_snapshot: Variant in snapshot.get("prisoners", []):
		var current = PRISONER.from_snapshot(Dictionary(prisoner_snapshot))
		if not current.color.is_empty():
			prisoners[current.color] = current


func prisoner(color: StringName) -> Variant:
	return prisoners.get(color)


func artifacts_total() -> int:
	return artifacts


func to_snapshot() -> Dictionary:
	var colors: Array[String] = []
	for color: StringName in prisoners:
		colors.append(str(color))
	colors.sort()
	var prisoner_snapshots: Array[Dictionary] = []
	for color: String in colors:
		prisoner_snapshots.append(prisoners[StringName(color)].to_snapshot())
	return {
		"board": board.to_snapshot(),
		"prisoners": prisoner_snapshots,
		"level": level.to_snapshot(),
		"turn": turn.to_snapshot(),
		"gold": gold,
		"artifacts": artifacts,
	}
