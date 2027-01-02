class_name LevelProjection
extends RefCounted

## Public level facts projected to clients.

const DECK := preload("res://addons/contract/runtime/game_common/projections/deck_projection.gd")

var number := 1
var gold_cap := 0
var initial_gold_cap := 0
var deck: RefCounted = DECK.new()


static func from_snapshot(snapshot: Dictionary) -> RefCounted:
	var result = new()
	result.number = max(1, int(snapshot.get("number", 1)))
	result.gold_cap = max(0, int(snapshot.get("gold_cap", 0)))
	result.initial_gold_cap = max(0, int(snapshot.get("initial_gold_cap", result.gold_cap)))
	result.deck = DECK.from_snapshot(Dictionary(snapshot.get("deck", {})))
	return result


func to_snapshot() -> Dictionary:
	return {
		"number": number,
		"gold_cap": gold_cap,
		"initial_gold_cap": initial_gold_cap,
		"deck": deck.to_snapshot(),
	}
