extends GdUnitTestSuite

## Unit tests for match snapshot validation including recipient visibility.

const ProtocolValidator := preload("res://addons/common/runtime/network/protocol_validator.gd")
const Fixtures := preload("res://tests/unit/fixtures.gd")


func _expect_error(error: String, substring: String) -> void:
	assert_str(error).is_not_empty()
	assert_str(error).contains(substring)


func _pending_roll(actor: String = "R") -> Dictionary:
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


func test_valid_match_snapshot_and_owner_pending_payloads_pass() -> void:
	assert_str(ProtocolValidator.validate_match_snapshot(Fixtures.match_snapshot())).is_equal("")

	var with_tile := Fixtures.match_snapshot()
	with_tile["control"]["phase"] = 1
	with_tile["control"]["pending_tile"] = Fixtures.fragment("t", 0, false)
	assert_str(ProtocolValidator.validate_match_snapshot(with_tile)).is_equal("")

	var with_roll := Fixtures.match_snapshot()
	with_roll["local_color"] = "G"
	with_roll["control"]["phase"] = 11
	with_roll["control"]["active_color"] = "G"
	with_roll["control"]["roll_owner"] = "G"
	with_roll["control"]["roll_reason"] = 1
	with_roll["control"]["roll_monster"] = "worm"
	with_roll["control"]["roll_color"] = "G"
	with_roll["control"]["attack_hits"] = ["G"]
	with_roll["control"]["attack_hit_monsters"] = ["worm"]
	with_roll["control"]["attack_monster"] = "worm"
	with_roll["control"]["targets"] = []
	with_roll["control"]["pending_roll"] = _pending_roll("G")
	assert_str(ProtocolValidator.validate_match_snapshot(with_roll)).is_equal("")


func test_match_snapshot_rejects_schema_and_binding_violations() -> void:
	var snapshot := Fixtures.match_snapshot()
	snapshot["match_id"] = 1.0
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "must be a integer")
	snapshot = Fixtures.match_snapshot()
	snapshot["local_color"] = &"R"
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "must be a string")
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["phase"] = 15
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "invalid match snapshot")
	snapshot = Fixtures.match_snapshot()
	snapshot["table"]["gold"] = -1
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "invalid match snapshot")
	snapshot = Fixtures.match_snapshot()
	snapshot["table"]["looters"][0]["candle_lit"] = true
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "invalid match snapshot")


func test_match_snapshot_rejects_invalid_seat_and_waiting_semantics() -> void:
	var snapshot := Fixtures.match_snapshot()
	snapshot["seats"][1]["color"] = "R"
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "duplicate seat color or peer"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["seats"][1]["peer_id"] = 10
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "duplicate seat color or peer"
	)
	snapshot = Fixtures.match_snapshot()
	var first_seat: Dictionary = snapshot["seats"][0]
	snapshot["seats"][0] = snapshot["seats"][1]
	snapshot["seats"][1] = first_seat
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "not sorted by ascending peer id"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["waiting"] = [20, 10]
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"waiting peer ids are not ascending unique"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["waiting"] = [20, 20]
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "items must be unique")
	snapshot = Fixtures.match_snapshot()
	snapshot["waiting"] = [15]
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "waiting peer is not seated")


func test_match_snapshot_rejects_invalid_table_semantics() -> void:
	var snapshot := Fixtures.match_snapshot()
	snapshot["table"]["board"]["cells"][1]["position"] = {"area": "cell", "row": 0, "column": 0}
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "duplicate board cell position"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["table"]["board"]["cells"].reverse()
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"board cells are not sorted by position key"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["table"]["board"]["cells"][0]["occupants"] = ["R", "G"]
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "cell occupants are not sorted unique"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["table"]["board"]["cells"].append(
		{"position": {"area": "cell", "row": 2, "column": 2}, "occupants": []}
	)
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "contains an empty board cell"
	)
	snapshot = Fixtures.match_snapshot()
	var first_looter: Variant = snapshot["table"]["looters"][0]
	snapshot["table"]["looters"][0] = snapshot["table"]["looters"][1]
	snapshot["table"]["looters"][1] = first_looter
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "looters are not sorted B, G, R, Y"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["table"]["turn"]["round_queue"]["players"] = ["G", "R", "B", "Y"]
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"round_queue players are not the seat order"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["table"]["level"]["deck"]["initial_counts"][1] = 2
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "not allowed by propertyNames"
	)


func test_match_snapshot_rejects_control_visibility_leaks() -> void:
	var snapshot := Fixtures.match_snapshot()
	snapshot["control"]["active_color"] = "G"
	snapshot["control"]["pending_tile"] = Fixtures.fragment("t", 0, false)
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"pending_tile is visible to a non-owning recipient"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["pending_roll"] = _pending_roll("G")
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"pending_roll is visible to a non-owning recipient"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["claim_key_color"] = "G"
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"claim_key_color names another recipient"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["key_pickup_decision"] = "Y"
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"key_pickup_decision names another recipient"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["key_offers"] = {"G": ["R"]}
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"key_offers leaks another recipient's offers"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["attack_hits"] = ["G"]
	snapshot["control"]["attack_hit_monsters"] = ["worm"]
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot), "attack_hits leaks another recipient"
	)
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["attack_hits"] = ["R"]
	snapshot["control"]["attack_hit_monsters"] = []
	_expect_error(
		ProtocolValidator.validate_match_snapshot(snapshot),
		"attack_hit_monsters does not align with attack_hits"
	)


func test_match_snapshot_rejects_invalid_control_map_keys() -> void:
	var snapshot := Fixtures.match_snapshot()
	snapshot["control"]["key_offers"] = {&"R": ["G"]}
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "must be a string")
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["recovery_heal"] = {&"R": 1}
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "must be a string")
	snapshot = Fixtures.match_snapshot()
	snapshot["control"]["recovery_develop"] = {1: 1}
	_expect_error(ProtocolValidator.validate_match_snapshot(snapshot), "invalid match snapshot")
