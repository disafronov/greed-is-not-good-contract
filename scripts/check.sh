#!/usr/bin/env bash
set -euo pipefail

# Compatibility wrapper: the pytest suite is the single contract entry point.
exec uv run --locked pytest "$@"
