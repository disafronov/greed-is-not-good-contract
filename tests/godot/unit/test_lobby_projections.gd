extends GdUnitTestSuite

## Unit tests for lobby and match settings projections.

const LobbyProjection := preload("res://addons/common/runtime/projections/lobby_projection.gd")
const MatchSettingsProjection := preload(
	"res://addons/common/runtime/projections/match_settings_projection.gd"
)
const Fixtures := preload("res://tests/unit/fixtures.gd")


func _threat_settings() -> Dictionary:
	return {
		"schema_version": 3,
		"difficulty_sides": 12,
		"fragile_t": true,
		"victory_artifact_target": 3,
		"level_threat_counts":
		{
			"1": {"worm": 2, "abomination": 0},
			"2": {"straight_fissure": 1, "instability_point": 1},
		},
	}


func test_projection_constants_match_the_contract() -> void:
	assert_int(LobbyProjection.MAX_PLAYERS).is_equal(4)
	assert_int(LobbyProjection.MIN_PLAYERS).is_equal(4)
	assert_int(LobbyProjection.CHAT_MAX_CHARS).is_equal(500)
	assert_int(LobbyProjection.PLAYER_NAME_MAX_CHARS).is_equal(24)
	assert_array(LobbyProjection.SETTING_OPTIONS).is_equal(
		[&"difficulty", &"fragile_t", &"level_threat_counts"]
	)
	assert_array(LobbyProjection.LOBBY_DIFFICULTY_SIDES).is_equal([4, 6, 8, 10, 12, 20])


func test_reset_clears_published_state_and_bumps_revisions() -> void:
	var lobby := LobbyProjection.new()
	lobby.revision = 9
	lobby.config_revision = 8
	lobby.lobby_cycle = 7
	lobby.player_ids = [10]
	lobby.ready_player_ids = [10]
	lobby.player_names = {10: "Red"}
	lobby.locked_options = [&"difficulty"]
	lobby.match_config.difficulty_sides = 12
	lobby.reset()
	assert_int(lobby.revision).is_equal(1)
	assert_int(lobby.config_revision).is_equal(1)
	assert_int(lobby.lobby_cycle).is_equal(1)
	assert_array(lobby.player_ids).is_empty()
	assert_array(lobby.ready_player_ids).is_empty()
	assert_dict(lobby.player_names).is_empty()
	assert_array(lobby.locked_options).is_empty()
	assert_int(lobby.match_config.difficulty_sides).is_equal(
		MatchSettingsProjection.DEFAULT_DIFFICULTY_SIDES
	)


func test_option_gating_uses_locks_and_known_options() -> void:
	var lobby := LobbyProjection.new()
	assert_bool(lobby.is_option_locked(&"difficulty")).is_false()
	assert_bool(lobby.option_editable(&"difficulty")).is_true()
	assert_bool(lobby.option_editable(&"fragile_t")).is_true()
	assert_bool(lobby.option_editable(&"level_threat_counts")).is_true()
	assert_bool(lobby.option_editable(&"unknown")).is_false()
	lobby.locked_options = [&"difficulty"]
	assert_bool(lobby.is_option_locked(&"difficulty")).is_true()
	assert_bool(lobby.option_editable(&"difficulty")).is_false()
	assert_bool(lobby.option_editable(&"fragile_t")).is_true()


func test_normalize_display_name_trims_and_truncates() -> void:
	assert_str(LobbyProjection.normalize_display_name("  Red  ")).is_equal("Red")
	assert_str(LobbyProjection.normalize_display_name("")).is_equal("")
	assert_str(LobbyProjection.normalize_display_name("   ")).is_equal("")
	var long_name := "a".repeat(30)
	var normalized := LobbyProjection.normalize_display_name(long_name)
	assert_str(normalized).is_equal("a".repeat(24))
	assert_int(normalized.length()).is_equal(24)
	assert_str(LobbyProjection.normalize_display_name("a".repeat(24))).is_equal("a".repeat(24))


func test_player_name_returns_empty_for_unseated_peer() -> void:
	var lobby := LobbyProjection.new()
	assert_str(lobby.player_name(10)).is_equal("")
	lobby.player_names = {10: "Red"}
	assert_str(lobby.player_name(10)).is_equal("Red")
	assert_str(lobby.player_name(20)).is_equal("")


func test_apply_snapshot_roundtrips_and_publishes_locked_options() -> void:
	var source := Fixtures.lobby_snapshot()
	source["locked_options"] = ["difficulty", "level_threat_counts"]
	var lobby := LobbyProjection.new()
	assert_str(LobbyProjection.validate_snapshot(source)).is_equal("")
	assert_bool(lobby.apply_snapshot(source)).is_true()
	assert_int(lobby.revision).is_equal(7)
	assert_int(lobby.config_revision).is_equal(3)
	assert_int(lobby.lobby_cycle).is_equal(2)
	assert_array(lobby.player_ids).is_equal([10, 20, 30, 40])
	assert_array(lobby.ready_player_ids).is_equal([20])
	assert_dict(lobby.player_names).is_equal({10: "Red", 20: "Green", 30: "Blue", 40: "Yellow"})
	assert_str(lobby.player_name(30)).is_equal("Blue")
	assert_array(lobby.locked_options).is_equal([&"difficulty", &"level_threat_counts"])
	assert_bool(lobby.option_editable(&"difficulty")).is_false()
	assert_bool(lobby.option_editable(&"fragile_t")).is_true()
	assert_object(lobby.match_config).is_instanceof(MatchSettingsProjection)
	var published := lobby.to_snapshot()
	assert_dict(published).is_equal(source)
	assert_array(published["locked_options"]).is_equal(["difficulty", "level_threat_counts"])


func test_apply_snapshot_rejects_invalid_snapshot_without_mutating_state() -> void:
	var lobby := LobbyProjection.new()
	assert_bool(lobby.apply_snapshot(Fixtures.lobby_snapshot())).is_true()
	var before := lobby.to_snapshot()
	var invalid := Fixtures.lobby_snapshot()
	invalid["player_ids"] = [40, 30, 20, 10]
	assert_str(LobbyProjection.validate_snapshot(invalid)).is_not_empty()
	assert_bool(lobby.apply_snapshot(invalid)).is_false()
	assert_dict(lobby.to_snapshot()).is_equal(before)
	var unsupported := Fixtures.lobby_snapshot()
	unsupported["locked_options"] = ["unknown"]
	assert_bool(lobby.apply_snapshot(unsupported)).is_false()
	assert_dict(lobby.to_snapshot()).is_equal(before)


func test_apply_snapshot_rejects_semantically_invalid_nested_settings() -> void:
	var lobby := LobbyProjection.new()
	assert_bool(lobby.apply_snapshot(Fixtures.lobby_snapshot())).is_true()
	var before := lobby.to_snapshot()
	var nested := Fixtures.lobby_snapshot()
	nested["match_config"]["level_threat_counts"] = {&"1": {"worm": 1}}
	assert_str(LobbyProjection.validate_snapshot(nested)).is_equal("")
	assert_bool(lobby.apply_snapshot(nested)).is_false()
	assert_dict(lobby.to_snapshot()).is_equal(before)


func test_match_settings_projection_defaults_and_roundtrip() -> void:
	var settings := MatchSettingsProjection.new()
	assert_dict(settings.to_snapshot()).is_equal(Fixtures.match_settings())
	assert_int(settings.difficulty_sides).is_equal(6)
	assert_bool(settings.fragile_t).is_false()
	assert_int(settings.victory_artifact_target).is_equal(-1)
	assert_dict(settings.level_threat_counts).is_empty()
	var parsed := MatchSettingsProjection.from_snapshot(_threat_settings())
	assert_object(parsed).is_not_null()
	assert_int(parsed.difficulty_sides).is_equal(12)
	assert_bool(parsed.fragile_t).is_true()
	assert_int(parsed.victory_artifact_target).is_equal(3)
	assert_dict(parsed.to_snapshot()).is_equal(_threat_settings())
	assert_bool(parsed.to_snapshot()["fragile_t"]).is_true()


func test_match_settings_projection_rejects_invalid_snapshots() -> void:
	var invalid := Fixtures.match_settings()
	invalid["difficulty_sides"] = 7
	assert_object(MatchSettingsProjection.from_snapshot(invalid)).is_null()
	assert_bool(MatchSettingsProjection.validate_snapshot(invalid).is_empty()).is_false()
	(
		assert_bool(
			not MatchSettingsProjection.validate_level_threat_counts({"1": {"worm": -1}}).is_empty()
		)
		. is_true()
	)
	var legacy := Fixtures.match_settings()
	legacy["mod_enabled"] = true
	assert_object(MatchSettingsProjection.from_snapshot(legacy)).is_null()


func test_normalized_level_threat_counts_sorts_levels_and_drops_bad_entries() -> void:
	var normalized := MatchSettingsProjection.normalized_level_threat_counts(
		{"10": {"worm": 2}, "2": {"abomination": 1}}
	)
	assert_array(normalized.keys()).is_equal(["2", "10"])
	assert_dict(normalized["2"]).is_equal({"abomination": 1})
	assert_dict(MatchSettingsProjection.normalized_level_threat_counts({2: {"worm": 3}})).is_equal(
		{"2": {"worm": 3}}
	)
	(
		assert_dict(
			MatchSettingsProjection.normalized_level_threat_counts({"1": [], "3": {"worm": 1}})
		)
		. is_equal({"1": {}, "3": {"worm": 1}})
	)
