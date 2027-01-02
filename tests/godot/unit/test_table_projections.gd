extends GdUnitTestSuite

## Unit tests for table, level, deck, prisoner and turn projections.

const LevelProjection := preload("res://addons/common/runtime/projections/level_projection.gd")
const DeckProjection := preload("res://addons/common/runtime/projections/deck_projection.gd")
const PrisonerProjection := preload(
	"res://addons/common/runtime/projections/prisoner_projection.gd"
)
const TurnProjection := preload("res://addons/common/runtime/projections/turn_projection.gd")
const MatchTableProjection := preload(
	"res://addons/common/runtime/projections/match_table_projection.gd"
)
const Fixtures := preload("res://tests/unit/fixtures.gd")


func test_level_projection_defaults_clamps_and_falls_back_initial_cap() -> void:
	var defaults := LevelProjection.new()
	assert_int(defaults.number).is_equal(1)
	assert_int(defaults.gold_cap).is_equal(0)
	assert_int(defaults.initial_gold_cap).is_equal(0)
	assert_object(defaults.deck).is_not_null()
	(
		assert_dict(LevelProjection.from_snapshot({}).to_snapshot())
		. is_equal(
			{
				"number": 1,
				"gold_cap": 0,
				"initial_gold_cap": 0,
				"deck":
				{
					"draw_count": 0,
					"discard_pile": [],
					"initial_counts": {},
				},
			}
		)
	)
	var fallback := LevelProjection.from_snapshot({"number": 0, "gold_cap": 6})
	assert_int(fallback.number).is_equal(1)
	assert_int(fallback.gold_cap).is_equal(6)
	assert_int(fallback.initial_gold_cap).is_equal(6)
	var explicit := LevelProjection.from_snapshot({"gold_cap": 6, "initial_gold_cap": 4})
	assert_int(explicit.initial_gold_cap).is_equal(4)
	var clamped := LevelProjection.from_snapshot({"gold_cap": -2, "initial_gold_cap": -3})
	assert_int(clamped.gold_cap).is_equal(0)
	assert_int(clamped.initial_gold_cap).is_equal(0)


func test_deck_projection_normalizes_discard_and_initial_counts() -> void:
	var deck := (
		DeckProjection
		. from_snapshot(
			{
				"draw_count": -5,
				"discard_pile": [Fixtures.fragment("key", 1, true, false, true)],
				"initial_counts": {"t": -5, "key": 2},
			}
		)
	)
	assert_int(deck.draw_count()).is_equal(0)
	assert_int(deck.discard_pile.size()).is_equal(1)
	assert_str(str(deck.discard_pile[0].kind)).is_equal("key")
	assert_int(deck.initial_counts[&"t"]).is_equal(0)
	assert_int(deck.initial_counts[&"key"]).is_equal(2)
	var snapshot: Dictionary = deck.to_snapshot()
	assert_int(snapshot["draw_count"]).is_equal(0)
	assert_int(snapshot["initial_counts"]["t"]).is_equal(0)
	assert_int(snapshot["initial_counts"]["key"]).is_equal(2)
	var empty := DeckProjection.from_snapshot({"initial_counts": []})
	assert_dict(empty.to_snapshot()).is_equal(
		{"draw_count": 0, "discard_pile": [], "initial_counts": {}}
	)


func test_prisoner_projection_defaults_and_falling_roundtrip() -> void:
	var defaults := PrisonerProjection.new()
	assert_str(str(defaults.color)).is_equal("")
	assert_int(defaults.stress).is_equal(0)
	assert_int(defaults.stress_limit).is_equal(0)
	assert_bool(defaults.has_key).is_false()
	assert_bool(defaults.candle_lit).is_true()
	assert_bool(defaults.is_falling()).is_false()
	(
		assert_dict(defaults.to_snapshot())
		. is_equal(
			{
				"color": "",
				"stress": 0,
				"stress_limit": 0,
				"has_key": false,
				"candle_lit": true,
				"fall_line": null,
			}
		)
	)
	var falling := (
		PrisonerProjection
		. from_snapshot(
			{
				"color": "G",
				"stress": -2,
				"stress_limit": -1,
				"has_key": true,
				"candle_lit": false,
				"fall_line": {"area": "line", "side": "east", "index": 2},
			}
		)
	)
	assert_str(str(falling.color)).is_equal("G")
	assert_int(falling.stress).is_equal(0)
	assert_int(falling.stress_limit).is_equal(0)
	assert_bool(falling.has_key).is_true()
	assert_bool(falling.candle_lit).is_false()
	assert_bool(falling.is_falling()).is_true()
	assert_str(falling.fall_line.key()).is_equal("line:east:2")
	(
		assert_dict(falling.to_snapshot())
		. is_equal(
			{
				"color": "G",
				"stress": 0,
				"stress_limit": 0,
				"has_key": true,
				"candle_lit": false,
				"fall_line": {"area": "line", "side": "east", "index": 2},
			}
		)
	)


func test_turn_projection_parses_queue_subset_and_clamps_cursor() -> void:
	var turn := (
		TurnProjection
		. from_snapshot(
			{
				"round_queue":
				{
					"players": ["R", "G", "R", "B", "Y"],
					"order": ["R", "G", "B", "G", "Z"],
					"cursor": 2,
				},
				"round_number": 0,
			}
		)
	)
	assert_array(turn.players()).is_equal([&"R", &"G", &"B", &"Y"])
	assert_array(turn.round_order()).is_equal([&"R", &"G", &"B"])
	assert_int(turn.cursor).is_equal(2)
	assert_int(turn.round_number).is_equal(1)
	assert_str(str(turn.current_color())).is_equal("B")
	assert_array(turn.entries()).is_equal([&"B"])
	var players: Array = turn.players()
	players.append(&"X")
	assert_array(turn.players()).is_equal([&"R", &"G", &"B", &"Y"])
	var order: Array = turn.round_order()
	order.append(&"X")
	assert_array(turn.round_order()).is_equal([&"R", &"G", &"B"])


func test_turn_projection_legacy_order_fallback_and_empty_defaults() -> void:
	var legacy := TurnProjection.from_snapshot(
		{"order": ["Y", "R", "Y"], "current_index": 9, "round_number": 0}
	)
	assert_array(legacy.players()).is_equal([&"Y", &"R"])
	assert_array(legacy.round_order()).is_equal([&"Y", &"R"])
	assert_int(legacy.cursor).is_equal(2)
	assert_int(legacy.round_number).is_equal(1)
	assert_str(str(legacy.current_color())).is_equal("")
	var negative := TurnProjection.from_snapshot(
		{"round_queue": {"players": ["R"], "order": ["R"], "cursor": -3}}
	)
	assert_int(negative.cursor).is_equal(0)
	var empty := TurnProjection.from_snapshot({})
	assert_array(empty.players()).is_empty()
	assert_array(empty.round_order()).is_empty()
	assert_array(empty.entries()).is_empty()
	assert_str(str(empty.current_color())).is_equal("")
	(
		assert_dict(empty.to_snapshot())
		. is_equal(
			{
				"round_queue": {"players": [], "order": [], "cursor": 0},
				"round_number": 1,
			}
		)
	)


func test_turn_projection_set_order_seek_and_snapshot() -> void:
	var turn := TurnProjection.new()
	turn.set_order(["R", "G", "R", "B"])
	assert_array(turn.players()).is_equal([&"R", &"G", &"B"])
	assert_array(turn.round_order()).is_equal([&"R", &"G", &"B"])
	assert_int(turn.cursor).is_equal(0)
	assert_int(turn.round_number).is_equal(1)
	turn.seek_index(-2)
	assert_int(turn.cursor).is_equal(0)
	turn.seek_index(99)
	assert_int(turn.cursor).is_equal(3)
	turn.seek_index(1)
	assert_str(str(turn.current_color())).is_equal("G")
	assert_array(turn.entries()).is_equal([&"G", &"B"])
	turn.round_number = 4
	(
		assert_dict(turn.to_snapshot())
		. is_equal(
			{
				"round_queue":
				{
					"players": ["R", "G", "B"],
					"order": ["R", "G", "B"],
					"cursor": 1,
				},
				"round_number": 4,
			}
		)
	)


func test_match_table_projection_roundtrips_table_and_lookup() -> void:
	var table := Fixtures.table()
	var projection := MatchTableProjection.from_snapshot(table)
	assert_int(projection.gold).is_equal(0)
	assert_int(projection.artifacts_total()).is_equal(0)
	assert_object(projection.prisoner(&"R")).is_not_null()
	assert_bool(projection.prisoner(&"R").has_key).is_true()
	assert_object(projection.prisoner(&"G")).is_not_null()
	assert_bool(projection.prisoner(&"G").is_falling()).is_true()
	assert_object(projection.prisoner(&"B")).is_not_null()
	assert_object(projection.prisoner(&"X")).is_null()
	var cell = projection.board.cell_at({"area": "cell", "row": 0, "column": 0})
	assert_object(cell).is_not_null()
	assert_str(str(cell.tile.kind)).is_equal("start")
	assert_int(projection.level.number).is_equal(1)
	assert_str(str(projection.turn.current_color())).is_equal("R")
	assert_dict(projection.to_snapshot()).is_equal(table)


func test_match_table_projection_empty_defaults_and_prisoner_filtering() -> void:
	var empty := MatchTableProjection.from_snapshot({})
	assert_int(empty.gold).is_equal(0)
	assert_int(empty.artifacts_total()).is_equal(0)
	assert_object(empty.prisoner(&"R")).is_null()
	assert_array(empty.to_snapshot()["prisoners"]).is_empty()
	assert_dict(empty.board.to_snapshot()).is_equal({"cells": []})

	var source := Fixtures.table()
	source["prisoners"].reverse()
	(
		source["prisoners"]
		. append(
			{
				"color": "",
				"stress": 0,
				"stress_limit": 24,
				"has_key": false,
				"candle_lit": true,
				"fall_line": null,
			}
		)
	)
	source["gold"] = 4
	source["artifacts"] = 2
	var projection := MatchTableProjection.from_snapshot(source)
	assert_object(projection.prisoner(&"")).is_null()
	assert_int(projection.artifacts_total()).is_equal(2)
	var colors: Array = []
	for prisoner: Variant in projection.to_snapshot()["prisoners"]:
		colors.append(prisoner["color"])
	assert_array(colors).is_equal(["B", "G", "R", "Y"])
