extends SceneTree

## Standalone contract check run in an isolated scratch Godot project. Verifies
## the staged Godot contract scripts against the machine-readable catalog
## mounted under `res://addons/contract`.

const CATALOG_PATH := "res://addons/contract/docs/protocol/vectors/catalog.json"
const LOBBY_CONTRACT := preload("res://addons/contract/godot/lobby_contract.gd")
const MATCH_CONTRACT := preload("res://addons/contract/godot/match_session_contract.gd")
const NETWORK_PATHS := preload("res://addons/contract/godot/network_paths.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if not parsed is Dictionary:
		_failures.append("failed to parse %s" % CATALOG_PATH)
		_finish()
		return
	var catalog: Dictionary = _normalize_integers(parsed)
	_check_contract_scripts(catalog)
	var lobby: Node = LOBBY_CONTRACT.new()
	var match_session: Node = MATCH_CONTRACT.new()
	lobby.free()
	match_session.free()
	_finish()


func _check_contract_scripts(catalog: Dictionary) -> void:
	var protocol: Dictionary = _dictionary(catalog.get("protocol"))
	var schema_version := int(protocol.get("schema_version", -1))
	_expect_equal(
		int(LOBBY_CONTRACT.SCHEMA_VERSION),
		schema_version,
		"LobbyContract.SCHEMA_VERSION"
	)
	_expect_equal(
		int(MATCH_CONTRACT.SCHEMA_VERSION),
		schema_version,
		"MatchSessionContract.SCHEMA_VERSION"
	)

	var transport: Dictionary = _dictionary(catalog.get("transport"))
	_expect_equal(
		str(LOBBY_CONTRACT.SYSTEM_AUTHOR),
		str(transport.get("system_author", "")),
		"LobbyContract.SYSTEM_AUTHOR"
	)

	var enums: Dictionary = _dictionary(catalog.get("enums"))
	_expect_equal(
		_ints(LOBBY_CONTRACT.DIFFICULTY_SIDES),
		_ints(enums.get("difficulty_sides", [])),
		"LobbyContract.DIFFICULTY_SIDES"
	)

	var fields: Dictionary = _dictionary(catalog.get("fields"))
	_expect_sorted_strings(
		LOBBY_CONTRACT.SNAPSHOT_FIELDS,
		fields.get("lobby_snapshot", []),
		"LobbyContract.SNAPSHOT_FIELDS"
	)
	_expect_sorted_strings(
		LOBBY_CONTRACT.CHAT_ENTRY_FIELDS,
		fields.get("chat_entry", []),
		"LobbyContract.CHAT_ENTRY_FIELDS"
	)
	_expect_sorted_strings(
		MATCH_CONTRACT.SNAPSHOT_FIELDS,
		fields.get("match_snapshot", []),
		"MatchSessionContract.SNAPSHOT_FIELDS"
	)
	_expect_sorted_strings(
		MATCH_CONTRACT.SEAT_FIELDS,
		fields.get("seat", []),
		"MatchSessionContract.SEAT_FIELDS"
	)

	var network_paths: Dictionary = _dictionary(catalog.get("network_paths"))
	var constants: Dictionary = NETWORK_PATHS.new().get_script().get_script_constant_map()
	_expect_equal(
		_canonical_json(constants),
		_canonical_json(network_paths),
		"NetworkPaths constants"
	)


func _expect_equal(actual: Variant, expected: Variant, label: String) -> void:
	if actual != expected:
		_failures.append("%s: %s does not match %s" % [label, str(actual), str(expected)])


func _expect_sorted_strings(actual: Variant, expected: Variant, label: String) -> void:
	if not actual is Array or not expected is Array:
		_failures.append("%s: both values must be arrays" % label)
		return
	_expect_equal(_sorted_strings(actual), _sorted_strings(expected), label)


func _finish() -> void:
	if not _failures.is_empty():
		for failure: String in _failures:
			push_error(failure)
		print("Standalone Godot contract check failed: %d error(s)" % _failures.size())
		quit(1)
		return
	print("Standalone Godot contract check passed")
	quit()


func _dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _ints(values: Variant) -> Array:
	var result: Array = []
	if not values is Array:
		return result
	for value: Variant in values:
		result.append(int(value))
	return result


func _sorted_strings(values: Variant) -> Array:
	var result: Array = []
	if not values is Array:
		return result
	for value: Variant in values:
		result.append(str(value))
	result.sort()
	return result


func _canonical_json(value: Variant) -> String:
	return JSON.stringify(_sorted_value(value))


func _sorted_value(value: Variant) -> Variant:
	if value is Dictionary:
		var keys: Array = value.keys()
		keys.sort_custom(
			func(left: Variant, right: Variant) -> bool: return str(left) < str(right)
		)
		var result: Dictionary = {}
		for key: Variant in keys:
			result[str(key)] = _sorted_value(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item: Variant in value:
			result.append(_sorted_value(item))
		return result
	if value is StringName:
		return str(value)
	return value


func _normalize_integers(value: Variant) -> Variant:
	if value is float:
		if is_equal_approx(value, roundf(value)):
			return int(value)
		return value
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value:
			result[key] = _normalize_integers(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item: Variant in value:
			result.append(_normalize_integers(item))
		return result
	return value
