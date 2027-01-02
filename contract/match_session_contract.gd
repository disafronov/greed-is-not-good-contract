class_name MatchSessionContract
extends Node

## Shared match session RPC declarations and public signals for the node at
## `Game/Network/MatchSession`. Both ends extend this script; the RPC methods
## keep their authority, reliability and signatures in one place and bind
## side-specific handlers through the virtual hooks below.

signal state_changed
signal chat_changed
signal command_resolved(result: Dictionary)
## Emitted when a received snapshot has an incompatible schema; state stays
## untouched so mixed versions are rejected explicitly before mutation.
signal snapshot_rejected(reason: String)
## Terminal outcome of one transmitted command request. `outcome` is
## `accepted`, `rejected`, or `unknown` (the result was never received).
signal command_outcome(request_id: int, outcome: StringName, result: Dictionary)

const NETWORK_PATHS := preload("network_paths.gd")
const SCHEMA_VERSION := 3

const SNAPSHOT_FIELDS: Array[String] = [
	"schema_version",
	"table",
	"match_id",
	"state_revision",
	"local_color",
	"control",
	"seats",
	"waiting",
]
const SEAT_FIELDS: Array[String] = ["peer_id", "color", "player_name"]

## Match requests (client -> server).

@rpc("any_peer", "call_remote", "reliable")
func submit_command(command: Variant) -> void:
	_handle_submit_command(_rpc_sender_id(), command)


## Match events (server -> client).

@rpc("authority", "call_remote", "reliable")
func apply_snapshot(snapshot: Dictionary) -> void:
	_handle_apply_snapshot(snapshot)


@rpc("authority", "call_remote", "reliable")
func end_match() -> void:
	_handle_end_match()


@rpc("authority", "call_remote", "reliable")
func command_result(result: Dictionary) -> void:
	_handle_command_result(result)


## Side-specific handler hooks. The default implementation ignores the event;
## client and server scripts override only the hooks they handle.


func _handle_submit_command(_peer_id: int, _command: Variant) -> void:
	pass


func _handle_apply_snapshot(_snapshot: Dictionary) -> void:
	pass


func _handle_end_match() -> void:
	pass


func _handle_command_result(_result: Dictionary) -> void:
	pass


## Authenticated transport sender of the current RPC, or 0 for a direct call.
func _rpc_sender_id() -> int:
	if not is_inside_tree() or multiplayer == null:
		return 0
	if not multiplayer.has_multiplayer_peer():
		return 0
	return multiplayer.get_remote_sender_id()
