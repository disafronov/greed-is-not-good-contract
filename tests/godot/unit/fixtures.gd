extends RefCounted

## Reusable valid protocol payloads for the Common runtime unit tests.
##
## Payloads are built in GDScript with TYPE_INT numbers and int lobby player
## name keys so they match the RPC wire representation expected by the Godot
## binding guards. Tests duplicate these fixtures before mutating them.


static func match_settings() -> Dictionary:
	return {
		"schema_version": 3,
		"difficulty_sides": 6,
		"fragile_t": false,
		"victory_artifact_target": -1,
		"level_threat_counts": {},
	}


static func lobby_snapshot() -> Dictionary:
	return {
		"schema_version": 3,
		"revision": 7,
		"config_revision": 3,
		"lobby_cycle": 2,
		"player_ids": [10, 20, 30, 40],
		"ready_player_ids": [20],
		"player_names": {10: "Red", 20: "Green", 30: "Blue", 40: "Yellow"},
		"match_config": match_settings(),
		"locked_options": [],
	}


static func fragment(
	kind: String = "start",
	rotation: int = 0,
	is_armed: bool = true,
	is_pit: bool = false,
	has_key: bool = false,
	monster: String = "",
	crumbling_variant: bool = false
) -> Dictionary:
	return {
		"kind": kind,
		"rotation": rotation,
		"is_armed": is_armed,
		"is_pit": is_pit,
		"has_key": has_key,
		"monster": monster,
		"crumbling_variant": crumbling_variant,
	}


static func control() -> Dictionary:
	return {
		"phase": 2,
		"active_color": "R",
		"roll_owner": "",
		"roll_reason": -1,
		"roll_monster": "",
		"roll_color": "",
		"can_end_turn": true,
		"can_stay": true,
		"can_resist_greed": false,
		"can_extra_move": false,
		"victory_threshold": 3,
		"initial_stress_limit": 24,
		"recovery_can_give": false,
		"recovery_give_targets": [],
		"setup_index": 0,
		"remaining_exits": [],
		"targets":
		[
			{"position": {"area": "cell", "row": 0, "column": 1}},
		],
		"key_offers": {},
		"claim_key_color": "",
		"key_pickup_decision": "",
		"attack_hits": [],
		"attack_hit_monsters": [],
		"attack_monster": "",
		"moved_this_turn": false,
		"recovery_order": [],
		"recovery_round": 1,
		"recovery_heal": {},
		"recovery_develop": {},
		"recovery_active_color": "",
		"victory": false,
		"defeat_reason": "",
		"revision": 3,
		"result_verdict": "",
		"result_summary": "",
		"available_actions":
		[
			{
				"kind": "move",
				"arguments":
				{
					"position": {"area": "cell", "row": 0, "column": 1},
				},
			},
			{"kind": "stay", "arguments": {}, "note": "stay in place"},
		],
		"pending_tile_rotations": [],
	}


static func table() -> Dictionary:
	return {
		"board":
		{
			"cells":
			[
				{
					"position": {"area": "cell", "row": 0, "column": 0},
					"occupants": ["R"],
					"tile": fragment("start", 0, true),
				},
				{
					"position": {"area": "line", "side": "north", "index": 0},
					"occupants": ["G"],
				},
			],
		},
		"prisoners":
		[
			{
				"color": "B",
				"stress": 0,
				"stress_limit": 24,
				"has_key": false,
				"candle_lit": true,
				"fall_line": null,
			},
			{
				"color": "G",
				"stress": 1,
				"stress_limit": 24,
				"has_key": false,
				"candle_lit": true,
				"fall_line": {"area": "line", "side": "north", "index": 0},
			},
			{
				"color": "R",
				"stress": 0,
				"stress_limit": 24,
				"has_key": true,
				"candle_lit": true,
				"fall_line": null,
			},
			{
				"color": "Y",
				"stress": 0,
				"stress_limit": 24,
				"has_key": false,
				"candle_lit": true,
				"fall_line": null,
			},
		],
		"level":
		{
			"number": 1,
			"gold_cap": 6,
			"initial_gold_cap": 6,
			"deck":
			{
				"draw_count": 5,
				"discard_pile": [fragment("key", 0, true, false, true, "", true)],
				"initial_counts":
				{
					"t": 26,
					"cross": 10,
					"straight": 8,
					"key": 6,
					"gate": 4,
				},
			},
		},
		"turn":
		{
			"round_queue":
			{
				"players": ["R", "G", "B", "Y"],
				"order": ["R", "G", "B", "Y"],
				"cursor": 0,
			},
			"round_number": 1,
		},
		"gold": 0,
		"artifacts": 0,
	}


static func match_snapshot() -> Dictionary:
	return {
		"schema_version": 3,
		"table": table(),
		"match_id": 1,
		"state_revision": 0,
		"local_color": "R",
		"control": control(),
		"seats":
		[
			{"peer_id": 10, "color": "R", "player_name": "Red"},
			{"peer_id": 20, "color": "G", "player_name": "Green"},
			{"peer_id": 30, "color": "B", "player_name": "Blue"},
			{"peer_id": 40, "color": "Y", "player_name": "Yellow"},
		],
		"waiting": [],
	}


static func chat_entry(
	sequence: int = 4, author: String = "Anna", system: bool = false, color: String = "R"
) -> Dictionary:
	return {
		"sequence": sequence,
		"timestamp": 1710000000,
		"author": author,
		"text": "hello",
		"system": system,
		"color": color,
	}


static func chat_journal() -> Array:
	return [
		chat_entry(1, "Anna", false, "R"),
		chat_entry(2, "\u0421\u0438\u0441\u0442\u0435\u043c\u0430", true, ""),
	]


static func command(kind: String = "stay", arguments: Dictionary = {}) -> Dictionary:
	var result := {
		"match_id": 1,
		"state_revision": 0,
		"request_id": 1,
		"kind": kind,
	}
	result.merge(arguments)
	return result


static func accepted_result() -> Dictionary:
	return {
		"match_id": 5,
		"authoritative_match_id": 5,
		"request_id": 1,
		"kind": "stay",
		"accepted": true,
		"code": "accepted",
		"state_revision": 10,
	}
