extends SceneTree

## Standalone contract check run in an isolated scratch Godot project. Verifies
## the staged Godot contract scripts against the machine-readable catalog
## mounted under `res://addons/contract`.

const CATALOG_PATH := "res://addons/contract/docs/protocol/vectors/catalog.json"
const LOBBY_CONTRACT := preload("res://addons/contract/godot/lobby_contract.gd")
const MATCH_CONTRACT := preload("res://addons/contract/godot/match_session_contract.gd")
const NETWORK_PATHS := preload("res://addons/contract/godot/network_paths.gd")

var _failures: Array[String] = []


class ProbeLobbyContract:
	extends "res://addons/contract/godot/lobby_contract.gd"

	var events: Array[String] = []

	func _handle_request_join(peer_id: int, player_name: String, _protocol_version: int) -> void:
		events.append("join:%d:%s" % [peer_id, player_name])

	func _handle_request_lobby_ready(
		peer_id: int, is_ready: bool, config_revision: int, lobby_cycle: int
	) -> void:
		events.append(
			"ready:%d:%s:%d:%d" % [peer_id, is_ready, config_revision, lobby_cycle]
		)

	func _handle_request_setting(
		peer_id: int, option: String, value: Variant, lobby_cycle: int
	) -> void:
		events.append("setting:%d:%s:%s:%d" % [peer_id, option, str(value), lobby_cycle])

	func _handle_request_finish_match(peer_id: int, match_id: int) -> void:
		events.append("finish:%d:%d" % [peer_id, match_id])

	func _handle_request_abort_match(peer_id: int, match_id: int) -> void:
		events.append("abort:%d:%d" % [peer_id, match_id])

	func _handle_request_chat(peer_id: int, text: String) -> void:
		events.append("chat:%d:%s" % [peer_id, text])

	func _handle_apply_lobby_snapshot(snapshot: Dictionary) -> void:
		events.append("snapshot:%s" % str(snapshot.get("revision", 0)))

	func _handle_apply_chat(entries: Array) -> void:
		events.append("entries:%d" % entries.size())

	func _handle_reject_join(code: String, reason: String) -> void:
		events.append("rejected:%s:%s" % [code, reason])


class ProbeMatchContract:
	extends "res://addons/contract/godot/match_session_contract.gd"

	var events: Array[String] = []

	func _handle_submit_command(peer_id: int, command: Variant) -> void:
		var kind := ""
		if command is Dictionary:
			kind = str(Dictionary(command).get("kind", ""))
		events.append("submit:%d:%s" % [peer_id, kind])

	func _handle_apply_snapshot(snapshot: Dictionary) -> void:
		events.append("snapshot:%s" % str(snapshot.get("match_id", 0)))

	func _handle_end_match() -> void:
		events.append("end")

	func _handle_command_result(result: Dictionary) -> void:
		events.append("result:%s" % str(result.get("request_id", 0)))


func _initialize() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if not parsed is Dictionary:
		_failures.append("failed to parse %s" % CATALOG_PATH)
		_finish()
		return
	var catalog: Dictionary = _normalize_integers(parsed)
	_check_contract_scripts(catalog)
	_check_rpc_hooks()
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


func _check_rpc_hooks() -> void:
	var lobby: ProbeLobbyContract = ProbeLobbyContract.new()
	lobby.request_join("A")
	lobby.request_lobby_ready(true, 3, 2)
	lobby.request_setting("difficulty", 8, 2)
	lobby.request_finish_match(5)
	lobby.request_abort_match(5)
	lobby.request_chat("hi")
	lobby.apply_lobby_snapshot({"revision": 7})
	lobby.apply_chat([{"text": "hi"}])
	lobby.reject_join("lobby_full", "full")
	_expect_equal(
		lobby.events,
		[
			"join:0:A",
			"ready:0:true:3:2",
			"setting:0:difficulty:8:2",
			"finish:0:5",
			"abort:0:5",
			"chat:0:hi",
			"snapshot:7",
			"entries:1",
			"rejected:lobby_full:full",
		],
		"LobbyContract RPC hooks"
	)
	lobby.free()

	var match_session: ProbeMatchContract = ProbeMatchContract.new()
	match_session.submit_command({"kind": "stay"})
	match_session.apply_snapshot({"match_id": 5})
	match_session.end_match()
	match_session.command_result({"request_id": 2})
	_expect_equal(
		match_session.events,
		["submit:0:stay", "snapshot:5", "end", "result:2"],
		"MatchSessionContract RPC hooks"
	)
	match_session.free()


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
