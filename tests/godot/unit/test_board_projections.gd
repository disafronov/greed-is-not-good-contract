extends GdUnitTestSuite

## Unit tests for board, position, fragment and cell projections.

const BoardPositionProjection := preload(
	"res://addons/common/runtime/projections/board_position_projection.gd"
)
const FragmentProjection := preload(
	"res://addons/common/runtime/projections/fragment_projection.gd"
)
const BoardCellProjection := preload(
	"res://addons/common/runtime/projections/board_cell_projection.gd"
)
const BoardProjection := preload("res://addons/common/runtime/projections/board_projection.gd")
const Fixtures := preload("res://tests/unit/fixtures.gd")


class FragmentLike:
	extends RefCounted

	func to_snapshot() -> Dictionary:
		return Fixtures.fragment("gate", 2, false, true, false, "worm", true)


func _cell_position(row: int = 0, column: int = 1) -> Dictionary:
	return {"area": "cell", "row": row, "column": column}


func _line_position(side: String = "north", index: int = 0) -> Dictionary:
	return {"area": "line", "side": side, "index": index}


func _cell_object(row: int = 0, column: int = 1) -> RefCounted:
	return BoardPositionProjection.cell(row, column)


func _line_object(side: StringName = &"north", index: int = 0) -> RefCounted:
	return BoardPositionProjection.line(side, index)


func test_board_position_factories_keys_and_snapshots() -> void:
	var cell := BoardPositionProjection.cell(2, 3)
	assert_str(str(cell.area)).is_equal("cell")
	assert_int(cell.row).is_equal(2)
	assert_int(cell.column).is_equal(3)
	assert_str(cell.key()).is_equal("cell:2:3")
	assert_dict(cell.to_snapshot()).is_equal({"area": "cell", "row": 2, "column": 3})
	var line := BoardPositionProjection.line(&"north", 4)
	assert_str(str(line.area)).is_equal("line")
	assert_str(str(line.side)).is_equal("north")
	assert_int(line.index).is_equal(4)
	assert_str(line.key()).is_equal("line:north:4")
	assert_dict(line.to_snapshot()).is_equal({"area": "line", "side": "north", "index": 4})


func test_board_position_from_snapshot_covers_cell_line_and_defaults() -> void:
	var cell := BoardPositionProjection.from_snapshot(_cell_position(5, 4))
	assert_str(cell.key()).is_equal("cell:5:4")
	var line := BoardPositionProjection.from_snapshot(_line_position("west", 2))
	assert_str(line.key()).is_equal("line:west:2")
	var empty := BoardPositionProjection.from_snapshot({})
	assert_str(empty.key()).is_equal("cell:0:0")
	var unknown := BoardPositionProjection.from_snapshot({"area": "unknown", "row": 1, "column": 2})
	assert_str(unknown.key()).is_equal("cell:1:2")
	var incomplete_line := BoardPositionProjection.from_snapshot({"area": "line"})
	assert_str(incomplete_line.key()).is_equal("line::-1")


func test_fragment_projection_roundtrip_and_rotation_normalization() -> void:
	var fragment := FragmentProjection.from_snapshot(
		Fixtures.fragment("worm", -1, false, true, true, "worm", true)
	)
	assert_str(str(fragment.kind)).is_equal("worm")
	assert_int(fragment.rotation).is_equal(3)
	assert_bool(fragment.is_armed).is_false()
	assert_bool(fragment.is_pit).is_true()
	assert_bool(fragment.has_key).is_true()
	assert_str(str(fragment.monster)).is_equal("worm")
	assert_bool(fragment.crumbling_variant).is_true()
	assert_dict(fragment.to_snapshot()).is_equal(
		Fixtures.fragment("worm", 3, false, true, true, "worm", true)
	)
	assert_int(FragmentProjection.from_snapshot({"rotation": 5}).rotation).is_equal(1)
	var defaults := FragmentProjection.from_snapshot({})
	assert_dict(defaults.to_snapshot()).is_equal(Fixtures.fragment("", 0, false))


func test_board_cell_defaults_and_snapshot_omits_empty_fields() -> void:
	var cell := BoardCellProjection.new()
	assert_str(cell.position.key()).is_equal("cell:0:0")
	assert_array(cell.occupants).is_empty()
	assert_int(cell.treasures).is_equal(0)
	assert_bool(cell.is_empty()).is_true()
	(
		assert_dict(cell.to_snapshot())
		. is_equal(
			{
				"position": {"area": "cell", "row": 0, "column": 0},
				"occupants": [],
			}
		)
	)
	var positioned := BoardCellProjection.new(BoardPositionProjection.cell(3, 2))
	assert_str(positioned.position.key()).is_equal("cell:3:2")


func test_board_cell_from_snapshot_normalizes_occupants_tile_and_treasures() -> void:
	var cell := (
		BoardCellProjection
		. from_snapshot(
			{
				"position": _cell_position(1, 1),
				"occupants": ["R", "G", "R"],
				"tile": Fixtures.fragment("cross", 1, false),
				"treasures": 2,
			}
		)
	)
	assert_array(cell.occupants).is_equal([&"G", &"R"])
	assert_str(str(cell.tile.kind)).is_equal("cross")
	assert_bool(cell.is_empty()).is_false()
	(
		assert_dict(cell.to_snapshot())
		. is_equal(
			{
				"position": _cell_position(1, 1),
				"occupants": ["G", "R"],
				"tile": Fixtures.fragment("cross", 1, false),
				"treasures": 2,
			}
		)
	)
	var clamped := BoardCellProjection.from_snapshot(
		{"position": _cell_position(), "occupants": [], "treasures": -4}
	)
	assert_int(clamped.treasures).is_equal(0)
	assert_bool(clamped.is_empty()).is_true()


func test_board_cell_occupant_mutation_and_empty_state() -> void:
	var cell := BoardCellProjection.from_snapshot({"position": _cell_position(), "occupants": []})
	assert_bool(cell.add_occupant(&"R")).is_true()
	assert_bool(cell.add_occupant(&"G")).is_true()
	assert_bool(cell.add_occupant(&"R")).is_false()
	assert_array(cell.occupants).is_equal([&"G", &"R"])
	assert_bool(cell.is_empty()).is_false()
	assert_bool(cell.remove_occupant(&"G")).is_true()
	assert_bool(cell.remove_occupant(&"G")).is_false()
	assert_bool(cell.remove_occupant(&"R")).is_true()
	assert_bool(cell.is_empty()).is_true()
	cell.treasures = 1
	assert_bool(cell.is_empty()).is_false()
	cell.treasures = 0
	cell.tile = FragmentProjection.from_snapshot(Fixtures.fragment())
	assert_bool(cell.is_empty()).is_false()


func test_board_projection_from_snapshot_skips_empty_cells_and_roundtrips() -> void:
	var board := (
		BoardProjection
		. from_snapshot(
			{
				"cells":
				[
					{"position": _cell_position(0, 0), "occupants": []},
					{
						"position": _line_position(),
						"occupants": ["G"],
						"tile": Fixtures.fragment("t", 0, false),
					},
					{
						"position": _cell_position(0, 1),
						"occupants": ["R"],
						"treasures": 1,
					},
				]
			}
		)
	)
	assert_bool(board.cell_at(_cell_position(0, 0)) == null).is_true()
	var line_cell = board.cell_at(_line_position())
	assert_object(line_cell).is_not_null()
	assert_str(str(line_cell.tile.kind)).is_equal("t")
	(
		assert_dict(board.to_snapshot())
		. is_equal(
			{
				"cells":
				[
					{
						"position": _cell_position(0, 1),
						"occupants": ["R"],
						"treasures": 1,
					},
					{
						"position": _line_position(),
						"occupants": ["G"],
						"tile": Fixtures.fragment("t", 0, false),
					},
				]
			}
		)
	)
	assert_object(BoardProjection.from_snapshot({}).cell_at(_cell_position())).is_null()


func test_board_projection_tile_and_treasure_mutation() -> void:
	var board := BoardProjection.new()
	var tile_position := _cell_object(0, 1)
	var treasure_position := _line_object()
	board.place_tile(tile_position, Fixtures.fragment("start", 0, true))
	var tile = board.remove_tile(tile_position)
	assert_object(tile).is_not_null()
	assert_str(str(tile.kind)).is_equal("start")
	assert_object(board.cell_at(_cell_position(0, 1))).is_null()
	assert_object(board.remove_tile(tile_position)).is_null()

	board.add_treasure(treasure_position, 2)
	board.add_treasure(treasure_position, 0)
	board.add_treasure(treasure_position, -1)
	assert_int(board.treasure_count_at(_line_position())).is_equal(2)
	assert_int(board.treasure_count_at(_cell_position(0, 1))).is_equal(0)
	assert_bool(board.remove_treasure(treasure_position)).is_true()
	assert_int(board.treasure_count_at(treasure_position)).is_equal(1)
	assert_bool(board.remove_treasure(treasure_position)).is_true()
	assert_bool(board.remove_treasure(treasure_position)).is_false()
	assert_object(board.cell_at(treasure_position)).is_null()


func test_board_projection_moves_occupants_and_reports_positions() -> void:
	var board := BoardProjection.new()
	var first := _cell_object(0, 0)
	var second := _cell_object(0, 1)
	board.move_occupant(&"R", first)
	var position = board.position_of(&"R")
	assert_dict(position.to_snapshot()).is_equal(_cell_position(0, 0))
	board.move_occupant(&"G", first)
	assert_array(board.cell_at(_cell_position(0, 0)).occupants).is_equal([&"G", &"R"])
	board.move_occupant(&"R", second)
	assert_array(board.cell_at(first).occupants).is_equal([&"G"])
	assert_array(board.cell_at(second).occupants).is_equal([&"R"])
	assert_dict(board.position_of(&"R").to_snapshot()).is_equal(_cell_position(0, 1))
	assert_object(board.position_of(&"B")).is_null()
	board.move_occupant(&"G", second)
	assert_object(board.cell_at(first)).is_null()
	assert_array(board.cell_at(second).occupants).is_equal([&"G", &"R"])


func test_board_projection_accepts_projection_instances() -> void:
	var board := BoardProjection.new()
	var position := BoardPositionProjection.cell(2, 4)
	var fragment := FragmentProjection.from_snapshot(Fixtures.fragment("cross", 1, false))
	board.place_tile(position, fragment)
	assert_str(str(board.cell_at(position).tile.kind)).is_equal("cross")
	var position_like := BoardPositionProjection.cell(1, 1)
	board.place_tile(position_like, FragmentLike.new())
	assert_dict(board.cell_at(_cell_position(1, 1)).tile.to_snapshot()).is_equal(
		Fixtures.fragment("gate", 2, false, true, false, "worm", true)
	)
