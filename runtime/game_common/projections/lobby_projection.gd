class_name LobbyProjection
extends RefCounted

## Public lobby snapshot projection and wire codec. The client stores only this
## published photograph; the server owns roster mutations, identity tokens,
## setting validation and readiness rules in its own state class. No field
## identifies an owner, host or administrator.

const LOBBY_CONTRACT := preload("res://addons/contract/godot/lobby_contract.gd")
const MATCH_SETTINGS := preload("res://addons/contract/runtime/game_common/projections/match_settings_projection.gd")
const PROTOCOL_VALIDATOR := preload("res://addons/contract/runtime/game_common/network/protocol_validator.gd")
const MAX_PLAYERS := 4
const MIN_PLAYERS := 4
## Longest chat message the session accepts. The server truncates
## authoritatively, the client pre-truncates and the chat input caps typing at
## the same value. The journal holds a bounded number of such messages, so the
## full journal rebroadcast stays small.
const CHAT_MAX_CHARS := 500
## Longest player display name carried by one snapshot entry.
const PLAYER_NAME_MAX_CHARS := 24
## Difficulty values the lobby contract exposes (the engine's wider test range
## is intentionally not reachable over the network).
const LOBBY_DIFFICULTY_SIDES := LOBBY_CONTRACT.DIFFICULTY_SIDES
## Public setting option identifiers accepted by the lobby contract.
const SETTING_OPTIONS: Array[StringName] = [
	&"difficulty",
	&"fragile_t",
	&"level_threat_counts",
]

## Bumped by every change of the lobby photograph (roster, readiness, config).
var revision := 0
## Bumped only by an actual configuration change. A readiness confirmation is
## valid only when it names this revision.
var config_revision := 0
## Bumped when a new preparation cycle begins (a match starts or the players
## return to the lobby). A late readiness from the previous cycle is rejected
## even when the configuration revision is unchanged.
var lobby_cycle := 0
var player_ids: Array[int] = []
var ready_player_ids: Array[int] = []
var player_names: Dictionary[int, String] = {}
var match_config := MATCH_SETTINGS.new()
## Options the server holds at a fixed value. Presentation gating reads this
## list; the server validates every setting independently.
var locked_options: Array[StringName] = []


## Resets the local projection to the empty initial lobby photograph. Only the
## server may rename or seat players; this helper discards stale presentation
## state on a new connection or session boundary.
func reset() -> void:
	revision = 1
	config_revision = 1
	lobby_cycle = 1
	player_ids.clear()
	ready_player_ids.clear()
	player_names.clear()
	locked_options.clear()
	match_config = MATCH_SETTINGS.new()


func is_option_locked(option: StringName) -> bool:
	return locked_options.has(option)


## Presentation gating derived from the published option contract and locked
## list. Never used for authorization.
func option_editable(option: StringName) -> bool:
	if is_option_locked(option):
		return false
	return SETTING_OPTIONS.has(option)


## Stored display name for one seated peer, or an empty string when absent.
func player_name(peer_id: int) -> String:
	return str(player_names.get(peer_id, ""))


## Trims and truncates one display name without inventing localized text.
static func normalize_display_name(value: String) -> String:
	return value.strip_edges().left(PLAYER_NAME_MAX_CHARS)


func to_snapshot() -> Dictionary:
	return {
		"schema_version": LOBBY_CONTRACT.SCHEMA_VERSION,
		"revision": revision,
		"config_revision": config_revision,
		"lobby_cycle": lobby_cycle,
		"player_ids": player_ids.duplicate(),
		"ready_player_ids": ready_player_ids.duplicate(),
		"player_names": player_names.duplicate(),
		"match_config": match_config.to_snapshot().duplicate(true),
		"locked_options":
		locked_options.map(func(option: StringName) -> String: return str(option)),
	}


static func validate_snapshot(snapshot: Dictionary) -> String:
	return PROTOCOL_VALIDATOR.validate_lobby_snapshot(snapshot)


## Applies one authoritative snapshot. A malformed or incompatible snapshot is
## rejected before any local state changes; a conforming snapshot is applied
## exactly as published without coercion, truncation, normalization or
## filtering.
func apply_snapshot(snapshot: Dictionary) -> bool:
	if not validate_snapshot(snapshot).is_empty():
		return false
	var projection: Variant = MATCH_SETTINGS.from_snapshot(
		Dictionary(snapshot.get("match_config", {}))
	)
	if projection == null:
		return false
	revision = int(snapshot.get("revision", 0))
	config_revision = int(snapshot.get("config_revision", 0))
	lobby_cycle = int(snapshot.get("lobby_cycle", 0))
	player_ids.clear()
	for peer_id: Variant in snapshot.get("player_ids", []):
		player_ids.append(int(peer_id))
	ready_player_ids.clear()
	for peer_id: Variant in snapshot.get("ready_player_ids", []):
		ready_player_ids.append(int(peer_id))
	player_names.clear()
	var snapshot_names: Dictionary = snapshot.get("player_names", {})
	for peer_id in player_ids:
		player_names[peer_id] = str(snapshot_names[peer_id])
	match_config = projection
	locked_options.clear()
	for option: Variant in snapshot.get("locked_options", []):
		locked_options.append(StringName(str(option)))
	return true


static func _is_integral(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		return is_equal_approx(float(value), roundf(float(value)))
	return false
