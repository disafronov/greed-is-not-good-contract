class_name MatchControlProjection
extends RefCounted

## Public control projection received by one client. It carries only the
## recipient-filtered decisions and public facts the server published; raw
## event queues, continuations and internal triggers never appear here.

enum Phase {
	SETUP_PLACE_START,
	SETUP_REVEAL_EXIT,
	PLAY,
	PLAY_REVEAL_EXIT,
	PLAY_EXTRA_MOVE_CHOICE,
	PLAY_EXTRA_MOVE,
	PLAY_CHOOSE_FALL_LINE,
	PLAY_FALL_LANDING,
	PLAY_FALL_PLACE_TILE,
	PLAY_SCRAMBLE,
	PLAY_CHOOSE_REPLACEMENT,
	RESOLVE_MONSTER_ATTACK,
	PLAY_GREED,
	RECOVERY,
	GAME_OVER,
}

const FRAGMENT := preload("res://addons/contract/runtime/game_common/projections/fragment_projection.gd")
const ROLL := preload("res://addons/contract/runtime/game_common/projections/roll_projection.gd")
const ROLL_SPEC := preload("res://addons/contract/runtime/game_common/projections/roll_spec_projection.gd")
const BOARD_POSITION := preload("res://addons/contract/runtime/game_common/projections/board_position_projection.gd")

## Public control snapshot keys. `pending_tile` and `pending_roll` are sent
## only to the recipient that owns the decision.
const SNAPSHOT_FIELDS: Array[String] = [
	"phase",
	"active_color",
	"roll_owner",
	"roll_reason",
	"roll_monster",
	"roll_color",
	"can_end_turn",
	"can_stay",
	"can_resist_greed",
	"can_extra_move",
	"victory_threshold",
	"initial_stress_limit",
	"recovery_can_give",
	"recovery_give_targets",
	"setup_index",
	"remaining_exits",
	"targets",
	"key_offers",
	"claim_key_color",
	"key_pickup_decision",
	"attack_hits",
	"attack_hit_monsters",
	"attack_monster",
	"moved_this_turn",
	"recovery_order",
	"recovery_round",
	"recovery_heal",
	"recovery_develop",
	"recovery_active_color",
	"victory",
	"defeat_reason",
	"revision",
	"result_verdict",
	"result_summary",
	"available_actions",
	"pending_tile_rotations",
]

var phase: int = Phase.SETUP_PLACE_START
var active_color: StringName = &""
var roll_owner: StringName = &""
var roll_reason := -1
var roll_monster: StringName = &""
var roll_color: StringName = &""
var can_end_turn := false
var can_stay := false
var can_resist_greed := false
var can_extra_move := false
var victory_threshold := 0
var initial_stress_limit := 0
var recovery_can_give := false
var recovery_give_targets: Array[StringName] = []
var setup_index := 0
var remaining_exits: Array[StringName] = []
var targets: Array[Dictionary] = []
var key_offers: Dictionary = {}
var claim_key_color: StringName = &""
var key_pickup_decision: StringName = &""
var attack_hits: Array[StringName] = []
var attack_hit_monsters: Array[StringName] = []
var attack_monster: StringName = &""
var moved_this_turn := false
var recovery_order: Array[StringName] = []
var recovery_round := 1
var recovery_heal: Dictionary = {}
var recovery_develop: Dictionary = {}
var recovery_active_color: StringName = &""
var victory := false
var defeat_reason: StringName = &""
var revision := 0
var result_verdict := ""
var result_summary := ""
var pending_tile: Variant = null
var pending_roll: Variant = null
## Server-derived legal action descriptors for this recipient. The client only
## binds them to the observation and renders them.
var available_actions: Array[Dictionary] = []
## Distinct orientations the recipient may choose for its pending fragment.
## Empty when the server orients it or there is no choice.
var pending_tile_rotations: Array[int] = []


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new()
	result.apply_snapshot(snapshot)
	return result


func apply_snapshot(snapshot: Dictionary) -> void:
	phase = clampi(
		int(snapshot.get("phase", Phase.SETUP_PLACE_START)),
		Phase.SETUP_PLACE_START,
		Phase.GAME_OVER
	)
	active_color = StringName(str(snapshot.get("active_color", "")))
	roll_owner = StringName(str(snapshot.get("roll_owner", "")))
	roll_reason = int(snapshot.get("roll_reason", -1))
	roll_monster = StringName(str(snapshot.get("roll_monster", "")))
	roll_color = StringName(str(snapshot.get("roll_color", "")))
	can_end_turn = bool(snapshot.get("can_end_turn", false))
	can_stay = bool(snapshot.get("can_stay", false))
	can_resist_greed = bool(snapshot.get("can_resist_greed", false))
	can_extra_move = bool(snapshot.get("can_extra_move", false))
	victory_threshold = maxi(0, int(snapshot.get("victory_threshold", 0)))
	initial_stress_limit = maxi(0, int(snapshot.get("initial_stress_limit", 0)))
	recovery_can_give = bool(snapshot.get("recovery_can_give", false))
	recovery_give_targets = _color_list(snapshot.get("recovery_give_targets", []))
	setup_index = maxi(0, int(snapshot.get("setup_index", 0)))
	remaining_exits = _color_list(snapshot.get("remaining_exits", []), true)
	targets.clear()
	for target: Variant in snapshot.get("targets", []):
		if target is Dictionary:
			targets.append(Dictionary(target).duplicate(true))
	key_offers.clear()
	var offers_snapshot: Variant = snapshot.get("key_offers", {})
	if offers_snapshot is Dictionary:
		for giver: Variant in offers_snapshot:
			var giver_color := StringName(str(giver))
			var recipients := _color_list(offers_snapshot[giver], true)
			if not giver_color.is_empty() and not recipients.is_empty():
				key_offers[giver_color] = recipients
	claim_key_color = StringName(str(snapshot.get("claim_key_color", "")))
	key_pickup_decision = StringName(str(snapshot.get("key_pickup_decision", "")))
	attack_hits = _color_list(snapshot.get("attack_hits", []))
	attack_monster = StringName(str(snapshot.get("attack_monster", &"")))
	attack_hit_monsters = _color_list(snapshot.get("attack_hit_monsters", []))
	if attack_hit_monsters.size() < attack_hits.size():
		while attack_hit_monsters.size() < attack_hits.size():
			attack_hit_monsters.append(attack_monster)
	moved_this_turn = bool(snapshot.get("moved_this_turn", false))
	recovery_order = _color_list(snapshot.get("recovery_order", []))
	recovery_round = maxi(1, int(snapshot.get("recovery_round", 1)))
	recovery_heal = _color_count_map(snapshot.get("recovery_heal", {}))
	recovery_develop = _color_count_map(snapshot.get("recovery_develop", {}))
	recovery_active_color = StringName(str(snapshot.get("recovery_active_color", "")))
	victory = bool(snapshot.get("victory", false))
	defeat_reason = StringName(str(snapshot.get("defeat_reason", "")))
	revision = maxi(0, int(snapshot.get("revision", 0)))
	result_verdict = str(snapshot.get("result_verdict", ""))
	result_summary = str(snapshot.get("result_summary", ""))
	available_actions.clear()
	for action: Variant in snapshot.get("available_actions", []):
		if action is Dictionary:
			available_actions.append(Dictionary(action).duplicate(true))
	pending_tile_rotations.clear()
	for rotation: Variant in snapshot.get("pending_tile_rotations", []):
		if rotation is int:
			pending_tile_rotations.append(int(rotation))
	var tile_snapshot: Variant = snapshot.get("pending_tile")
	pending_tile = (FRAGMENT.from_snapshot(tile_snapshot) if tile_snapshot is Dictionary else null)
	var roll_snapshot: Variant = snapshot.get("pending_roll")
	pending_roll = (ROLL.from_snapshot(roll_snapshot) if roll_snapshot is Dictionary else null)


func to_snapshot() -> Dictionary:
	var result := {
		"phase": phase,
		"active_color": str(active_color),
		"roll_owner": str(roll_owner),
		"roll_reason": roll_reason,
		"roll_monster": str(roll_monster),
		"roll_color": str(roll_color),
		"can_end_turn": can_end_turn,
		"can_stay": can_stay,
		"can_resist_greed": can_resist_greed,
		"can_extra_move": can_extra_move,
		"victory_threshold": victory_threshold,
		"initial_stress_limit": initial_stress_limit,
		"recovery_can_give": recovery_can_give,
		"recovery_give_targets": _color_strings(recovery_give_targets),
		"setup_index": setup_index,
		"remaining_exits": _color_strings(remaining_exits),
		"targets": targets.duplicate(true),
		"key_offers": _key_offers_snapshot(),
		"claim_key_color": str(claim_key_color),
		"key_pickup_decision": str(key_pickup_decision),
		"attack_hits": _color_strings(attack_hits),
		"attack_hit_monsters": _color_strings(attack_hit_monsters),
		"attack_monster": str(attack_monster),
		"moved_this_turn": moved_this_turn,
		"recovery_order": _color_strings(recovery_order),
		"recovery_round": recovery_round,
		"recovery_heal": _count_map_snapshot(recovery_heal),
		"recovery_develop": _count_map_snapshot(recovery_develop),
		"recovery_active_color": str(recovery_active_color),
		"victory": victory,
		"defeat_reason": str(defeat_reason),
		"revision": revision,
		"result_verdict": result_verdict,
		"result_summary": result_summary,
		"available_actions": available_actions.duplicate(true),
		"pending_tile_rotations": pending_tile_rotations.duplicate(),
	}
	if pending_tile != null:
		result["pending_tile"] = pending_tile.to_snapshot()
	if pending_roll != null:
		result["pending_roll"] = pending_roll.to_snapshot()
	return result


func has_target(position: Variant) -> bool:
	return not exit_for_position(position).is_empty() or not _target_for(position).is_empty()


func add_target(position: Variant, extra: Dictionary = {}) -> void:
	var target := {"position": _position_snapshot(position)}
	target.merge(extra)
	targets.append(target)


func target_for_position(position: Variant) -> Dictionary:
	return _target_for(position)


func exit_for_position(position: Variant) -> StringName:
	return StringName(str(target_for_position(position).get("exit", "")))


func _target_for(position: Variant) -> Dictionary:
	var key := _position_key(position)
	for target: Variant in targets:
		var entry := Dictionary(target)
		if _position_key(entry.get("position", {})) == key:
			return entry
	return {}


static func _position_key(value: Variant) -> String:
	if value == null:
		return ""
	if value is Dictionary:
		return BOARD_POSITION.from_snapshot(value).key()
	if value.has_method("key"):
		return str(value.call("key"))
	return str(value)


static func _position_snapshot(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value.duplicate(true)
	if value != null and value.has_method("to_snapshot"):
		return Dictionary(value.call("to_snapshot"))
	return {}


static func _color_list(values: Variant, deduplicate := false) -> Array[StringName]:
	var result: Array[StringName] = []
	if not values is Array:
		return result
	for value: Variant in values:
		var color := StringName(str(value))
		if color.is_empty():
			continue
		if deduplicate and result.has(color):
			continue
		result.append(color)
	return result


static func _color_strings(values: Array) -> Array[String]:
	var result: Array[String] = []
	for value: Variant in values:
		result.append(str(value))
	return result


static func _color_count_map(values: Variant) -> Dictionary:
	var result := {}
	if values is Dictionary:
		for key: Variant in values:
			var color := StringName(str(key))
			var count := maxi(0, int(values[key]))
			if not color.is_empty() and count > 0:
				result[color] = count
	return result


static func _count_map_snapshot(source: Dictionary) -> Dictionary:
	var result := {}
	for color: Variant in source:
		var count := int(source[color])
		if count > 0:
			result[str(color)] = count
	return result


func _key_offers_snapshot() -> Dictionary:
	var result := {}
	for giver: Variant in key_offers:
		var recipients: Array = key_offers[giver]
		result[str(giver)] = _color_strings(recipients)
	return result
