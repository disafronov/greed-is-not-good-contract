class_name TurnProjection
extends RefCounted

## Public round-order projection. The order is authoritative on the server;
## this DTO only reads and stores the published queue shape.

var cursor := 0
var round_number := 1
var _players: Array[StringName] = []
var _order: Array[StringName] = []


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new()
	var queue: Dictionary = Dictionary(snapshot.get("round_queue", {}))
	if queue.is_empty() and snapshot.has("order"):
		queue = {
			"players": snapshot.get("order", []),
			"order": snapshot.get("order", []),
			"cursor": snapshot.get("current_index", 0),
		}
	for color: Variant in queue.get("players", []):
		var color_name := StringName(str(color))
		if not result._players.has(color_name):
			result._players.append(color_name)
	for color: Variant in queue.get("order", []):
		var color_name := StringName(str(color))
		if result._players.has(color_name) and not result._order.has(color_name):
			result._order.append(color_name)
	result.cursor = clampi(int(queue.get("cursor", 0)), 0, result._order.size())
	result.round_number = maxi(1, int(snapshot.get("round_number", 1)))
	return result


func set_order(colors: Array) -> void:
	_players.clear()
	for color: Variant in colors:
		var color_name := StringName(str(color))
		if not _players.has(color_name):
			_players.append(color_name)
	_order = _players.duplicate()
	cursor = 0
	round_number = 1


func seek_index(index: int) -> void:
	cursor = clampi(index, 0, _order.size())


func current_color() -> StringName:
	return _order[cursor] if cursor < _order.size() else &""


func entries() -> Array[StringName]:
	return _order.slice(cursor)


func players() -> Array[StringName]:
	return _players.duplicate()


func round_order() -> Array[StringName]:
	return _order.duplicate()


func to_snapshot() -> Dictionary:
	return {
		"round_queue":
		{
			"players": _players.map(func(color: StringName) -> String: return str(color)),
			"order": _order.map(func(color: StringName) -> String: return str(color)),
			"cursor": cursor,
		},
		"round_number": round_number,
	}
