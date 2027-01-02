GODOT ?= godot
UV ?= uv
# Use the existing Python toolchain locally and in CI.
PYTHON ?= python3
# gdformat and gdlint are resolved from PATH, matching the CI image toolchain.
GDLINT ?= gdlint
GDFORMAT ?= gdformat
# Only first-party GDScript; never traverse vendored upstream submodules.
GDSCRIPT_PATHS := contract runtime vendor.gd tests/godot/test_contract.gd tests/integration/consumer_smoke.gd tools/export_validation/list_pck_files.gd
PRE_COMMIT ?= $(PYTHON) -m pre_commit
PYTEST ?= $(PYTHON) -m pytest

.PHONY: all prepare godot python format format-check lint install

# The three stages run sequentially even under parallel make.
all:
	$(MAKE) godot
	$(MAKE) prepare
	$(MAKE) python

# Provision the pinned Python environment before the Python stage.
prepare:
	bash -o pipefail -c '$(UV) export --locked --no-emit-project --format requirements-txt | $(UV) pip install --system --break-system-packages --python "$(PYTHON)" -r -'

# gdformat, gdlint, native Godot tests and consumer integration.
godot:
	$(MAKE) format-check
	$(MAKE) lint
	@set -eu; \
	project=$$(mktemp -d); \
	trap 'rm -rf "$$project"' EXIT; \
	mkdir -p "$$project/addons/common" "$$project/tests"; \
	cp -a vendor.gd contract runtime vendor "$$project/addons/common/"; \
	cp tests/integration/consumer_smoke.gd tests/godot/test_contract.gd "$$project/tests/"; \
	printf '%s\n' 'config_version=5' '' '[application]' \
		'config/features=PackedStringArray("GL Compatibility")' '' '[rendering]' \
		'renderer/rendering_method="gl_compatibility"' \
		'renderer/rendering_method.mobile="gl_compatibility"' > "$$project/project.godot"; \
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
	run_godot vendor --script res://addons/common/vendor.gd; \
	run_godot import --editor --import; \
	run_godot contract-tests --script res://tests/test_contract.gd; \
	run_godot consumer-script-loading --script res://tests/consumer_smoke.gd

format:
	$(GDFORMAT) $(GDSCRIPT_PATHS)

format-check:
	$(GDFORMAT) --check $(GDSCRIPT_PATHS)

lint:
	$(GDLINT) $(GDSCRIPT_PATHS)

# Protocol schema, catalog, vector and static GDScript verification.
python:
	SKIP=gdformat,gdlint $(PRE_COMMIT) run --all-files
	$(PYTEST)

# Explicit Git hook installation; never part of prepare.
install:
	$(PRE_COMMIT) install
