extends GdUnitTestSuite

## Unit tests for lobby snapshot, match settings and threat-count validation.

const ProtocolValidator := preload("res://addons/common/runtime/network/protocol_validator.gd")
const Fixtures := preload("res://tests/unit/fixtures.gd")


func _expect_error(error: String, substring: String) -> void:
	assert_str(error).is_not_empty()
	assert_str(error).contains(substring)


func test_valid_lobby_snapshot_and_settings_pass() -> void:
	assert_str(ProtocolValidator.validate_lobby_snapshot(Fixtures.lobby_snapshot())).is_equal("")
	var settings := Fixtures.match_settings()
	assert_str(ProtocolValidator.validate_match_settings(settings)).is_equal("")
	settings["difficulty_sides"] = 20
	settings["fragile_t"] = true
	settings["victory_artifact_target"] = 3
	settings["level_threat_counts"] = {
		"1": {"worm": 2, "abomination": 0}, "12": {"instability_point": 1}
	}
	assert_str(ProtocolValidator.validate_match_settings(settings)).is_equal("")


func test_lobby_snapshot_rejects_schema_and_binding_violations() -> void:
	var snapshot := Fixtures.lobby_snapshot()
	snapshot.erase("schema_version")
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "invalid lobby snapshot")
	snapshot = Fixtures.lobby_snapshot()
	snapshot["schema_version"] = 3
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "invalid lobby snapshot")
	snapshot = Fixtures.lobby_snapshot()
	snapshot["revision"] = 7.0
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "must be a integer")
	snapshot = Fixtures.lobby_snapshot()
	snapshot["locked_options"] = ["unknown"]
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "invalid lobby snapshot")
	snapshot = Fixtures.lobby_snapshot()
	snapshot["extra"] = true
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "invalid lobby snapshot")


func test_lobby_snapshot_rejects_invalid_player_id_roster() -> void:
	var snapshot := Fixtures.lobby_snapshot()
	snapshot["player_ids"] = [20, 10, 30, 40]
	_expect_error(
		ProtocolValidator.validate_lobby_snapshot(snapshot),
		"player_ids are not sorted ascending unique"
	)
	snapshot = Fixtures.lobby_snapshot()
	snapshot["player_ids"] = [10, 10, 30, 40]
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "items must be unique")
	snapshot = Fixtures.lobby_snapshot()
	snapshot["ready_player_ids"] = [30, 20]
	_expect_error(
		ProtocolValidator.validate_lobby_snapshot(snapshot),
		"ready_player_ids are not sorted ascending unique"
	)
	snapshot = Fixtures.lobby_snapshot()
	snapshot["ready_player_ids"] = [15]
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "ready player is not seated")


func test_lobby_snapshot_rejects_invalid_player_names() -> void:
	var snapshot := Fixtures.lobby_snapshot()
	snapshot["player_names"] = {10: "Red", 20: "Green", 30: "Blue"}
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "must cover every player_id")
	snapshot = Fixtures.lobby_snapshot()
	snapshot["player_names"] = {10: "Red", 20: "Green", 30: "Blue", 50: "Yellow"}
	_expect_error(ProtocolValidator.validate_lobby_snapshot(snapshot), "missing player 40")
	snapshot = Fixtures.lobby_snapshot()
	snapshot["player_names"] = {10: "Red", 20: "Green", 30: "Blue", 40: " Yellow"}
	_expect_error(
		ProtocolValidator.validate_lobby_snapshot(snapshot), "player_names are not normalized"
	)
	snapshot = Fixtures.lobby_snapshot()
	snapshot["player_names"] = {"10": "Red", 20: "Green", 30: "Blue", 40: "Yellow"}
	_expect_error(
		ProtocolValidator.validate_lobby_snapshot(snapshot), "player_names keys must be int"
	)


func test_match_settings_rejects_schema_errors_and_legacy_options() -> void:
	var settings := Fixtures.match_settings()
	settings["difficulty_sides"] = 7
	_expect_error(ProtocolValidator.validate_match_settings(settings), "invalid match settings")
	settings = Fixtures.match_settings()
	settings["mod_enabled"] = true
	_expect_error(ProtocolValidator.validate_match_settings(settings), "invalid match settings")
	settings = Fixtures.match_settings()
	settings["schema_version"] = 3
	_expect_error(ProtocolValidator.validate_match_settings(settings), "invalid match settings")
	settings = Fixtures.match_settings()
	settings["victory_artifact_target"] = 1.0
	_expect_error(ProtocolValidator.validate_match_settings(settings), "must be a integer")


func test_match_settings_enforces_string_map_keys() -> void:
	var settings := Fixtures.match_settings()
	settings["level_threat_counts"] = {1: {"worm": 1}}
	_expect_error(
		ProtocolValidator.validate_match_settings(settings),
		"level_threat_counts keys must be strings"
	)
	settings["level_threat_counts"] = {"1": {&"worm": 1}}
	_expect_error(
		ProtocolValidator.validate_match_settings(settings), "threat kind keys must be strings"
	)


func test_level_threat_counts_accepts_boundaries_and_empty_map() -> void:
	for valid: Variant in [
		{},
		{"1": {}},
		{"1": {"worm": 0}},
		{"1": {"worm": 2}, "20": {"abomination": 1}},
	]:
		assert_str(ProtocolValidator.validate_level_threat_counts(valid)).is_equal("")


func test_level_threat_counts_rejects_invalid_shapes_and_values() -> void:
	_expect_error(ProtocolValidator.validate_level_threat_counts([]), "invalid level_threat_counts")
	_expect_error(
		ProtocolValidator.validate_level_threat_counts({1: {}}),
		"invalid level_threat_counts level key"
	)
	for invalid_level: String in ["", "0", "01", "-1", "1a", " 1"]:
		_expect_error(
			ProtocolValidator.validate_level_threat_counts({invalid_level: {}}),
			"invalid level_threat_counts level:"
		)
	_expect_error(
		ProtocolValidator.validate_level_threat_counts({"1": []}),
		"invalid level_threat_counts entry for level 1"
	)
	_expect_error(
		ProtocolValidator.validate_level_threat_counts({"1": {1: 1}}), "invalid threat kind key"
	)
	_expect_error(
		ProtocolValidator.validate_level_threat_counts({"1": {"dragon": 1}}),
		"unsupported threat kind: dragon"
	)
	for invalid_count: Variant in [-1, 1.0, "1"]:
		_expect_error(
			ProtocolValidator.validate_level_threat_counts({"1": {"worm": invalid_count}}),
			"invalid threat count for worm"
		)
