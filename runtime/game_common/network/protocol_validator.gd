class_name ProtocolValidator
extends RefCounted

## Strict wire validation against the normative protocol contract.
##
## Every nested lobby/match snapshot, command request/result envelope and chat
## journal is validated against the pinned normative JSON Schemas under
## `addons/contract/docs/protocol/schemas/` before any state mutation. Schema
## validation is followed by explicit Godot binding guards (TYPE_INT integers,
## String/StringName string rules and map key shapes) and semantic cross-field
## checks that JSON Schema cannot express. The validator is pure GDScript and
## runs on every Godot target without Python; the pinned contract vectors are
## the executable reference in tests.

const FORGE := preload("res://addons/contract/runtime/ForgeJSONGD/ForgeJSONGD.gd")
const SCHEMA_DIR := "res://addons/contract/docs/protocol/schemas/"

const SCHEMA_FILES: Array[String] = [
	"common.schema.json",
	"lobby_snapshot.schema.json",
	"match_settings.schema.json",
	"match_snapshot.schema.json",
	"seat.schema.json",
	"table_snapshot.schema.json",
	"match_control.schema.json",
	"chat_entry.schema.json",
	"chat_journal.schema.json",
	"command_request.schema.json",
	"command_result.schema.json",
]
const COLORS: Array[String] = ["R", "G", "B", "Y"]
const SUPPORTED_DIFFICULTY_SIDES: Array[int] = [4, 6, 8, 10, 12, 20]
const SUPPORTED_THREAT_KINDS: Array[String] = [
	"worm",
	"abomination",
	"straight_fissure",
	"diagonal_fissure",
	"instability_point",
]
## Reserved server-owned author marker from the contract catalog. It is a
## protocol value and is never localized.
const SYSTEM_AUTHOR := "Система"

static var _schemas: Dictionary = {}
static var _schemas_ready := false


## Loads and registers every normative schema once. A missing schema fails
## closed so validation never silently accepts data.
static func _ensure_schemas() -> void:
	if _schemas_ready:
		return
	_schemas_ready = true
	for schema_file: String in SCHEMA_FILES:
		var path := SCHEMA_DIR + schema_file
		if not FileAccess.file_exists(path):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary:
			continue
		var schema := Dictionary(_normalize_numbers(parsed))
		_schemas[schema_file] = schema
		FORGE.register_schema(schema, schema_file)


static func _normalize_numbers(value: Variant) -> Variant:
	if value is float:
		if is_finite(value) and value == floorf(value):
			return int(value)
		return value
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value:
			result[key] = _normalize_numbers(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item: Variant in value:
			result.append(_normalize_numbers(item))
		return result
	return value


## Validates a complete lobby snapshot, including nested settings and the
## semantic readiness/roster invariants.
static func validate_lobby_snapshot(snapshot: Dictionary) -> String:
	var error := _schema_error(snapshot, "lobby_snapshot.schema.json", "lobby snapshot")
	if not error.is_empty():
		return error
	error = _binding_error(
		snapshot, _schemas["lobby_snapshot.schema.json"], "lobby_snapshot.schema.json"
	)
	if not error.is_empty():
		return "invalid lobby snapshot: %s" % error
	var player_ids: Array = snapshot.get("player_ids", [])
	var ready_player_ids: Array = snapshot.get("ready_player_ids", [])
	if not _is_sorted_unique(player_ids):
		return "lobby snapshot player_ids are not sorted ascending unique"
	if not _is_sorted_unique(ready_player_ids):
		return "lobby snapshot ready_player_ids are not sorted ascending unique"
	for ready_id: Variant in ready_player_ids:
		if not player_ids.has(ready_id):
			return "lobby snapshot ready player is not seated"
	var names: Variant = snapshot.get("player_names", {})
	if not names is Dictionary:
		return "invalid lobby snapshot player_names"
	for key: Variant in names:
		if not _is_int(key):
			return "lobby snapshot player_names keys must be int"
	if names.size() != player_ids.size():
		return "lobby snapshot player_names must cover every player_id"
	for player_id: Variant in player_ids:
		if not names.has(player_id):
			return "lobby snapshot player_names is missing player %s" % str(player_id)
		var display_name := str(names[player_id])
		if display_name != display_name.strip_edges():
			return "lobby snapshot player_names are not normalized"
	return ""


## Validates a standalone match settings snapshot strictly.
static func validate_match_settings(snapshot: Dictionary) -> String:
	var error := _schema_error(snapshot, "match_settings.schema.json", "match settings")
	if not error.is_empty():
		return error
	error = _binding_error(
		snapshot, _schemas["match_settings.schema.json"], "match_settings.schema.json"
	)
	if not error.is_empty():
		return "invalid match settings: %s" % error
	var counts: Variant = snapshot.get("level_threat_counts", {})
	if not counts is Dictionary:
		return "invalid match settings level_threat_counts"
	for level_key: Variant in counts:
		if not _is_string(level_key):
			return "match settings level_threat_counts keys must be strings"
		var entry: Variant = counts[level_key]
		if not entry is Dictionary:
			return "invalid match settings level_threat_counts entry"
		for kind_key: Variant in entry:
			if not _is_string(kind_key):
				return "match settings threat kind keys must be strings"
	return ""


## Validates request_setting's level_threat_counts value (not a snapshot).
static func validate_level_threat_counts(raw: Variant) -> String:
	if not raw is Dictionary:
		return "invalid level_threat_counts"
	var seen_levels := {}
	for level_key: Variant in raw:
		if not _is_string(level_key):
			return "invalid level_threat_counts level key"
		var level_text := str(level_key)
		if not _is_canonical_level_key(level_text):
			return "invalid level_threat_counts level: %s" % level_text
		var numeric_level := int(level_text)
		if seen_levels.has(numeric_level):
			return "duplicate level_threat_counts level: %s" % level_text
		seen_levels[numeric_level] = true
		var counts: Variant = raw[level_key]
		if not counts is Dictionary:
			return "invalid level_threat_counts entry for level %s" % level_text
		for kind_key: Variant in counts:
			if not _is_string(kind_key):
				return "invalid threat kind key"
			var kind_text := str(kind_key)
			if not SUPPORTED_THREAT_KINDS.has(kind_text):
				return "unsupported threat kind: %s" % kind_text
			var count: Variant = counts[kind_key]
			if not _is_int(count) or int(count) < 0:
				return "invalid threat count for %s" % kind_text
	return ""


## Validates one complete per-recipient match snapshot, including the nested
## table/control/seats/waiting projections and recipient visibility rules.
static func validate_match_snapshot(snapshot: Dictionary) -> String:
	var error := _schema_error(snapshot, "match_snapshot.schema.json", "match snapshot")
	if not error.is_empty():
		return error
	error = _binding_error(
		snapshot, _schemas["match_snapshot.schema.json"], "match_snapshot.schema.json"
	)
	if not error.is_empty():
		return "invalid match snapshot: %s" % error
	var local_color := str(snapshot.get("local_color", ""))
	var seats: Array = snapshot.get("seats", [])
	var seat_colors: Array = []
	var seat_peers := {}
	var previous_peer_id := -1
	for seat: Variant in seats:
		if not seat is Dictionary:
			return "invalid match snapshot seat"
		var color := str(Dictionary(seat).get("color", ""))
		var peer_id: Variant = Dictionary(seat).get("peer_id", 0)
		if seat_colors.has(color) or seat_peers.has(peer_id):
			return "invalid match snapshot duplicate seat color or peer"
		if int(peer_id) <= previous_peer_id:
			return "match snapshot seats are not sorted by ascending peer id"
		previous_peer_id = int(peer_id)
		seat_colors.append(color)
		seat_peers[peer_id] = true
	if not seat_colors.has(local_color):
		return "match snapshot local_color does not name a seat"
	var waiting: Array = snapshot.get("waiting", [])
	for index in range(1, waiting.size()):
		if int(waiting[index]) <= int(waiting[index - 1]):
			return "match snapshot waiting peer ids are not ascending unique"
	for peer_id: Variant in waiting:
		if not seat_peers.has(peer_id):
			return "match snapshot waiting peer is not seated"
	var table: Variant = snapshot.get("table", {})
	if table is Dictionary:
		error = _validate_table_semantics(Dictionary(table))
		if not error.is_empty():
			return error
	var control: Variant = snapshot.get("control", {})
	if control is Dictionary:
		error = _validate_control_visibility(Dictionary(control), local_color)
		if not error.is_empty():
			return error
	return ""


static func _validate_table_semantics(table: Dictionary) -> String:
	const PRISONER_COLOR_ORDER: Array[String] = ["B", "G", "R", "Y"]
	var board: Variant = table.get("board", {})
	if board is Dictionary:
		var cells: Variant = Dictionary(board).get("cells", [])
		if cells is Array:
			var keys: Array[String] = []
			for cell: Variant in cells:
				if not cell is Dictionary:
					return "invalid match snapshot cell"
				var entry: Dictionary = Dictionary(cell)
				var position: Variant = entry.get("position", {})
				var key := _position_key(position)
				if keys.has(key):
					return "match snapshot duplicate board cell position"
				keys.append(key)
				var occupants: Variant = entry.get("occupants", [])
				if occupants is Array:
					if _has_unsorted_or_duplicate(occupants):
						return "match snapshot cell occupants are not sorted unique"
				var has_occupants: bool = occupants is Array and not occupants.is_empty()
				if not has_occupants and not entry.has("tile") and not entry.has("treasures"):
					return "match snapshot contains an empty board cell"
			var sorted_keys := keys.duplicate()
			sorted_keys.sort()
			if keys != sorted_keys:
				return "match snapshot board cells are not sorted by position key"
	var prisoners: Variant = table.get("prisoners", [])
	if prisoners is Array:
		var prisoner_colors: Array = []
		for prisoner: Variant in prisoners:
			if not prisoner is Dictionary:
				return "invalid match snapshot prisoner"
			prisoner_colors.append(str(Dictionary(prisoner).get("color", "")))
		if not _same_strings(prisoner_colors, PRISONER_COLOR_ORDER):
			return "match snapshot prisoners are not sorted B, G, R, Y"
	var turn: Variant = table.get("turn", {})
	if turn is Dictionary:
		var round_queue: Variant = Dictionary(turn).get("round_queue", {})
		if round_queue is Dictionary:
			var players: Variant = Dictionary(round_queue).get("players", [])
			if not _same_strings(players, COLORS):
				return "match snapshot round_queue players are not the seat order"
	var level: Variant = table.get("level", {})
	if level is Dictionary:
		var deck: Variant = Dictionary(level).get("deck", {})
		if deck is Dictionary:
			var counts: Variant = Dictionary(deck).get("initial_counts", {})
			if counts is Dictionary:
				for kind: Variant in counts:
					if not _is_string(kind):
						return "match snapshot initial_counts keys must be strings"
	return ""


static func _validate_control_visibility(control: Dictionary, local_color: String) -> String:
	for map_key: String in ["key_offers", "recovery_heal", "recovery_develop"]:
		var map: Variant = control.get(map_key, {})
		if map is Dictionary:
			for key: Variant in map:
				if not _is_string(key):
					return "match snapshot %s keys must be strings" % map_key
	var pending_tile: Variant = control.get("pending_tile", null)
	if pending_tile is Dictionary and str(control.get("active_color", "")) != local_color:
		return "match snapshot pending_tile is visible to a non-owning recipient"
	var pending_roll: Variant = control.get("pending_roll", null)
	if pending_roll is Dictionary:
		var spec: Variant = Dictionary(pending_roll).get("spec", {})
		if not spec is Dictionary or str(Dictionary(spec).get("actor", "")) != local_color:
			return "match snapshot pending_roll is visible to a non-owning recipient"
	for field: String in ["claim_key_color", "key_pickup_decision"]:
		var value := str(control.get(field, ""))
		if not value.is_empty() and value != local_color:
			return "match snapshot %s names another recipient" % field
	var key_offers: Variant = control.get("key_offers", {})
	if key_offers is Dictionary:
		for giver: Variant in key_offers:
			if str(giver) != local_color:
				return "match snapshot key_offers leaks another recipient's offers"
	var attack_hits: Variant = control.get("attack_hits", [])
	var attack_hit_monsters: Variant = control.get("attack_hit_monsters", [])
	if attack_hits is Array and attack_hit_monsters is Array:
		if attack_hits.size() != attack_hit_monsters.size():
			return "match snapshot attack_hit_monsters does not align with attack_hits"
	if attack_hits is Array:
		for color: Variant in attack_hits:
			if str(color) != local_color:
				return "match snapshot attack_hits leaks another recipient"
	return ""


## Validates one chat entry shape and its system-author invariant.
static func validate_chat_entry(entry: Variant) -> String:
	if not entry is Dictionary:
		return "invalid chat entry: expected object"
	var error := _schema_error(entry, "chat_entry.schema.json", "chat entry")
	if not error.is_empty():
		return error
	error = _binding_error(entry, _schemas["chat_entry.schema.json"], "chat_entry.schema.json")
	if not error.is_empty():
		return "invalid chat entry: %s" % error
	return _chat_entry_semantics(Dictionary(entry))


static func _chat_entry_semantics(entry: Dictionary) -> String:
	if bool(entry.get("system", false)):
		if str(entry.get("author", "")) != SYSTEM_AUTHOR:
			return "chat system entry must use the reserved system author"
		if not str(entry.get("color", "")).is_empty():
			return "chat system entry must have an empty color"
	return ""


## Validates the complete bounded chat journal before replacing local history.
static func validate_chat_journal(entries: Variant) -> String:
	if not entries is Array:
		return "invalid chat journal: expected array"
	var error := _schema_error(entries, "chat_journal.schema.json", "chat journal")
	if not error.is_empty():
		return error
	error = _binding_error(
		entries, _schemas["chat_journal.schema.json"], "chat_journal.schema.json"
	)
	if not error.is_empty():
		return "invalid chat journal: %s" % error
	var previous_sequence := 0
	for raw: Variant in entries:
		if not raw is Dictionary:
			return "invalid chat journal entry"
		error = _chat_entry_semantics(Dictionary(raw))
		if not error.is_empty():
			return error
		var sequence := int(Dictionary(raw).get("sequence", 0))
		if sequence <= previous_sequence:
			return "invalid chat journal sequence order"
		previous_sequence = sequence
	return ""


## Validates one command request object against the flat per-kind schema.
## Correlation and authorization checks remain the server session's job.
static func validate_command_request(command: Variant) -> String:
	if not command is Dictionary:
		return "invalid command request: expected object"
	var error := _schema_error(command, "command_request.schema.json", "command request")
	if not error.is_empty():
		return error
	error = _binding_error(
		command, _schemas["command_request.schema.json"], "command_request.schema.json"
	)
	if not error.is_empty():
		return "invalid command request: %s" % error
	return ""


## Validates one command result envelope, including the accepted/code and
## accepted/kind cross-field invariants.
static func validate_command_result(result: Dictionary) -> String:
	var error := _schema_error(result, "command_result.schema.json", "command result")
	if not error.is_empty():
		return error
	error = _binding_error(
		result, _schemas["command_result.schema.json"], "command_result.schema.json"
	)
	if not error.is_empty():
		return "invalid command result: %s" % error
	return ""


## Returns the strict normalized command result shape, or an empty dictionary
## when the payload does not conform to the contract.
static func normalize_command_result(result: Dictionary) -> Dictionary:
	if not validate_command_result(result).is_empty():
		return {}
	return {
		"match_id": int(result.get("match_id", 0)),
		"authoritative_match_id": int(result.get("authoritative_match_id", 0)),
		"request_id": int(result.get("request_id", 0)),
		"kind": str(result.get("kind", "")),
		"accepted": bool(result.get("accepted", false)),
		"code": str(result.get("code", "")),
		"state_revision": int(result.get("state_revision", 0)),
	}


static func _schema_error(value: Variant, schema_file: String, label: String) -> String:
	_ensure_schemas()
	if not _schemas.has(schema_file):
		return "invalid %s: schema %s is unavailable" % [label, schema_file]
	var errors: Array = FORGE.validate_json(value, _schemas[schema_file])
	if errors.is_empty():
		return ""
	var first: Variant = errors[0]
	if first is Dictionary:
		var path := str(Dictionary(first).get("path", ""))
		var message := str(Dictionary(first).get("message", "schema validation failed"))
		if path.is_empty():
			return "invalid %s: %s" % [label, message]
		return "invalid %s at %s: %s" % [label, path, message]
	return "invalid %s: %s" % [label, str(first)]


## Enforces the Godot binding rules a JSON Schema validator cannot: integers
## must be TYPE_INT (not an integral float), strings must be TYPE_STRING except
## the request/result kind and result code which may be String or StringName.
static func _binding_error(
	value: Variant,
	schema: Variant,
	root_name: String,
	path: String = "",
	schema_pointer: String = ""
) -> String:
	if schema is bool:
		return ""
	if not schema is Dictionary:
		return ""
	var schema_dict: Dictionary = Dictionary(schema)
	if schema_dict.has("$ref"):
		var resolved := _resolve_ref(root_name, str(schema_dict["$ref"]))
		if resolved[0] == null:
			return "unresolved schema reference %s" % str(schema_dict["$ref"])
		return _binding_error(value, resolved[0], str(resolved[1]), path, str(resolved[2]))
	var all_of: Variant = schema_dict.get("allOf", null)
	if all_of is Array:
		for index in all_of.size():
			var error := _binding_error(
				value, all_of[index], root_name, path, schema_pointer + "/allOf/" + str(index)
			)
			if not error.is_empty():
				return error
	for combinator: String in ["anyOf", "oneOf"]:
		var branches: Variant = schema_dict.get(combinator, null)
		if branches is Array:
			var matched := false
			var first_error := ""
			for index in branches.size():
				var branch_pointer := schema_pointer + "/" + combinator + "/" + str(index)
				if not _schema_matches(value, branches[index], root_name, branch_pointer):
					continue
				matched = true
				var error := _binding_error(value, branches[index], root_name, path, branch_pointer)
				if error.is_empty():
					first_error = ""
					break
				if first_error.is_empty():
					first_error = error
			if matched and not first_error.is_empty():
				return first_error
	if schema_dict.has("if"):
		var selected_branch: Variant = null
		var selected_pointer := ""
		if _schema_matches(value, schema_dict["if"], root_name, schema_pointer + "/if"):
			selected_branch = schema_dict.get("then", null)
			selected_pointer = schema_pointer + "/then"
		else:
			selected_branch = schema_dict.get("else", null)
			selected_pointer = schema_pointer + "/else"
		if selected_branch != null:
			var error := _binding_error(value, selected_branch, root_name, path, selected_pointer)
			if not error.is_empty():
				return error
	var type_value: Variant = schema_dict.get("type", null)
	if type_value is String:
		var error := _type_binding_error(value, str(type_value), path)
		if not error.is_empty():
			return error
	elif type_value is Array:
		var matched_type := false
		for candidate: Variant in type_value:
			if candidate is String and _type_binding_error(value, str(candidate), path).is_empty():
				matched_type = true
				break
		if not matched_type:
			return "%s does not match any allowed type" % _path_label(path)
	if value is Dictionary:
		var properties: Variant = schema_dict.get("properties", null)
		if properties is Dictionary:
			for key: Variant in properties:
				if value.has(key):
					var error := _binding_error(
						value[key],
						properties[key],
						root_name,
						path + "/" + str(key),
						schema_pointer + "/properties/" + _pointer_escape(str(key))
					)
					if not error.is_empty():
						return error
		var patterns: Variant = schema_dict.get("patternProperties", null)
		var pattern_regexes := _compile_patterns(patterns)
		if patterns is Dictionary:
			for pattern: Variant in patterns:
				var regex: RegEx = pattern_regexes.get(pattern, null)
				if regex == null:
					continue
				for key: Variant in value:
					if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
						continue
					if regex.search(str(key)) != null:
						var error := _binding_error(
							value[key],
							patterns[pattern],
							root_name,
							path + "/" + str(key),
							schema_pointer + "/patternProperties/" + _pointer_escape(str(pattern))
						)
						if not error.is_empty():
							return error
		var names_schema: Variant = schema_dict.get("propertyNames", null)
		if names_schema is Dictionary:
			for key: Variant in value:
				var error := _binding_error(
					key,
					names_schema,
					root_name,
					path + "/" + str(key),
					schema_pointer + "/propertyNames"
				)
				if not error.is_empty():
					return error
		var dependent: Variant = schema_dict.get("dependentSchemas", null)
		if dependent is Dictionary:
			for key: Variant in dependent:
				if value.has(key):
					var error := _binding_error(
						value,
						dependent[key],
						root_name,
						path + "/" + str(key),
						schema_pointer + "/dependentSchemas/" + _pointer_escape(str(key))
					)
					if not error.is_empty():
						return error
		var additional: Variant = schema_dict.get("additionalProperties", null)
		if additional is Dictionary:
			for key: Variant in value:
				if properties is Dictionary and properties.has(key):
					continue
				if _key_matches_any_pattern(key, pattern_regexes):
					continue
				var error := _binding_error(
					value[key],
					additional,
					root_name,
					path + "/" + str(key),
					schema_pointer + "/additionalProperties"
				)
				if not error.is_empty():
					return error
	if value is Array:
		var start := 0
		var prefix_items: Variant = schema_dict.get("prefixItems", null)
		if prefix_items is Array:
			for index in mini(value.size(), prefix_items.size()):
				var error := _binding_error(
					value[index],
					prefix_items[index],
					root_name,
					path + "/" + str(index),
					schema_pointer + "/prefixItems/" + str(index)
				)
				if not error.is_empty():
					return error
			start = prefix_items.size()
		var items: Variant = schema_dict.get("items", null)
		if items is Dictionary:
			for index in range(start, value.size()):
				var error := _binding_error(
					value[index],
					items,
					root_name,
					path + "/" + str(index),
					schema_pointer + "/items"
				)
				if not error.is_empty():
					return error
		elif items is Array:
			for index in range(start, mini(value.size(), items.size())):
				var error := _binding_error(
					value[index],
					items[index],
					root_name,
					path + "/" + str(index),
					schema_pointer + "/items/" + str(index)
				)
				if not error.is_empty():
					return error
	return ""


static func _schema_matches(
	value: Variant, schema: Variant, root_name: String, schema_pointer: String
) -> bool:
	if schema is bool:
		return bool(schema)
	if not schema is Dictionary:
		return false
	if schema_pointer.is_empty():
		return FORGE.validate_json(value, schema).is_empty()
	var probe: Dictionary = {"$ref": "%s#%s" % [root_name, schema_pointer]}
	return FORGE.validate_json(value, probe).is_empty()


static func _pointer_escape(segment: String) -> String:
	return segment.replace("~", "~0").replace("/", "~1")


static func _compile_patterns(patterns: Variant) -> Dictionary:
	var result := {}
	if not patterns is Dictionary:
		return result
	for pattern: Variant in patterns:
		var regex := RegEx.create_from_string(str(pattern))
		if regex != null:
			result[pattern] = regex
	return result


static func _key_matches_any_pattern(key: Variant, pattern_regexes: Dictionary) -> bool:
	if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
		return false
	var text := str(key)
	for pattern: Variant in pattern_regexes:
		var regex: RegEx = pattern_regexes[pattern]
		if regex != null and regex.search(text) != null:
			return true
	return false


static func _type_binding_error(value: Variant, type_name: String, path: String) -> String:
	var matches := false
	match type_name:
		"integer":
			matches = _is_int(value)
		"string":
			matches = _is_wire_string(value, path)
		"boolean":
			matches = typeof(value) == TYPE_BOOL
		"null":
			matches = value == null
		"number":
			matches = typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
		"array":
			matches = value is Array
		"object":
			matches = value is Dictionary
		_:
			return ""
	if matches:
		return ""
	return "%s must be a %s" % [_path_label(path), type_name]


static func _resolve_ref(root_name: String, reference: String) -> Array:
	var file := root_name
	var pointer := ""
	if reference.contains("#"):
		var parts := reference.split("#", true, 1)
		if not parts[0].is_empty():
			file = parts[0]
		pointer = parts[1]
	else:
		file = reference
	var schema: Variant = _schemas.get(file, null)
	if pointer.is_empty():
		return [schema, file, pointer]
	for segment: String in pointer.split("/", false):
		if not schema is Dictionary:
			return [null, file, pointer]
		var key := segment.replace("~1", "/").replace("~0", "~")
		schema = Dictionary(schema).get(key, null)
	return [schema, file, pointer]


static func _is_wire_string(value: Variant, path: String) -> bool:
	if _is_string(value):
		return true
	if typeof(value) != TYPE_STRING_NAME:
		return false
	return path == "/kind" or path == "/code"


static func _path_label(path: String) -> String:
	return path if not path.is_empty() else "/"


static func _is_int(value: Variant) -> bool:
	return typeof(value) == TYPE_INT


static func _is_string(value: Variant) -> bool:
	return typeof(value) == TYPE_STRING


static func _is_sorted_unique(values: Array) -> bool:
	for index in range(1, values.size()):
		if int(values[index]) <= int(values[index - 1]):
			return false
	return true


static func _has_unsorted_or_duplicate(values: Array) -> bool:
	for index in range(1, values.size()):
		if str(values[index]) <= str(values[index - 1]):
			return true
	return false


static func _same_strings(values: Variant, expected: Array) -> bool:
	if not values is Array:
		return false
	var actual: Array = values
	if actual.size() != expected.size():
		return false
	for index in expected.size():
		if typeof(actual[index]) != TYPE_STRING:
			return false
		if str(actual[index]) != str(expected[index]):
			return false
	return true


static func _is_canonical_level_key(text: String) -> bool:
	if text.is_empty() or text[0] == "0":
		return false
	for character in text:
		if character < "0" or character > "9":
			return false
	return true


static func _position_key(position: Variant) -> String:
	if not position is Dictionary:
		return ""
	var entry: Dictionary = Dictionary(position)
	if str(entry.get("area", "")) == "line":
		return "line:%s:%d" % [str(entry.get("side", "")), int(entry.get("index", 0))]
	return "cell:%d:%d" % [int(entry.get("row", 0)), int(entry.get("column", 0))]
