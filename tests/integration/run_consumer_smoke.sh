#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
project="$(mktemp -d)"
trap 'rm -rf "$project"' EXIT
mkdir -p "$project/addons"
mkdir -p "$project/addons/common"
cp -a "$repo"/{plugin.gd,plugin.cfg,vendor_sync.gd,sync.gd,contract,runtime,vendor} "$project/addons/common/"
cat > "$project/project.godot" <<'EOF'
config_version=5

[application]
config/features=PackedStringArray("GL Compatibility")

[rendering]
renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"

[editor_plugins]
enabled=PackedStringArray("res://addons/common/plugin.cfg")
EOF
mkdir -p "$project/tests"
cp "$repo/tests/integration/consumer_smoke.gd" "$project/tests/consumer_smoke.gd"

# Godot does not enable a newly discovered editor plugin automatically.
# Bootstrap without the editor, then import with all vendor links present.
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
run_editor bootstrap "${GODOT:-godot}" --headless --path "$project" --script res://addons/common/sync.gd
for addon in ForgeJSONGD gdUnit4 godot_mcp_toolkit; do
  test -L "$project/addons/$addon" || { echo "Missing addon link: $addon" >&2; exit 1; }
done
run_editor import "${GODOT:-godot}" --headless --path "$project" --editor --import

# Validate actual editor plugin activation, not merely class indexing.
python3 - "$project/project.godot" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
content = path.read_text()
old = 'enabled=PackedStringArray("res://addons/common/plugin.cfg")'
new = ('enabled=PackedStringArray("res://addons/common/plugin.cfg", '
       '"res://addons/gdUnit4/plugin.cfg", '
       '"res://addons/godot_mcp_toolkit/plugin.cfg")')
if content.count(old) != 1:
    raise SystemExit("Unexpected consumer editor plugin configuration")
path.write_text(content.replace(old, new))
PY
run_editor vendor-plugins xvfb-run -a "${GODOT:-godot}" --rendering-method gl_compatibility --audio-driver Dummy --path "$project" --editor --quit
grep -F 'Godot MCP Toolkit v' "$project/vendor-plugins.log"
# Require successful UI initialization, not the headless bypass.
grep -F 'Loading GdUnit4 Plugin success' "$project/vendor-plugins.log"
"${GODOT:-godot}" --headless --path "$project" --script res://tests/consumer_smoke.gd
