class_name LobbyContract
extends Node

## Shared lobby RPC declarations and public signals for the node at
## `Game/Network/Lobby`. Both the client and the dedicated server extend this
## script; the RPC methods keep their authority, reliability and signatures in
## one place and bind side-specific handlers through the virtual hooks below.

signal state_changed
signal chat_changed
signal rejected(reason: String)

const NETWORK_PATHS := preload("network_paths.gd")
## Protocol/snapshot schema. Standalone data from an older incompatible
## ruleset/protocol is rejected explicitly before state mutation (SR-GEN-6).
const SCHEMA_VERSION := 3
## Difficulty die sizes the lobby contract exposes (SR-GEN-3).
const DIFFICULTY_SIDES: Array[int] = [4, 6, 8, 10, 12, 20]

const SNAPSHOT_FIELDS: Array[String] = [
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
const CHAT_ENTRY_FIELDS: Array[String] = [
	"sequence", "timestamp", "author", "text", "system", "color"
]
## Reserved author stored on every server-owned system notice. This is a
## protocol marker and is never localized; the UI resolves its display label
## through `l10n_016_system`.
const SYSTEM_AUTHOR := "Система"

## Lobby requests (client -> server).

@rpc("any_peer", "call_remote", "reliable")
func request_join(player_name: String, protocol_version: int = -1) -> void:
	_handle_request_join(_rpc_sender_id(), player_name, protocol_version)


@rpc("any_peer", "call_remote", "reliable")
func request_lobby_ready(is_ready: bool, config_revision: int, lobby_cycle: int) -> void:
	_handle_request_lobby_ready(_rpc_sender_id(), is_ready, config_revision, lobby_cycle)


@rpc("any_peer", "call_remote", "reliable")
func request_setting(option: String, value: Variant, lobby_cycle: int) -> void:
	_handle_request_setting(_rpc_sender_id(), option, value, lobby_cycle)


@rpc("any_peer", "call_remote", "reliable")
func request_finish_match(match_id: int) -> void:
	_handle_request_finish_match(_rpc_sender_id(), match_id)


@rpc("any_peer", "call_remote", "reliable")
func request_abort_match(match_id: int) -> void:
	_handle_request_abort_match(_rpc_sender_id(), match_id)


@rpc("any_peer", "call_remote", "reliable")
func request_chat(text: String) -> void:
	_handle_request_chat(_rpc_sender_id(), text)


## Lobby events (server -> client).

@rpc("authority", "call_remote", "reliable")
func apply_lobby_snapshot(snapshot: Dictionary) -> void:
	_handle_apply_lobby_snapshot(snapshot)


@rpc("authority", "call_remote", "reliable")
func apply_chat(entries: Array) -> void:
	_handle_apply_chat(entries)


@rpc("authority", "call_remote", "reliable")
func reject_join(code: String, reason: String) -> void:
	_handle_reject_join(code, reason)


## Side-specific handler hooks. The default implementation ignores the event;
## client and server scripts override only the hooks they handle.


func _handle_request_join(_peer_id: int, _player_name: String, _protocol_version: int) -> void:
	pass


func _handle_request_lobby_ready(
	_peer_id: int, _is_ready: bool, _config_revision: int, _lobby_cycle: int
) -> void:
	pass


func _handle_request_setting(
	_peer_id: int, _option: String, _value: Variant, _lobby_cycle: int
) -> void:
	pass


func _handle_request_finish_match(_peer_id: int, _match_id: int) -> void:
	pass


func _handle_request_abort_match(_peer_id: int, _match_id: int) -> void:
	pass


func _handle_request_chat(_peer_id: int, _text: String) -> void:
	pass


func _handle_apply_lobby_snapshot(_snapshot: Dictionary) -> void:
	pass


func _handle_apply_chat(_entries: Array) -> void:
	pass


func _handle_reject_join(_code: String, _reason: String) -> void:
	pass


## Authenticated transport sender of the current RPC, or 0 for a direct call.
func _rpc_sender_id() -> int:
	if not is_inside_tree() or multiplayer == null:
		return 0
	if not multiplayer.has_multiplayer_peer():
		return 0
	return multiplayer.get_remote_sender_id()
