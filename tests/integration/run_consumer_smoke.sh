#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
project="$(mktemp -d)"
trap 'rm -rf "$project"' EXIT
mkdir -p "$project/addons"
ln -s "$repo" "$project/addons/common"
cat > "$project/project.godot" <<'EOF'
config_version=5

[editor_plugins]
enabled=PackedStringArray("res://addons/common/plugin.cfg")
EOF
mkdir -p "$project/tests"
cp "$repo/tests/integration/consumer_smoke.gd" "$project/tests/consumer_smoke.gd"

# First editor launch bootstraps links, second imports with all dependencies.
godot --headless --path "$project" --editor --quit
for addon in ForgeJSONGD gdUnit4 godot_mcp_toolkit; do
  test -L "$project/addons/$addon" || { echo "Missing addon link: $addon" >&2; exit 1; }
done
godot --headless --path "$project" --editor --import
godot --headless --path "$project" --script res://tests/consumer_smoke.gd
