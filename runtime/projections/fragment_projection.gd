class_name FragmentProjection
extends RefCounted

## Public fragment projection: the printed facts of one floor fragment and the
## public kind and direction identifiers. Opening geometry, rotation variants
## and every rule stay server-side; orientation choices and previews are
## published by the server in the control projection.

const START := &"start"
const STRAIGHT := &"straight"
const T := &"t"
const CROSS := &"cross"
const WORM := &"worm"
const ABOMINATION := &"abomination"
const STRAIGHT_FISSURE := &"straight_fissure"
const DIAGONAL_FISSURE := &"diagonal_fissure"
const INSTABILITY_POINT := &"instability_point"
const KEY := &"key"
const GATE := &"gate"

const NORTH := &"north"
const EAST := &"east"
const SOUTH := &"south"
const WEST := &"west"
const DIRECTIONS: Array[StringName] = [NORTH, EAST, SOUTH, WEST]

var kind: StringName
var rotation := 0
var is_armed := false
var is_pit := false
var has_key := false
var monster := &""
var crumbling_variant := false


func _init(kind_value: StringName = &"") -> void:
	kind = kind_value


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new(StringName(str(snapshot.get("kind", ""))))
	result.rotation = posmod(int(snapshot.get("rotation", 0)), 4)
	result.is_armed = bool(snapshot.get("is_armed", false))
	result.is_pit = bool(snapshot.get("is_pit", false))
	result.has_key = bool(snapshot.get("has_key", false))
	result.monster = StringName(str(snapshot.get("monster", "")))
	result.crumbling_variant = bool(snapshot.get("crumbling_variant", false))
	return result


func to_snapshot() -> Dictionary:
	return {
		"kind": str(kind),
		"rotation": rotation,
		"is_armed": is_armed,
		"is_pit": is_pit,
		"has_key": has_key,
		"monster": str(monster),
		"crumbling_variant": crumbling_variant,
	}
