class_name DieProjection
extends RefCounted

## Public die face projection. The server publishes the effective value so the
## client never derives reroll rules. A missing wire field falls back to the
## neutral zero instead of reconstructing a gameplay outcome.

var raw := 0
var sides := 6
var rerolled := false
var effective := 0


func _init(
	raw_value: int = 0, sides_value: int = 6, rerolled_value: bool = false, effective_value: int = 0
) -> void:
	raw = raw_value
	sides = maxi(2, sides_value)
	rerolled = rerolled_value
	effective = effective_value


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var raw_value := int(snapshot.get("raw", 0))
	var sides_value := maxi(2, int(snapshot.get("sides", 6)))
	var rerolled_value := bool(snapshot.get("rerolled", false))
	var effective_value := int(snapshot.get("effective", 0))
	return new(raw_value, sides_value, rerolled_value, effective_value)


func effective_value() -> int:
	return effective


func to_snapshot() -> Dictionary:
	return {
		"raw": raw,
		"sides": sides,
		"rerolled": rerolled,
		"effective": effective,
	}
