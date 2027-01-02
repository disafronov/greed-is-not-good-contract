class_name BoardPositionProjection
extends RefCounted

## Public coordinate projection shared by recipients. It carries only the
## serializable cell or outer-line position wire shape and never evaluates
## rules; the server keeps its authoritative BoardPosition.

const AREA_CELL := &"cell"
const AREA_LINE := &"line"

var area: StringName = AREA_CELL
var row := 0
var column := 0
var side: StringName = &""
var index := -1


static func cell(row_value: int, column_value: int) -> RefCounted:
	var result = new()
	result.row = row_value
	result.column = column_value
	return result


static func line(side_value: StringName, index_value: int) -> RefCounted:
	var result = new()
	result.area = AREA_LINE
	result.side = side_value
	result.index = index_value
	return result


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var area_value := StringName(str(snapshot.get("area", AREA_CELL)))
	if area_value == AREA_LINE:
		return line(StringName(str(snapshot.get("side", ""))), int(snapshot.get("index", -1)))
	return cell(int(snapshot.get("row", 0)), int(snapshot.get("column", 0)))


func key() -> String:
	if area == AREA_LINE:
		return "line:%s:%d" % [side, index]
	return "cell:%d:%d" % [row, column]


func to_snapshot() -> Dictionary:
	if area == AREA_LINE:
		return {"area": str(AREA_LINE), "side": str(side), "index": index}
	return {"area": str(AREA_CELL), "row": row, "column": column}
