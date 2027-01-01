#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
"${PYTHON:-python3}" "$root/scripts/check_protocol_contract.py"
"${PYTHON:-python3}" "$root/scripts/check_binding.py"

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
addon="$scratch/addons/greed_contract"
mkdir -p "$addon" "$scratch/userdata"
cp -R "$root/godot" "$addon/"
cat > "$scratch/project.godot" <<'PROJECT'
config_version=5
[application]
config/name="Greed contract check"
PROJECT
cat > "$scratch/check.gd" <<'GDSCRIPT'
extends SceneTree

const LOBBY := preload("res://addons/greed_contract/godot/lobby_contract.gd")
const MATCH := preload("res://addons/greed_contract/godot/match_session_contract.gd")
const PATHS := preload("res://addons/greed_contract/godot/network_paths.gd")

func _initialize() -> void:
	var lobby := LOBBY.new()
	var match_session := MATCH.new()
	lobby.free()
	match_session.free()
	if LOBBY.SCHEMA_VERSION != MATCH.SCHEMA_VERSION or PATHS.LOBBY == PATHS.MATCH_SESSION:
		quit(1)
		return
	print("Standalone Godot binding check passed")
	quit()
GDSCRIPT
export XDG_DATA_HOME="$scratch/userdata"
export XDG_CONFIG_HOME="$scratch/userdata"
"${GODOT:-godot}" --headless --path "$scratch" --script res://check.gd
