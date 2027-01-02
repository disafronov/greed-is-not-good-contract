GODOT ?= godot
UV ?= uv
# Use the existing Python toolchain locally and in CI.
PYTHON ?= python3
# gdformat and gdlint are resolved from PATH, matching the CI image toolchain.
GDFORMAT ?= gdformat
# Only first-party GDScript; never traverse vendored upstream submodules.
GDSCRIPT_PATHS := contract runtime vendor.gd tests/godot/test_contract.gd $(wildcard tests/godot/unit/*.gd) tests/integration/consumer_smoke.gd tools/export_validation/list_pck_files.gd
PRE_COMMIT ?= pre-commit
PYTEST ?= $(PYTHON) -m pytest
# Optional Nano Coverage addon supplied by CI. When present, the Godot unit
# stage enables its GdUnit4 session hook and keeps the generated LCOV report.
COVERAGE_ADDON ?=
COVERAGE_REPORT_DIR ?= coverage-report

.PHONY: all check prepare test test-integration godot godot-unit python format format-check lint install

# Keep the full local check sequential even under parallel make.
all: check

check:
	$(MAKE) prepare
	$(MAKE) lint
	$(MAKE) test
	$(MAKE) test-integration

# Compatibility entry point for existing consumers and migration work.
godot:
	$(MAKE) godot-unit
	$(MAKE) test-integration

test:
	$(MAKE) godot-unit
	$(MAKE) python

# Provision the pinned Python environment before verification.
prepare:
	bash -o pipefail -c '$(UV) export --locked --no-emit-project --format requirements-txt | $(UV) pip install --system --break-system-packages --python "$(PYTHON)" -r -'

# Both stages use the same temporary consumer-project bootstrap.
godot-unit: TEST_STAGE = unit
test-integration: TEST_STAGE = integration
godot-unit test-integration:
	@set -eu; \
	project=$$(mktemp -d); \
	trap 'rm -rf "$$project"' EXIT; \
	mkdir -p "$$project/addons/common" "$$project/tests/unit"; \
	cp -a vendor.gd contract runtime vendor docs tools "$$project/addons/common/"; \
	cp tests/integration/consumer_smoke.gd tests/godot/test_contract.gd "$$project/tests/"; \
	cp tests/godot/unit/*.gd "$$project/tests/unit/"; \
	printf '%s\n' 'config_version=5' '' '[application]' \
		'config/features=PackedStringArray("GL Compatibility")' '' '[rendering]' \
		'renderer/rendering_method="gl_compatibility"' \
		'renderer/rendering_method.mobile="gl_compatibility"' > "$$project/project.godot"; \
	if [ "$(TEST_STAGE)" = unit ] && [ -n "$(COVERAGE_ADDON)" ]; then \
		cp -a "$(COVERAGE_ADDON)" "$$project/addons/nano_coverage_godot"; \
		printf '%s\n' '' '[gdunit4]' '' \
			'hooks/session_hooks=Dictionary[String, bool]({' \
			'"res://addons/nano_coverage_godot/integrations/gdunit_hook.gd": true' \
			'})' '' '[nano_coverage]' '' \
			'general/ignore_addons=false' \
			'general/ignore_paths=PackedStringArray("res://tests/**", "res://addons/common/vendor/**", "res://addons/gdUnit4/**", "res://addons/godot_mcp_toolkit/**", "res://addons/ForgeJSONGD/**", "res://addons/nano_coverage_godot/**")' \
			>> "$$project/project.godot"; \
	fi; \
	run_godot() { \
		phase="$$1"; shift; \
		printf '=== Godot: %s ===\n' "$$phase"; \
		log="$$project/$$phase.log"; \
		if ! "$(GODOT)" --headless --path "$$project" "$$@" > "$$log" 2>&1; then \
			cat "$$log" >&2; return 1; \
		fi; \
		cat "$$log"; \
		if grep -E 'SCRIPT ERROR:|Parse Error:|ERROR:' "$$log"; then \
			printf 'Godot reported diagnostics during %s\n' "$$phase" >&2; return 1; \
		fi; \
	}; \
	copy_coverage() { \
		if [ -n "$(COVERAGE_ADDON)" ] && [ -d "$$project/coverage-report" ]; then \
			rm -rf "$(COVERAGE_REPORT_DIR)"; \
			cp -a "$$project/coverage-report" "$(COVERAGE_REPORT_DIR)"; \
		fi; \
	}; \
	run_godot vendor --script res://addons/common/vendor.gd; \
	run_godot import --editor --import; \
	if [ "$(TEST_STAGE)" = integration ]; then \
		run_godot consumer-script-loading --script res://tests/consumer_smoke.gd; \
		exit 0; \
	fi; \
	run_godot contract-tests --script res://tests/test_contract.gd; \
	unit_status=0; \
	run_godot unit-tests -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd --ignoreHeadlessMode -c -a res://tests/unit/ || unit_status=$$?; \
	copy_coverage; \
	test "$$unit_status" -eq 0

format:
	$(GDFORMAT) $(GDSCRIPT_PATHS)

format-check:
	$(PRE_COMMIT) run gdformat --all-files

lint:
	$(PRE_COMMIT) run --all-files

# Protocol schema, catalog, vector and static GDScript verification.
python:
	$(PYTEST)

# Explicit Git hook installation; never part of prepare.
install:
	$(PRE_COMMIT) install
