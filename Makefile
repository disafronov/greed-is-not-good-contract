GODOT ?= godot
UV ?= uv
UV_RUN ?= $(UV) run --no-sync
# gdformat and gdlint are resolved from PATH, matching the CI image toolchain.
GDLINT ?= gdlint
GDFORMAT ?= gdformat
# Only first-party GDScript; never traverse vendored upstream submodules.
GDSCRIPT_PATHS := contract runtime plugin.gd vendor_sync.gd sync.gd tests/godot/test_contract.gd tests/integration/consumer_smoke.gd tools/export_validation/list_pck_files.gd
PRE_COMMIT ?= $(UV_RUN) pre-commit
PYTEST ?= $(UV_RUN) pytest

.PHONY: all prepare godot python format format-check lint install

# The three stages run sequentially even under parallel make.
all:
	$(MAKE) godot
	$(MAKE) prepare
	$(MAKE) python

# Provision the pinned Python environment before the Python stage.
prepare:
	$(UV) sync --locked

# gdformat, gdlint, native Godot tests and consumer integration.
godot:
	$(MAKE) format-check
	$(MAKE) lint
	$(GODOT) --headless --path tests/godot --script res://test_contract.gd
	GODOT="$(GODOT)" bash tests/integration/run_consumer_smoke.sh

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
