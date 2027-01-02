GODOT ?= godot
UV ?= uv
UV_RUN ?= $(UV) run --no-sync
# gdformat and gdlint are resolved from PATH, matching the CI image toolchain.
GDLINT ?= gdlint
GDFORMAT ?= gdformat
PRE_COMMIT ?= $(UV_RUN) pre-commit
PYTEST ?= $(UV_RUN) pytest

.PHONY: all prepare godot python format format-check lint install

# The three stages run sequentially even under parallel make.
all:
	$(MAKE) prepare
	$(MAKE) godot
	$(MAKE) python

# Provision the pinned Python environment before any other stage.
prepare:
	$(UV) sync --locked

# gdformat, gdlint, quick pre-commit hooks and native Godot tests.
godot:
	$(MAKE) format-check
	$(MAKE) lint
	SKIP=gdformat,gdlint $(PRE_COMMIT) run --all-files
	$(GODOT) --headless --path tests/godot --script res://test_contract.gd

format:
	$(GDFORMAT) contract tests/godot

format-check:
	$(GDFORMAT) --check contract tests/godot

lint:
	$(GDLINT) contract tests/godot

# Protocol schema, catalog, vector and static GDScript verification.
python:
	$(PYTEST)

# Explicit Git hook installation; never part of prepare.
install:
	$(PRE_COMMIT) install
