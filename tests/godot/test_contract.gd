extends SceneTree

## Native Godot contract tests for the shipped GDScript bindings.
##
## The script verifies compilation, inheritance, class names, constants,
## signals, method signatures, native RPC configuration and hook dispatch
## against independent documented expectations. It does not read the catalog:
## the Python stage separately cross-verifies the catalog and schemas against
## the actual GDScript source.

const LOBBY_CONTRACT := preload("res://addons/common/contract/lobby_contract.gd")
const MATCH_CONTRACT := preload("res://addons/common/contract/match_session_contract.gd")
const NETWORK_PATHS := preload("res://addons/common/contract/network_paths.gd")

const LOBBY_SCRIPT_PATH := "res://addons/common/contract/lobby_contract.gd"
const MATCH_SCRIPT_PATH := "res://addons/common/contract/match_session_contract.gd"
const NETWORK_PATHS_SCRIPT_PATH := "res://addons/common/contract/network_paths.gd"

const EXPECTED_LOBBY_FIELDS := [
	"schema_version",
	"revision",
	"config_revision",
	"lobby_cycle",
	"player_ids",
	"ready_player_ids",
	"player_names",
	"match_config",
	"locked_options",
]
const EXPECTED_CHAT_ENTRY_FIELDS := ["sequence", "timestamp", "author", "text", "system", "color"]
const EXPECTED_MATCH_FIELDS := [
	"schema_version",
	"table",
	"match_id",
	"state_revision",
	"local_color",
	"control",
	"seats",
	"waiting",
]
const EXPECTED_SEAT_FIELDS := ["peer_id", "color", "player_name"]
const EXPECTED_DIFFICULTY_SIDES := [4, 6, 8, 10, 12, 20]
const EXPECTED_SYSTEM_AUTHOR := "\u0421\u0438\u0441\u0442\u0435\u043c\u0430"
const EXPECTED_NETWORK_PATHS := {
	"ROOT": "Game",
	"NETWORK": "Game/Network",
	"LOBBY": "Game/Network/Lobby",
	"MATCH_SESSION": "Game/Network/MatchSession",
	"NETWORK_RELATIVE": "Network",
	"LOBBY_RELATIVE": "Network/Lobby",
	"MATCH_SESSION_RELATIVE": "Network/MatchSession",
	"LOBBY_FROM_NETWORK": "Lobby",
	"MATCH_SESSION_FROM_NETWORK": "MatchSession",
	"LOBBY_SIBLING": "../Lobby",
	"MATCH_SESSION_SIBLING": "../MatchSession",
	"MATCH_SESSION_FROM_LOBBY": "../MatchSession",
	"LOBBY_FROM_MATCH_SESSION": "../Lobby",
}

var _failures: Array[String] = []
var _lobby_script: Script = load(LOBBY_SCRIPT_PATH)
var _match_script: Script = load(MATCH_SCRIPT_PATH)
var _paths_script: Script = load(NETWORK_PATHS_SCRIPT_PATH)


class ProbeLobbyContract:
	extends "res://addons/common/contract/lobby_contract.gd"

	var events: Array[String] = []

	func _handle_request_join(peer_id: int, player_name: String, protocol_version: int) -> void:
		events.append("join:%d:%s:%d" % [peer_id, player_name, protocol_version])

	func _handle_request_lobby_ready(
		peer_id: int, is_ready: bool, config_revision: int, lobby_cycle: int
	) -> void:
		events.append("ready:%d:%s:%d:%d" % [peer_id, is_ready, config_revision, lobby_cycle])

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
			(
				"snapshot:%s:%s"
				% [str(snapshot.get("revision", 0)), str(snapshot.get("lobby_cycle", 0))]
			)
		)

	func _handle_apply_chat(entries: Array) -> void:
		var first := ""
		if not entries.is_empty() and entries[0] is Dictionary:
			first = str(Dictionary(entries[0]).get("text", ""))
		events.append("entries:%d:%s" % [entries.size(), first])

	func _handle_reject_join(code: String, reason: String) -> void:
		events.append("rejected:%s:%s" % [code, reason])


class ProbeMatchContract:
	extends "res://addons/common/contract/match_session_contract.gd"

	var events: Array[String] = []

	func _handle_submit_command(peer_id: int, command: Variant) -> void:
		var kind := ""
		var request_id := 0
		if command is Dictionary:
			kind = str(Dictionary(command).get("kind", ""))
			request_id = int(Dictionary(command).get("request_id", 0))
		events.append("submit:%d:%s:%d" % [peer_id, kind, request_id])

	func _handle_apply_snapshot(snapshot: Dictionary) -> void:
		(
			events
			. append(
				(
					"snapshot:%s:%s"
					% [
						str(snapshot.get("match_id", 0)),
						str(snapshot.get("state_revision", 0)),
					]
				)
			)
		)

	func _handle_end_match() -> void:
		events.append("end")

	func _handle_command_result(result: Dictionary) -> void:
		events.append(
			"result:%s:%s" % [str(result.get("request_id", 0)), str(result.get("code", ""))]
		)


func _initialize() -> void:
	print("Contract: script loading, inheritance and global names")
	_check_script_loading_and_inheritance()
	_check_global_names()
	print("Contract: constants, signals and method signatures")
	_check_constants()
	_check_signals()
	_check_methods()
	print("Contract: RPC configuration and hook dispatch")
	_check_rpc_configuration()
	_check_hook_dispatch()
	_finish()


func _check_script_loading_and_inheritance() -> void:
	var lobby := _lobby_script
	var match_session := _match_script
	var paths := _paths_script
	_expect_true(lobby != null, "lobby contract compiles")
	_expect_true(match_session != null, "match session contract compiles")
	_expect_true(paths != null, "network paths compiles")
	if lobby == null or match_session == null or paths == null:
		return
	_expect_equal(str(lobby.get_instance_base_type()), "Node", "lobby extends Node")
	_expect_equal(str(match_session.get_instance_base_type()), "Node", "match session extends Node")
	_expect_equal(
		str(paths.get_instance_base_type()), "RefCounted", "network paths extends RefCounted"
	)
	_expect_true(lobby.get_base_script() == null, "lobby has no base script")
	_expect_true(match_session.get_base_script() == null, "match session has no base script")
	_expect_true(paths.get_base_script() == null, "network paths has no base script")

	var lobby_instance: Node = lobby.new()
	var match_instance: Node = match_session.new()
	_expect_true(lobby_instance is Node, "lobby instance is a Node")
	_expect_true(match_instance is Node, "match session instance is a Node")
	_expect_true(NETWORK_PATHS.new() is RefCounted, "network paths instance is RefCounted")
	lobby_instance.free()
	match_instance.free()

	var probe_lobby := ProbeLobbyContract.new()
	var probe_match := ProbeMatchContract.new()
	_expect_true(
		probe_lobby.get_script().get_base_script() == lobby,
		"probe lobby inherits the lobby contract"
	)
	_expect_true(
		probe_match.get_script().get_base_script() == match_session,
		"probe match inherits the match session contract"
	)
	probe_lobby.free()
	probe_match.free()


func _check_global_names() -> void:
	_expect_equal(str(_lobby_script.get_global_name()), "LobbyContract", "LobbyContract class_name")
	_expect_equal(
		str(_match_script.get_global_name()),
		"MatchSessionContract",
		"MatchSessionContract class_name"
	)
	_expect_equal(
		str(_paths_script.get_global_name()),
		"GameCommonNetworkPaths",
		"GameCommonNetworkPaths class_name"
	)


func _check_constants() -> void:
	_expect_equal(int(LOBBY_CONTRACT.SCHEMA_VERSION), 4, "LobbyContract.SCHEMA_VERSION")
	_expect_equal(int(MATCH_CONTRACT.SCHEMA_VERSION), 4, "MatchSessionContract.SCHEMA_VERSION")
	_expect_equal(
		str(LOBBY_CONTRACT.SYSTEM_AUTHOR), EXPECTED_SYSTEM_AUTHOR, "LobbyContract.SYSTEM_AUTHOR"
	)
	_expect_equal(
		_ints(LOBBY_CONTRACT.DIFFICULTY_SIDES),
		EXPECTED_DIFFICULTY_SIDES,
		"LobbyContract.DIFFICULTY_SIDES"
	)
	_expect_sorted_strings(
		LOBBY_CONTRACT.SNAPSHOT_FIELDS, EXPECTED_LOBBY_FIELDS, "LobbyContract.SNAPSHOT_FIELDS"
	)
	_expect_sorted_strings(
		LOBBY_CONTRACT.CHAT_ENTRY_FIELDS,
		EXPECTED_CHAT_ENTRY_FIELDS,
		"LobbyContract.CHAT_ENTRY_FIELDS"
	)
	_expect_sorted_strings(
		MATCH_CONTRACT.SNAPSHOT_FIELDS,
		EXPECTED_MATCH_FIELDS,
		"MatchSessionContract.SNAPSHOT_FIELDS"
	)
	_expect_sorted_strings(
		MATCH_CONTRACT.SEAT_FIELDS, EXPECTED_SEAT_FIELDS, "MatchSessionContract.SEAT_FIELDS"
	)
	_expect_equal(
		_string_map(_lobby_script.get_script_constant_map()).keys().size(),
		6,
		"LobbyContract constant count"
	)
	_expect_true(
		_lobby_script.get_script_constant_map().has(&"NETWORK_PATHS"),
		"LobbyContract.NETWORK_PATHS present"
	)
	_expect_true(
		_match_script.get_script_constant_map().has(&"NETWORK_PATHS"),
		"MatchSessionContract.NETWORK_PATHS present"
	)
	_expect_equal(
		_string_map(_paths_script.get_script_constant_map()),
		EXPECTED_NETWORK_PATHS,
		"NetworkPaths constants"
	)


func _check_signals() -> void:
	_expect_equal(
		_signals(_lobby_script),
		{
			"state_changed": [],
			"chat_changed": [],
			"rejected": [{"name": "reason", "type": "String"}],
		},
		"LobbyContract signals"
	)
	_expect_equal(
		_signals(_match_script),
		{
			"state_changed": [],
			"chat_changed": [],
			"command_resolved": [{"name": "result", "type": "Dictionary"}],
			"snapshot_rejected": [{"name": "reason", "type": "String"}],
			"command_outcome":
			[
				{"name": "request_id", "type": "int"},
				{"name": "outcome", "type": "StringName"},
				{"name": "result", "type": "Dictionary"},
			],
		},
		"MatchSessionContract signals"
	)


func _check_methods() -> void:
	_expect_equal(
		_methods(_lobby_script),
		{
			"request_join":
			_signature([["player_name", "String"], ["protocol_version", "int"]], [-1], "void"),
			"request_lobby_ready":
			_signature(
				[
					["is_ready", "bool"],
					["config_revision", "int"],
					["lobby_cycle", "int"],
				],
				[],
				"void"
			),
			"request_setting":
			_signature(
				[
					["option", "String"],
					["value", "Variant"],
					["lobby_cycle", "int"],
				],
				[],
				"void"
			),
			"request_finish_match": _signature([["match_id", "int"]], [], "void"),
			"request_abort_match": _signature([["match_id", "int"]], [], "void"),
			"request_chat": _signature([["text", "String"]], [], "void"),
			"apply_lobby_snapshot": _signature([["snapshot", "Dictionary"]], [], "void"),
			"apply_chat": _signature([["entries", "Array"]], [], "void"),
			"reject_join": _signature([["code", "String"], ["reason", "String"]], [], "void"),
			"_handle_request_join":
			_signature(
				[
					["_peer_id", "int"],
					["_player_name", "String"],
					["_protocol_version", "int"],
				],
				[],
				"void"
			),
			"_handle_request_lobby_ready":
			_signature(
				[
					["_peer_id", "int"],
					["_is_ready", "bool"],
					["_config_revision", "int"],
					["_lobby_cycle", "int"],
				],
				[],
				"void"
			),
			"_handle_request_setting":
			_signature(
				[
					["_peer_id", "int"],
					["_option", "String"],
					["_value", "Variant"],
					["_lobby_cycle", "int"],
				],
				[],
				"void"
			),
			"_handle_request_finish_match":
			_signature([["_peer_id", "int"], ["_match_id", "int"]], [], "void"),
			"_handle_request_abort_match":
			_signature([["_peer_id", "int"], ["_match_id", "int"]], [], "void"),
			"_handle_request_chat":
			_signature([["_peer_id", "int"], ["_text", "String"]], [], "void"),
			"_handle_apply_lobby_snapshot": _signature([["_snapshot", "Dictionary"]], [], "void"),
			"_handle_apply_chat": _signature([["_entries", "Array"]], [], "void"),
			"_handle_reject_join":
			_signature([["_code", "String"], ["_reason", "String"]], [], "void"),
			"_rpc_sender_id": _signature([], [], "int"),
		},
		"LobbyContract methods"
	)
	_expect_equal(
		_methods(_match_script),
		{
			"submit_command": _signature([["command", "Variant"]], [], "void"),
			"apply_snapshot": _signature([["snapshot", "Dictionary"]], [], "void"),
			"end_match": _signature([], [], "void"),
			"command_result": _signature([["result", "Dictionary"]], [], "void"),
			"_handle_submit_command":
			_signature([["_peer_id", "int"], ["_command", "Variant"]], [], "void"),
			"_handle_apply_snapshot": _signature([["_snapshot", "Dictionary"]], [], "void"),
			"_handle_end_match": _signature([], [], "void"),
			"_handle_command_result": _signature([["_result", "Dictionary"]], [], "void"),
			"_rpc_sender_id": _signature([], [], "int"),
		},
		"MatchSessionContract methods"
	)


func _check_rpc_configuration() -> void:
	_expect_equal(
		_rpc_config(_lobby_script),
		{
			"request_join": _rpc("any_peer"),
			"request_lobby_ready": _rpc("any_peer"),
			"request_setting": _rpc("any_peer"),
			"request_finish_match": _rpc("any_peer"),
			"request_abort_match": _rpc("any_peer"),
			"request_chat": _rpc("any_peer"),
			"apply_lobby_snapshot": _rpc("authority"),
			"apply_chat": _rpc("authority"),
			"reject_join": _rpc("authority"),
		},
		"LobbyContract RPC configuration"
	)
	_expect_equal(
		_rpc_config(_match_script),
		{
			"submit_command": _rpc("any_peer"),
			"apply_snapshot": _rpc("authority"),
			"end_match": _rpc("authority"),
			"command_result": _rpc("authority"),
		},
		"MatchSessionContract RPC configuration"
	)
	_expect_equal(_rpc_config(_paths_script), {}, "NetworkPaths RPC configuration")


func _check_hook_dispatch() -> void:
	var lobby := ProbeLobbyContract.new()
	lobby.request_join("A")
	lobby.request_join("B", 4)
	lobby.request_lobby_ready(true, 7, 2)
	lobby.request_setting("difficulty", 8, 2)
	lobby.request_finish_match(5)
	lobby.request_abort_match(6)
	lobby.request_chat("hi")
	lobby.apply_lobby_snapshot({"revision": 7, "lobby_cycle": 4})
	lobby.apply_chat([{"text": "one"}, {"text": "two"}])
	lobby.reject_join("lobby_full", "full")
	_expect_equal(
		lobby.events,
		[
			"join:0:A:-1",
			"join:0:B:4",
			"ready:0:true:7:2",
			"setting:0:difficulty:8:2",
			"finish:0:5",
			"abort:0:6",
			"chat:0:hi",
			"snapshot:7:4",
			"entries:2:one",
			"rejected:lobby_full:full",
		],
		"LobbyContract RPC hook dispatch"
	)
	_expect_equal(lobby._rpc_sender_id(), 0, "LobbyContract sender id without peer")
	lobby.free()

	var match_session := ProbeMatchContract.new()
	match_session.submit_command({"kind": "stay", "request_id": 7})
	match_session.apply_snapshot({"match_id": 5, "state_revision": 4})
	match_session.end_match()
	match_session.command_result({"request_id": 2, "code": "accepted"})
	_expect_equal(
		match_session.events,
		["submit:0:stay:7", "snapshot:5:4", "end", "result:2:accepted"],
		"MatchSessionContract RPC hook dispatch"
	)
	_expect_equal(match_session._rpc_sender_id(), 0, "MatchSessionContract sender id without peer")
	match_session.free()


func _rpc(mode: String) -> Dictionary:
	return {
		"rpc_mode":
		(
			MultiplayerAPI.RPC_MODE_ANY_PEER
			if mode == "any_peer"
			else MultiplayerAPI.RPC_MODE_AUTHORITY
		),
		"call_local": false,
		"transfer_mode": MultiplayerPeer.TRANSFER_MODE_RELIABLE,
		"channel": 0,
	}


func _rpc_config(script: Script) -> Dictionary:
	var result := {}
	var config: Variant = script.get_rpc_config()
	if not config is Dictionary:
		return result
	for method: Variant in Dictionary(config):
		var entry := _dictionary(Dictionary(config)[method])
		result[str(method)] = {
			"rpc_mode": int(entry.get("rpc_mode", MultiplayerAPI.RPC_MODE_AUTHORITY)),
			"call_local": bool(entry.get("call_local", false)),
			"transfer_mode":
			int(entry.get("transfer_mode", MultiplayerPeer.TRANSFER_MODE_RELIABLE)),
			"channel": int(entry.get("channel", 0)),
		}
	return result


func _signature(arguments: Array, default_args: Array, return_type: String) -> Dictionary:
	var normalized: Array = []
	for argument: Variant in arguments:
		var pair: Array = argument
		normalized.append({"name": str(pair[0]), "type": str(pair[1])})
	return {
		"args": normalized,
		"default_args": default_args,
		"return": return_type,
	}


func _methods(script: Script) -> Dictionary:
	var methods := {}
	for raw: Variant in script.get_script_method_list():
		var info := _dictionary(raw)
		var name := str(info.get("name", ""))
		if name.is_empty():
			continue
		methods[name] = {
			"args": _argument_types(info.get("args", [])),
			"default_args": info.get("default_args", []),
			"return": _type_name(int(_dictionary(info.get("return", {})).get("type", 0)), true),
		}
	return methods


func _signals(script: Script) -> Dictionary:
	var signals := {}
	for raw: Variant in script.get_script_signal_list():
		var info := _dictionary(raw)
		var name := str(info.get("name", ""))
		if name.is_empty():
			continue
		signals[name] = _argument_types(info.get("args", []))
	return signals


func _argument_types(raw_args: Variant) -> Array:
	var result: Array = []
	if not raw_args is Array:
		return result
	for raw_arg: Variant in raw_args:
		var argument := _dictionary(raw_arg)
		(
			result
			. append(
				{
					"name": str(argument.get("name", "")),
					"type": _type_name(int(argument.get("type", 0))),
				}
			)
		)
	return result


func _type_name(type_id: int, for_return: bool = false) -> String:
	if type_id == 0:
		return "void" if for_return else "Variant"
	return type_string(type_id)


func _string_map(raw: Variant) -> Dictionary:
	var result := {}
	if not raw is Dictionary:
		return result
	for key: Variant in Dictionary(raw):
		var value: Variant = Dictionary(raw)[key]
		if value is Script:
			result[str(key)] = (value as Script).resource_path
		else:
			result[str(key)] = value
	return result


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


func _expect_sorted_strings(actual: Variant, expected: Array, label: String) -> void:
	_expect_equal(_sorted_strings(actual), _sorted_strings(expected), label)


func _expect_equal(actual: Variant, expected: Variant, label: String) -> void:
	if actual != expected:
		_failures.append("%s: expected %s, got %s" % [label, str(expected), str(actual)])


func _expect_true(condition: bool, label: String) -> void:
	if not condition:
		_failures.append("%s: condition is false" % label)


func _dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _finish() -> void:
	if not _failures.is_empty():
		for failure: String in _failures:
			push_error(failure)
		print("Godot contract tests failed: %d error(s)" % _failures.size())
		quit(1)
		return
	print("Godot contract tests passed")
	quit()
