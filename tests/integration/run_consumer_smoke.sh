#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
project="$(mktemp -d)"
trap 'rm -rf "$project"' EXIT
mkdir -p "$project/addons"
mkdir -p "$project/addons/common"
cp -a "$repo"/{vendor.gd,contract,runtime,vendor} "$project/addons/common/"
cat > "$project/project.godot" <<'EOF'
config_version=5

[application]
config/features=PackedStringArray("GL Compatibility")

[rendering]
renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"

EOF
mkdir -p "$project/tests"
cp "$repo/tests/integration/consumer_smoke.gd" "$repo/tests/godot/test_contract.gd" "$project/tests/"

# Synchronize vendor links before importing the project.
run_editor() {
  local phase="$1"
  shift
  local log="$project/$phase.log"
  if ! "$@" >"$log" 2>&1; then
    cat "$log" >&2
    return 1
  fi
  cat "$log"
  if grep -E 'SCRIPT ERROR:|Parse Error:|ERROR:' "$log"; then
    echo "Godot reported diagnostics during $phase" >&2
    return 1
  fi
}
run_editor bootstrap "${GODOT:-godot}" --headless --path "$project" --script res://addons/common/vendor.gd
run_editor import "${GODOT:-godot}" --headless --path "$project" --editor --import
for addon in ForgeJSONGD gdUnit4 godot_mcp_toolkit; do
  test -L "$project/addons/$addon" || { echo "Missing addon link: $addon" >&2; exit 1; }
done

run_editor contract-tests "${GODOT:-godot}" --headless --path "$project" --script res://tests/test_contract.gd
run_editor consumer-tests "${GODOT:-godot}" --headless --path "$project" --script res://tests/consumer_smoke.gd
