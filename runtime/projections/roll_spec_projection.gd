class_name RollSpecProjection
extends RefCounted

## Public roll request facts. Dice resolution, reroll invariants and legality
## stay on the server; only the published spec and reason codes cross the wire.

enum RollReason {
	SCALE_CHECK,
	MONSTER_ATTACK,
	TREASURE_SEARCH,
	GREED_RESIST,
	RECOVERY_EFFECT,
	GOLD_CAP,
	TREASURE_PLACEMENT,
	TREASURE_PICKUP,
}

enum RerollPolicy {
	ALLOWED,
	FORBIDDEN,
}

var actor: String = ""
var dice_count := 1
var sides := 6
var reason := RollReason.SCALE_CHECK
var context: Dictionary = {}
var reroll_policy := RerollPolicy.ALLOWED


func _init(
	actor_arg: Variant = null,
	dice_count_arg: int = 1,
	sides_arg: int = 6,
	reason_arg: int = RollReason.SCALE_CHECK,
	context_arg: Dictionary = {},
	reroll_policy_arg: int = RerollPolicy.ALLOWED,
) -> void:
	if actor_arg == null:
		actor = ""
	elif actor_arg is String or actor_arg is StringName:
		actor = str(actor_arg)
	elif actor_arg is Object and actor_arg.get("color") != null:
		actor = str(actor_arg.get("color"))
	dice_count = max(dice_count_arg, 1)
	sides = max(sides_arg, 2)
	reason = reason_arg
	context = context_arg.duplicate(true)
	reroll_policy = reroll_policy_arg


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new(
		str(snapshot.get("actor", "")),
		int(snapshot.get("dice_count", 1)),
		int(snapshot.get("sides", 6)),
		int(snapshot.get("reason", RollReason.SCALE_CHECK)),
		Dictionary(snapshot.get("context", {})).duplicate(true),
		int(snapshot.get("reroll_policy", RerollPolicy.ALLOWED))
	)
	return result


func to_snapshot() -> Dictionary:
	return {
		"actor": actor,
		"dice_count": dice_count,
		"sides": sides,
		"reason": reason,
		"context": context.duplicate(true),
		"reroll_policy": reroll_policy,
	}
