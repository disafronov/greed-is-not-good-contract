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
run_godot() {
  local phase="$1"
  shift
  echo "=== Godot: $phase ==="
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
run_godot vendor "${GODOT:-godot}" --headless --path "$project" --script res://addons/common/vendor.gd
run_godot import "${GODOT:-godot}" --headless --path "$project" --editor --import

run_godot contract-tests "${GODOT:-godot}" --headless --path "$project" --script res://tests/test_contract.gd
run_godot consumer-script-loading "${GODOT:-godot}" --headless --path "$project" --script res://tests/consumer_smoke.gd
