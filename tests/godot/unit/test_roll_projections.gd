extends GdUnitTestSuite

## Unit tests for die, roll spec and pending roll projections.

const DieProjection := preload("res://addons/common/runtime/projections/die_projection.gd")
const RollSpecProjection := preload(
	"res://addons/common/runtime/projections/roll_spec_projection.gd"
)
const RollProjection := preload("res://addons/common/runtime/projections/roll_projection.gd")


class Actor:
	extends RefCounted

	var color: StringName = &"G"


func _die_snapshot(raw: int = 3, sides: int = 6) -> Dictionary:
	return {
		"raw": raw,
		"sides": sides,
		"rerolled": false,
		"effective": raw,
	}


func _spec_snapshot() -> Dictionary:
	return {
		"actor": "G",
		"dice_count": 2,
		"sides": 6,
		"reason": RollSpecProjection.RollReason.MONSTER_ATTACK,
		"context": {"monster": "worm"},
		"reroll_policy": RollSpecProjection.RerollPolicy.FORBIDDEN,
	}


func test_die_projection_defaults_clamps_sides_and_roundtrips() -> void:
	var defaults := DieProjection.new()
	assert_int(defaults.raw).is_equal(0)
	assert_int(defaults.sides).is_equal(6)
	assert_bool(defaults.rerolled).is_false()
	assert_int(defaults.effective).is_equal(0)
	assert_int(defaults.effective_value()).is_equal(0)
	assert_int(DieProjection.new(4, 1, true, 3).sides).is_equal(2)
	assert_int(DieProjection.new(4, -3, true, 3).sides).is_equal(2)
	var parsed := DieProjection.from_snapshot(
		{"raw": 5, "sides": 0, "rerolled": true, "effective": 2}
	)
	assert_int(parsed.sides).is_equal(2)
	assert_int(parsed.effective_value()).is_equal(2)
	assert_dict(parsed.to_snapshot()).is_equal(
		{"raw": 5, "sides": 2, "rerolled": true, "effective": 2}
	)
	var empty := DieProjection.from_snapshot({})
	assert_dict(empty.to_snapshot()).is_equal(
		{"raw": 0, "sides": 6, "rerolled": false, "effective": 0}
	)


func test_roll_spec_projection_constructor_normalizes_inputs() -> void:
	var from_null := RollSpecProjection.new(null, 0, 1, 2, {"monster": "worm"})
	assert_str(from_null.actor).is_equal("")
	assert_int(from_null.dice_count).is_equal(1)
	assert_int(from_null.sides).is_equal(2)
	assert_int(from_null.reason).is_equal(2)
	assert_dict(from_null.context).is_equal({"monster": "worm"})
	var from_string_name := RollSpecProjection.new(&"R", -2, 20)
	assert_str(from_string_name.actor).is_equal("R")
	assert_int(from_string_name.dice_count).is_equal(1)
	assert_int(from_string_name.sides).is_equal(20)
	var actor := Actor.new()
	var from_object := RollSpecProjection.new(actor, 3, 12, 4, {}, 1)
	assert_str(from_object.actor).is_equal("G")
	assert_int(from_object.dice_count).is_equal(3)
	assert_int(from_object.sides).is_equal(12)
	assert_int(from_object.reason).is_equal(4)
	assert_int(from_object.reroll_policy).is_equal(1)
	assert_int(from_object.to_snapshot()["reroll_policy"]).is_equal(1)


func test_roll_spec_projection_from_and_to_snapshot_copy_context() -> void:
	var source := _spec_snapshot()
	var spec := RollSpecProjection.from_snapshot(source)
	assert_dict(spec.to_snapshot()).is_equal(_spec_snapshot())
	source["context"]["monster"] = "abomination"
	assert_dict(spec.context).is_equal({"monster": "worm"})
	var snapshot: Dictionary = spec.to_snapshot()
	snapshot["context"]["monster"] = "abomination"
	assert_dict(spec.context).is_equal({"monster": "worm"})
	var defaults := RollSpecProjection.from_snapshot({})
	assert_str(defaults.actor).is_equal("")
	assert_int(defaults.dice_count).is_equal(1)
	assert_int(defaults.sides).is_equal(6)
	assert_int(defaults.reason).is_equal(RollSpecProjection.RollReason.SCALE_CHECK)
	assert_int(defaults.reroll_policy).is_equal(RollSpecProjection.RerollPolicy.ALLOWED)


func test_roll_projection_from_snapshot_normalizes_dice_and_bounds() -> void:
	var snapshot := {
		"spec": _spec_snapshot(),
		"dice": [_die_snapshot(3), "ignored", _die_snapshot(6, 8)],
		"sum": -4,
		"resolved": true,
		"confirmed": true,
		"can_reroll": true,
	}
	var roll := RollProjection.from_snapshot(snapshot)
	assert_object(roll.spec).is_not_null()
	assert_str(roll.spec.actor).is_equal("G")
	assert_int(roll.dice.size()).is_equal(2)
	assert_int(roll.sum).is_equal(0)
	assert_bool(roll.resolved).is_true()
	assert_bool(roll.confirmed).is_true()
	assert_bool(roll.can_reroll).is_true()
	assert_int(roll.effective_value(0)).is_equal(3)
	assert_int(roll.raw_value(1)).is_equal(6)
	assert_int(roll.effective_value(-1)).is_equal(0)
	assert_int(roll.effective_value(2)).is_equal(0)
	assert_int(roll.raw_value(-1)).is_equal(0)
	assert_int(roll.raw_value(2)).is_equal(0)
	(
		assert_dict(roll.to_snapshot())
		. is_equal(
			{
				"spec": _spec_snapshot(),
				"dice": [_die_snapshot(3), _die_snapshot(6, 8)],
				"sum": 0,
				"resolved": true,
				"confirmed": true,
				"can_reroll": true,
			}
		)
	)


func test_roll_projection_defaults_and_missing_spec() -> void:
	var defaults := RollProjection.new()
	assert_object(defaults.spec).is_null()
	assert_array(defaults.dice).is_empty()
	assert_int(defaults.sum).is_equal(0)
	assert_bool(defaults.resolved).is_false()
	assert_bool(defaults.confirmed).is_false()
	assert_bool(defaults.can_reroll).is_false()
	(
		assert_dict(defaults.to_snapshot())
		. is_equal(
			{
				"spec": null,
				"dice": [],
				"sum": 0,
				"resolved": false,
				"confirmed": false,
				"can_reroll": false,
			}
		)
	)
	var empty := RollProjection.from_snapshot({"spec": "invalid", "dice": []})
	assert_object(empty.spec).is_null()
	assert_int(empty.effective_value(0)).is_equal(0)
	assert_int(empty.raw_value(0)).is_equal(0)
