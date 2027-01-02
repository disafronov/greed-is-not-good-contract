class_name DeckProjection
extends RefCounted

## Public deck facts: the draw-pile count, the open discard pile, the initial
## kind counts. The ordered draw pile is never projected.

const FRAGMENT := preload("res://addons/contract/runtime/game_common/projections/fragment_projection.gd")

var draw_count_value := 0
var discard_pile: Array = []
var initial_counts: Dictionary = {}


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new()
	result.draw_count_value = max(0, int(snapshot.get("draw_count", 0)))
	for tile_snapshot: Variant in snapshot.get("discard_pile", []):
		result.discard_pile.append(FRAGMENT.from_snapshot(Dictionary(tile_snapshot)))
	var counts: Variant = snapshot.get("initial_counts", {})
	if counts is Dictionary:
		for kind: Variant in counts:
			result.initial_counts[StringName(str(kind))] = max(0, int(counts[kind]))
	return result


func draw_count() -> int:
	return draw_count_value


func to_snapshot() -> Dictionary:
	var discard_snapshots: Array[Dictionary] = []
	for tile: Variant in discard_pile:
		discard_snapshots.append(tile.to_snapshot())
	var count_snapshot := {}
	for kind: Variant in initial_counts:
		count_snapshot[str(kind)] = int(initial_counts[kind])
	return {
		"draw_count": draw_count_value,
		"discard_pile": discard_snapshots,
		"initial_counts": count_snapshot,
	}
