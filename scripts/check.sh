#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
"${PYTHON:-python3}" "$root/scripts/check_protocol_contract.py"
"${PYTHON:-python3}" "$root/scripts/check_binding.py"

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
addon="$scratch/addons/contract"
mkdir -p "$addon" "$scratch/userdata"
cp -R "$root/godot" "$addon/"
cp -R "$root/docs" "$addon/"
cp "$root/scripts/check_contract.gd" "$scratch/check.gd"
cat > "$scratch/project.godot" <<'PROJECT'
config_version=5
[application]
config/name="Greed contract check"
PROJECT
export XDG_DATA_HOME="$scratch/userdata"
export XDG_CONFIG_HOME="$scratch/userdata"
"${GODOT:-godot}" --headless --path "$scratch" --script res://check.gd
