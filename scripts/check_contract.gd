extends SceneTree

## Standalone Godot contract probe executed in an isolated scratch project by
## the Python pytest suite. It imports the staged Godot contract scripts,
## checks their constants against the machine-readable catalog under
## `res://addons/contract`, dispatches every RPC endpoint to its hook and
## forwards the arguments verbatim. When `CONTRACT_CHECK_REPORT` is set, it
## writes the per-check results and observed script surface as JSON for
## parameterized Python assertions. The observations expose the documented
## contract signals and runtime method signatures independently of the catalog
## so Python tests can still catch a catalog and script that were changed
## together in the wrong way.

const CATALOG_PATH := "res://addons/contract/docs/protocol/vectors/catalog.json"
const LOBBY_CONTRACT := preload("res://addons/contract/godot/lobby_contract.gd")
const MATCH_CONTRACT := preload("res://addons/contract/godot/match_session_contract.gd")
const NETWORK_PATHS := preload("res://addons/contract/godot/network_paths.gd")
const REPORT_ENV := "CONTRACT_CHECK_REPORT"

var _checks: Array[Dictionary] = []
var _failures: Array[String] = []
var _observations: Dictionary = {}


class ProbeLobbyContract:
	extends "res://addons/contract/godot/lobby_contract.gd"

	var events: Array[String] = []

	func _handle_request_join(peer_id: int, player_name: String, protocol_version: int) -> void:
		events.append("join:%d:%s:%d" % [peer_id, player_name, protocol_version])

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
		events.append(
			"snapshot:%s:%s" % [str(snapshot.get("revision", 0)), str(snapshot.get("lobby_cycle", 0))]
		)

	func _handle_apply_chat(entries: Array) -> void:
		var first := ""
		if not entries.is_empty() and entries[0] is Dictionary:
			first = str(Dictionary(entries[0]).get("text", ""))
		events.append("entries:%d:%s" % [entries.size(), first])

	func _handle_reject_join(code: String, reason: String) -> void:
		events.append("rejected:%s:%s" % [code, reason])


class ProbeMatchContract:
	extends "res://addons/contract/godot/match_session_contract.gd"

	var events: Array[String] = []

	func _handle_submit_command(peer_id: int, command: Variant) -> void:
		var kind := ""
		var request_id := 0
		if command is Dictionary:
			kind = str(Dictionary(command).get("kind", ""))
			request_id = int(Dictionary(command).get("request_id", 0))
		events.append("submit:%d:%s:%d" % [peer_id, kind, request_id])

	func _handle_apply_snapshot(snapshot: Dictionary) -> void:
		events.append(
			"snapshot:%s:%s" % [str(snapshot.get("match_id", 0)), str(snapshot.get("state_revision", 0))]
		)

	func _handle_end_match() -> void:
		events.append("end")

	func _handle_command_result(result: Dictionary) -> void:
		events.append(
			"result:%s:%s" % [str(result.get("request_id", 0)), str(result.get("code", ""))]
		)


func _initialize() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if not parsed is Dictionary:
		_record_failure("catalog:parse", "failed to parse %s" % CATALOG_PATH)
		_finish()
		return
	var catalog: Dictionary = _normalize_integers(parsed)
	_observe_contract_surface(catalog)
	_check_contract_constants(catalog)
	_check_rpc_hooks()
	_finish()


func _observe_contract_surface(catalog: Dictionary) -> void:
	var lobby_methods: Array = []
	var match_methods: Array = []
	for raw: Variant in catalog.get("rpcs", []):
		var rpc := _dictionary(raw)
		var method := str(rpc.get("method", ""))
		if method.is_empty():
			continue
		if str(rpc.get("contract", "")).ends_with("lobby_contract.gd"):
			lobby_methods.append(method)
		elif str(rpc.get("contract", "")).ends_with("match_session_contract.gd"):
			match_methods.append(method)
	_observations = {
		"signals": {
			"LobbyContract": _script_signals(LOBBY_CONTRACT),
			"MatchSessionContract": _script_signals(MATCH_CONTRACT),
		},
		"methods": {
			"LobbyContract": _script_methods(LOBBY_CONTRACT, lobby_methods),
			"MatchSessionContract": _script_methods(MATCH_CONTRACT, match_methods),
		},
	}


func _script_signals(script: Script) -> Dictionary:
	var result: Dictionary = {}
	for raw: Variant in script.get_script_signal_list():
		var signal_info := _dictionary(raw)
		var name := str(signal_info.get("name", ""))
		if name.is_empty():
			continue
		result[name] = {"args": _argument_types(signal_info.get("args", []))}
	return result


func _script_methods(script: Script, names: Array) -> Dictionary:
	var methods: Dictionary = {}
	for raw: Variant in script.get_script_method_list():
		var method_info := _dictionary(raw)
		var name := str(method_info.get("name", ""))
		if name in names:
			methods[name] = {
				"args": _argument_types(method_info.get("args", [])),
				"default_args": method_info.get("default_args", []),
				"return_type": _type_name(
					int(_dictionary(method_info.get("return", {})).get("type", 0)), true
				),
			}
	for name: Variant in names:
		if not methods.has(str(name)):
			methods[str(name)] = {"found": false}
	return methods


func _argument_types(raw_args: Variant) -> Array:
	var result: Array = []
	if not raw_args is Array:
		return result
	for raw_arg: Variant in raw_args:
		var argument := _dictionary(raw_arg)
		result.append(
			{
				"name": str(argument.get("name", "")),
				"type": _type_name(int(argument.get("type", 0))),
			}
		)
	return result


## Map a Godot Variant.Type id to a readable GDScript type name. Type 0 means
## Variant in an argument position and void in a return position.
func _type_name(type_id: int, for_return: bool = false) -> String:
	if type_id == 0:
		return "void" if for_return else "Variant"
	return type_string(type_id)


func _check_contract_constants(catalog: Dictionary) -> void:
	var protocol: Dictionary = _dictionary(catalog.get("protocol"))
	var schema_version := int(protocol.get("schema_version", -1))
	_record(
		"constant:LobbyContract.SCHEMA_VERSION",
		int(LOBBY_CONTRACT.SCHEMA_VERSION),
		schema_version
	)
	_record(
		"constant:MatchSessionContract.SCHEMA_VERSION",
		int(MATCH_CONTRACT.SCHEMA_VERSION),
		schema_version
	)

	var transport: Dictionary = _dictionary(catalog.get("transport"))
	_record(
		"constant:LobbyContract.SYSTEM_AUTHOR",
		str(LOBBY_CONTRACT.SYSTEM_AUTHOR),
		str(transport.get("system_author", ""))
	)

	var enums: Dictionary = _dictionary(catalog.get("enums"))
	_record(
		"constant:LobbyContract.DIFFICULTY_SIDES",
		_ints(LOBBY_CONTRACT.DIFFICULTY_SIDES),
		_ints(enums.get("difficulty_sides", []))
	)

	var fields: Dictionary = _dictionary(catalog.get("fields"))
	_record(
		"constant:LobbyContract.SNAPSHOT_FIELDS",
		_sorted_strings(LOBBY_CONTRACT.SNAPSHOT_FIELDS),
		_sorted_strings(fields.get("lobby_snapshot", []))
	)
	_record(
		"constant:LobbyContract.CHAT_ENTRY_FIELDS",
		_sorted_strings(LOBBY_CONTRACT.CHAT_ENTRY_FIELDS),
		_sorted_strings(fields.get("chat_entry", []))
	)
	_record(
		"constant:MatchSessionContract.SNAPSHOT_FIELDS",
		_sorted_strings(MATCH_CONTRACT.SNAPSHOT_FIELDS),
		_sorted_strings(fields.get("match_snapshot", []))
	)
	_record(
		"constant:MatchSessionContract.SEAT_FIELDS",
		_sorted_strings(MATCH_CONTRACT.SEAT_FIELDS),
		_sorted_strings(fields.get("seat", []))
	)

	var network_paths: Dictionary = _dictionary(catalog.get("network_paths"))
	var constants: Dictionary = NETWORK_PATHS.new().get_script().get_script_constant_map()
	_record(
		"constant:NetworkPaths",
		_canonical_json(constants),
		_canonical_json(network_paths)
	)


func _check_rpc_hooks() -> void:
	var lobby: ProbeLobbyContract = ProbeLobbyContract.new()
	lobby.events.clear()
	lobby.request_join("A")
	_record_hook("request_join", lobby.events, ["join:0:A:-1"])
	lobby.events.clear()
	lobby.request_join("A", 3)
	_record_hook("request_join:explicit_version", lobby.events, ["join:0:A:3"])
	lobby.events.clear()
	lobby.request_lobby_ready(true, 7, 2)
	_record_hook("request_lobby_ready", lobby.events, ["ready:0:true:7:2"])
	lobby.events.clear()
	lobby.request_setting("difficulty", 8, 2)
	_record_hook("request_setting", lobby.events, ["setting:0:difficulty:8:2"])
	lobby.events.clear()
	lobby.request_finish_match(5)
	_record_hook("request_finish_match", lobby.events, ["finish:0:5"])
	lobby.events.clear()
	lobby.request_abort_match(6)
	_record_hook("request_abort_match", lobby.events, ["abort:0:6"])
	lobby.events.clear()
	lobby.request_chat("hi")
	_record_hook("request_chat", lobby.events, ["chat:0:hi"])
	lobby.events.clear()
	lobby.apply_lobby_snapshot({"revision": 7, "lobby_cycle": 4})
	_record_hook("apply_lobby_snapshot", lobby.events, ["snapshot:7:4"])
	lobby.events.clear()
	lobby.apply_chat([{"text": "one"}, {"text": "two"}])
	_record_hook("apply_chat", lobby.events, ["entries:2:one"])
	lobby.events.clear()
	lobby.reject_join("lobby_full", "full")
	_record_hook("reject_join", lobby.events, ["rejected:lobby_full:full"])
	lobby.free()

	var match_session: ProbeMatchContract = ProbeMatchContract.new()
	match_session.events.clear()
	match_session.submit_command({"kind": "stay", "request_id": 7})
	_record_hook("submit_command", match_session.events, ["submit:0:stay:7"])
	match_session.events.clear()
	match_session.apply_snapshot({"match_id": 5, "state_revision": 4})
	_record_hook("apply_snapshot", match_session.events, ["snapshot:5:4"])
	match_session.events.clear()
	match_session.end_match()
	_record_hook("end_match", match_session.events, ["end"])
	match_session.events.clear()
	match_session.command_result({"request_id": 2, "code": "accepted"})
	_record_hook("command_result", match_session.events, ["result:2:accepted"])
	match_session.free()


## Record one named comparison. Values are deep-copied so later probe calls
## cannot mutate an earlier check's actual/expected snapshot.
func _record(name: String, actual: Variant, expected: Variant) -> void:
	var ok: bool = actual == expected
	var check := {
		"name": name,
		"ok": ok,
		"actual": _copy_value(actual),
		"expected": _copy_value(expected),
	}
	if not ok:
		var message := "%s: %s does not match %s" % [name, str(actual), str(expected)]
		check["message"] = message
		_failures.append(message)
	_checks.append(check)


## Record a failure that has no comparable actual/expected pair, such as an
## unparseable catalog document.
func _record_failure(name: String, message: String) -> void:
	_checks.append({"name": name, "ok": false, "message": message})
	_failures.append(message)


func _record_hook(name: String, actual: Variant, expected: Variant) -> void:
	_record("rpc_hook:%s" % name, actual, expected)


func _copy_value(value: Variant) -> Variant:
	if value is Dictionary:
		var copied: Dictionary = {}
		for key: Variant in value:
			copied[key] = _copy_value(value[key])
		return copied
	if value is Array:
		var copied: Array = []
		for item: Variant in value:
			copied.append(_copy_value(item))
		return copied
	return value


func _finish() -> void:
	var passed: bool = _failures.is_empty()
	_write_report(passed)
	if not passed:
		for failure: String in _failures:
			push_error(failure)
		print("Standalone Godot contract check failed: %d error(s)" % _failures.size())
		quit(1)
		return
	print("Standalone Godot contract check passed")
	quit()


func _write_report(passed: bool) -> void:
	var path := OS.get_environment(REPORT_ENV)
	if path.is_empty():
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write contract check report: %s" % path)
		return
	var report := {
		"ok": passed,
		"checks": _checks,
		"failures": _failures,
		"observations": _observations,
	}
	file.store_string(JSON.stringify(report))
	file.close()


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
