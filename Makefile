GODOT ?= godot
UV ?= uv
UV_RUN ?= $(UV) run --no-sync
# Use the Python interpreter of the preinstalled Godot toolchain on PATH.
TOOLCHAIN_PYTHON ?= python3
TOOLCHAIN_SITE = $(shell $(TOOLCHAIN_PYTHON) -c 'import site; print(":".join(site.getsitepackages()))')
TOOLCHAIN_ENV = PYTHONPATH="$(TOOLCHAIN_SITE)${PYTHONPATH:+:$PYTHONPATH}"
# gdformat and gdlint are resolved from PATH, matching the CI image toolchain.
GDLINT ?= gdlint
GDFORMAT ?= gdformat
# Only first-party GDScript; never traverse vendored upstream submodules.
GDSCRIPT_PATHS := contract runtime vendor.gd tests/godot/test_contract.gd tests/integration/consumer_smoke.gd tools/export_validation/list_pck_files.gd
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
	$(TOOLCHAIN_PYTHON) -c 'import gdtoolkit, lark, yaml, colorama'
	$(UV) sync --locked --python "$($(TOOLCHAIN_PYTHON) -c 'import sys; print(sys.executable)')" --no-install-package pyyaml --no-install-package colorama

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
	$(TOOLCHAIN_ENV) SKIP=gdformat,gdlint $(PRE_COMMIT) run --all-files
	$(TOOLCHAIN_ENV) $(PYTEST)

# Explicit Git hook installation; never part of prepare.
install:
	$(TOOLCHAIN_ENV) $(PRE_COMMIT) install
