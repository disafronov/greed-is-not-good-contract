extends GdUnitTestSuite

## Unit tests for the recipient-filtered match control projection.

const MatchControlProjection := preload(
	"res://addons/common/runtime/projections/match_control_projection.gd"
)
const BoardPositionProjection := preload(
	"res://addons/common/runtime/projections/board_position_projection.gd"
)
const Fixtures := preload("res://tests/unit/fixtures.gd")


func _roll_snapshot(actor: String = "G") -> Dictionary:
	return {
		"spec":
		{
			"actor": actor,
			"dice_count": 1,
			"sides": 6,
			"reason": 1,
			"context": {"monster": "worm"},
			"reroll_policy": 0,
		},
		"dice": [{"raw": 3, "sides": 6, "rerolled": false, "effective": 3}],
		"sum": 3,
		"resolved": true,
		"confirmed": false,
		"can_reroll": true,
	}


func test_empty_snapshot_applies_documented_defaults_and_omits_pending() -> void:
	var control := MatchControlProjection.from_snapshot({})
	assert_int(control.phase).is_equal(MatchControlProjection.Phase.SETUP_PLACE_START)
	assert_str(str(control.active_color)).is_equal("")
	assert_int(control.roll_reason).is_equal(-1)
	assert_bool(control.can_end_turn).is_false()
	assert_int(control.victory_threshold).is_equal(0)
	assert_int(control.recovery_round).is_equal(1)
	assert_object(control.pending_tile).is_null()
	assert_object(control.pending_roll).is_null()
	assert_array(control.targets).is_empty()
	assert_array(control.available_actions).is_empty()
	var snapshot: Dictionary = control.to_snapshot()
	assert_bool(snapshot.has("pending_tile")).is_false()
	assert_bool(snapshot.has("pending_roll")).is_false()
	assert_int(snapshot.size()).is_equal(MatchControlProjection.SNAPSHOT_FIELDS.size())
	for field: String in MatchControlProjection.SNAPSHOT_FIELDS:
		assert_bool(snapshot.has(field)).is_true()


func test_control_projection_roundtrips_a_valid_snapshot() -> void:
	var source := Fixtures.control()
	var control := MatchControlProjection.from_snapshot(source)
	assert_dict(control.to_snapshot()).is_equal(source)
	assert_int(control.phase).is_equal(MatchControlProjection.Phase.PLAY)
	assert_array(control.targets).has_size(1)
	assert_array(control.available_actions).has_size(2)


func test_apply_snapshot_parses_full_payload_and_parses_pending_payloads() -> void:
	var source := Fixtures.control()
	source["phase"] = 13
	source["active_color"] = "G"
	source["roll_owner"] = "G"
	source["roll_reason"] = 4
	source["roll_monster"] = "abomination"
	source["roll_color"] = "G"
	source["can_end_turn"] = false
	source["can_stay"] = false
	source["can_resist_greed"] = true
	source["can_extra_move"] = true
	source["victory_threshold"] = 5
	source["initial_stress_limit"] = 24
	source["recovery_can_give"] = true
	source["recovery_give_targets"] = ["R", "R", "", "B"]
	source["setup_index"] = 2
	source["remaining_exits"] = ["north", "north", "", "south"]
	source["targets"] = [
		{"position": {"area": "cell", "row": 0, "column": 1}, "exit": "east"},
		"ignored",
	]
	source["key_offers"] = {"R": ["G", "G", ""], "": ["B"], "Y": []}
	source["claim_key_color"] = "G"
	source["key_pickup_decision"] = "G"
	source["attack_hits"] = ["G", "G", ""]
	source["attack_monster"] = "worm"
	source["attack_hit_monsters"] = ["worm"]
	source["moved_this_turn"] = true
	source["recovery_order"] = ["G", "G", ""]
	source["recovery_round"] = 0
	source["recovery_heal"] = {"G": 2, "R": 0, "": 1, "B": -1}
	source["recovery_develop"] = {"R": 3}
	source["recovery_active_color"] = "G"
	source["victory"] = true
	source["defeat_reason"] = "isolated"
	source["revision"] = 9
	source["result_verdict"] = "won"
	source["result_summary"] = "done"
	source["available_actions"] = [
		{"kind": "stay", "arguments": {}},
		"ignored",
	]
	source["pending_tile_rotations"] = [0, 1.0, "2", 3]
	source["pending_tile"] = Fixtures.fragment("t", 2, false)
	source["pending_roll"] = _roll_snapshot()

	var control := MatchControlProjection.from_snapshot(source)
	assert_int(control.phase).is_equal(13)
	assert_str(str(control.active_color)).is_equal("G")
	assert_int(control.roll_reason).is_equal(4)
	assert_str(str(control.roll_monster)).is_equal("abomination")
	assert_bool(control.can_resist_greed).is_true()
	assert_bool(control.can_extra_move).is_true()
	assert_int(control.victory_threshold).is_equal(5)
	assert_bool(control.recovery_can_give).is_true()
	assert_array(control.recovery_give_targets).is_equal([&"R", &"R", &"B"])
	assert_int(control.setup_index).is_equal(2)
	assert_array(control.remaining_exits).is_equal([&"north", &"south"])
	assert_int(control.targets.size()).is_equal(1)
	assert_dict(control.targets[0]).contains_key_value("exit", "east")
	assert_dict(control.key_offers).is_equal({&"R": [&"G"]})
	assert_str(str(control.claim_key_color)).is_equal("G")
	assert_str(str(control.key_pickup_decision)).is_equal("G")
	assert_array(control.attack_hits).is_equal([&"G", &"G"])
	assert_array(control.attack_hit_monsters).is_equal([&"worm", &"worm"])
	assert_bool(control.moved_this_turn).is_true()
	assert_array(control.recovery_order).is_equal([&"G", &"G"])
	assert_int(control.recovery_round).is_equal(1)
	assert_dict(control.recovery_heal).is_equal({&"G": 2})
	assert_dict(control.recovery_develop).is_equal({&"R": 3})
	assert_str(str(control.recovery_active_color)).is_equal("G")
	assert_bool(control.victory).is_true()
	assert_str(str(control.defeat_reason)).is_equal("isolated")
	assert_int(control.revision).is_equal(9)
	assert_str(control.result_verdict).is_equal("won")
	assert_str(control.result_summary).is_equal("done")
	assert_array(control.available_actions).has_size(1)
	assert_array(control.pending_tile_rotations).is_equal([0, 3])
	assert_str(str(control.pending_tile.kind)).is_equal("t")
	assert_int(control.pending_tile.rotation).is_equal(2)
	assert_str(str(control.pending_roll.spec.actor)).is_equal("G")
	assert_int(control.pending_roll.sum).is_equal(3)
	var snapshot: Dictionary = control.to_snapshot()
	assert_dict(snapshot["pending_tile"]).is_equal(Fixtures.fragment("t", 2, false))
	assert_dict(snapshot["pending_roll"]).is_equal(_roll_snapshot())
	assert_dict(snapshot["key_offers"]).is_equal({"R": ["G"]})
	assert_dict(snapshot["recovery_heal"]).is_equal({"G": 2})
	assert_array(snapshot["pending_tile_rotations"]).is_equal([0, 3])


func test_apply_snapshot_replaces_previous_collections_and_clamps_ranges() -> void:
	var control := MatchControlProjection.new()
	control.apply_snapshot(Fixtures.control())
	assert_int(control.targets.size()).is_equal(1)
	(
		control
		. apply_snapshot(
			{
				"phase": -5,
				"victory_threshold": -2,
				"initial_stress_limit": -4,
				"setup_index": -1,
				"recovery_round": -3,
				"revision": -6,
				"targets": [],
				"available_actions": [],
				"key_offers": {},
				"attack_hit_monsters": ["worm"],
				"attack_monster": "worm",
			}
		)
	)
	assert_int(control.phase).is_equal(0)
	assert_int(control.victory_threshold).is_equal(0)
	assert_int(control.initial_stress_limit).is_equal(0)
	assert_int(control.setup_index).is_equal(0)
	assert_int(control.recovery_round).is_equal(1)
	assert_int(control.revision).is_equal(0)
	assert_array(control.targets).is_empty()
	assert_array(control.available_actions).is_empty()
	assert_array(control.attack_hit_monsters).is_equal([&"worm"])
	control.apply_snapshot({"phase": 99})
	assert_int(control.phase).is_equal(MatchControlProjection.Phase.GAME_OVER)


func test_attack_hit_monsters_pads_missing_entries_and_keeps_extra() -> void:
	var control := (
		MatchControlProjection
		. from_snapshot(
			{
				"attack_hits": ["R", "G"],
				"attack_hit_monsters": ["worm"],
				"attack_monster": "abomination",
			}
		)
	)
	assert_array(control.attack_hit_monsters).is_equal([&"worm", &"abomination"])
	var longer := MatchControlProjection.from_snapshot(
		{"attack_hits": ["R"], "attack_hit_monsters": ["worm", "abomination"]}
	)
	assert_array(longer.attack_hit_monsters).is_equal([&"worm", &"abomination"])


func test_target_helpers_match_by_position_key() -> void:
	var control := MatchControlProjection.new()
	var position := BoardPositionProjection.cell(1, 2)
	assert_bool(control.has_target(position)).is_false()
	assert_bool(control.exit_for_position(position).is_empty()).is_true()
	control.add_target(position, {"exit": "north", "rotation": 2})
	assert_bool(control.has_target({"area": "cell", "row": 1, "column": 2})).is_true()
	assert_str(str(control.exit_for_position(position))).is_equal("north")
	var target := control.target_for_position({"area": "cell", "row": 1, "column": 2})
	assert_dict(target).contains_key_value("exit", "north")
	assert_dict(target["position"]).is_equal({"area": "cell", "row": 1, "column": 2})
	assert_bool(control.has_target(BoardPositionProjection.cell(0, 0))).is_false()
	assert_dict(control.target_for_position({"area": "cell", "row": 0, "column": 0})).is_empty()
	var plain := MatchControlProjection.new()
	plain.add_target(BoardPositionProjection.line(&"west", 3))
	(
		assert_bool(plain.exit_for_position(BoardPositionProjection.line(&"west", 3)).is_empty())
		. is_true()
	)
	assert_array(plain.to_snapshot()["targets"]).has_size(1)
	var dictionary_position := MatchControlProjection.new()
	dictionary_position.add_target({"area": "cell", "row": 4, "column": 2}, {"exit": "west"})
	assert_bool(dictionary_position.has_target({"area": "cell", "row": 4, "column": 2})).is_true()
	(
		assert_str(
			str(dictionary_position.exit_for_position({"area": "cell", "row": 4, "column": 2}))
		)
		. is_equal("west")
	)


func test_malformed_optional_collections_are_ignored() -> void:
	var control := (
		MatchControlProjection
		. from_snapshot(
			{
				"remaining_exits": "north",
				"recovery_give_targets": {},
				"targets": {},
				"available_actions": {},
				"pending_tile_rotations": {},
				"key_offers": [],
			}
		)
	)
	assert_array(control.remaining_exits).is_empty()
	assert_array(control.recovery_give_targets).is_empty()
	assert_array(control.targets).is_empty()
	assert_array(control.available_actions).is_empty()
	assert_array(control.pending_tile_rotations).is_empty()
	assert_dict(control.key_offers).is_empty()
