class_name MatchTableProjection
extends RefCounted

## Public open-table projection received by a client. It contains only the
## published table facts; never RNG or the ordered draw pile or
## engine internals.

const BOARD := preload("res://addons/common/runtime/projections/board_projection.gd")
const LEVEL := preload("res://addons/common/runtime/projections/level_projection.gd")
const TURN := preload("res://addons/common/runtime/projections/turn_projection.gd")
const LOOTER := preload("res://addons/common/runtime/projections/looter_projection.gd")

var board: RefCounted = BOARD.new()
var looters: Dictionary = {}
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
	looters.clear()
	for looter_snapshot: Variant in snapshot.get("looters", []):
		var current = LOOTER.from_snapshot(Dictionary(looter_snapshot))
		if not current.color.is_empty():
			looters[current.color] = current


func looter(color: StringName) -> Variant:
	return looters.get(color)


func artifacts_total() -> int:
	return artifacts


func to_snapshot() -> Dictionary:
	var colors: Array[String] = []
	for color: StringName in looters:
		colors.append(str(color))
	colors.sort()
	var looter_snapshots: Array[Dictionary] = []
	for color: String in colors:
		looter_snapshots.append(looters[StringName(color)].to_snapshot())
	return {
		"board": board.to_snapshot(),
		"looters": looter_snapshots,
		"level": level.to_snapshot(),
		"turn": turn.to_snapshot(),
		"gold": gold,
		"artifacts": artifacts,
	}
