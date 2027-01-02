class_name RollProjection
extends RefCounted

## Public pending-roll projection sent only to its roller. Dice values, the
## spec and the server-published reroll decision cross the wire; no roll rules
## run on the client.

const SPEC := preload("res://addons/contract/runtime/game_common/projections/roll_spec_projection.gd")
const DIE := preload("res://addons/contract/runtime/game_common/projections/die_projection.gd")

var spec: RefCounted = null
var dice: Array = []
var sum := 0
var resolved := false
var confirmed := false
## Published by the server; the client never recomputes reroll legality.
var can_reroll := false


func _init(spec_arg: RefCounted = null) -> void:
	spec = spec_arg


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var spec_snapshot: Variant = snapshot.get("spec")
	var result = new(SPEC.from_snapshot(spec_snapshot) if spec_snapshot is Dictionary else null)
	for die_snapshot: Variant in snapshot.get("dice", []):
		if die_snapshot is Dictionary:
			result.dice.append(DIE.from_snapshot(Dictionary(die_snapshot)))
	result.sum = maxi(0, int(snapshot.get("sum", 0)))
	result.resolved = bool(snapshot.get("resolved", false))
	result.confirmed = bool(snapshot.get("confirmed", false))
	result.can_reroll = bool(snapshot.get("can_reroll", false))
	return result


func effective_value(index: int) -> int:
	if index < 0 or index >= dice.size():
		return 0
	return int(dice[index].effective)


func raw_value(index: int) -> int:
	if index < 0 or index >= dice.size():
		return 0
	return int(dice[index].raw)


func to_snapshot() -> Dictionary:
	var dice_snapshots: Array[Dictionary] = []
	for die: Variant in dice:
		dice_snapshots.append(die.to_snapshot())
	return {
		"spec": spec.to_snapshot() if spec != null else null,
		"dice": dice_snapshots,
		"sum": sum,
		"resolved": resolved,
		"confirmed": confirmed,
		"can_reroll": can_reroll,
	}
