# Contract verification

The contract repository is a non-packaged Python/uv tooling project with two
verification stages, both driven by shared `make` targets:

- **Godot stage (`make godot`)** — `gdformat --check` and `gdlint` from `PATH`
  (gdtoolkit 4.5.0), over first-party contract/runtime/editor/test scripts, the standard pre-commit quick hooks, then native Godot
  tests in `tests/godot/`.
- **Python stage (`make python`)** — pytest schema, meta-schema, reference,
  catalog, vector and static GDScript verification.

Both stages observe only this contract repository and the published protocol
documents; neither requires a consumer repository.

## Local prerequisites and targets

Local prerequisites are `uv`, GNU `make`, Godot 4.7.2 and `gdformat`/`gdlint`
4.5.0 on `PATH`. Override the Godot binary with `GODOT=/path/to/godot` and the
GDScript tools with `GDFORMAT`/`GDLINT`. The pinned `gdtoolkit==4.5.0` dev
dependency provides the matching tools in the uv environment created by
`make prepare`; `source .venv/bin/activate` puts them on `PATH`. uv resolves
Python 3.12 from `.python-version` and installs the pinned Python dependencies
from `uv.lock`; no system installation or explicit `uv python install` is
required.

```sh
make prepare   # uv sync --locked
make godot     # gdformat, gdlint, quick hooks and native Godot tests
make python    # uv run --no-sync pytest
make all       # prepare, then godot, then python
```

`make all` invokes each stage in order even when `make -j` is used. The first
`make godot` provisions pre-commit's standard hook environment on demand from
`.pre-commit-config.yaml`; subsequent runs reuse it. The Godot stage calls
`gdformat` and `gdlint` from `PATH` and skips their local pre-commit hooks in
that invocation so they run once; the other hooks still run through pre-commit
and invoke the same `PATH` tools.

Git hook installation is explicit and separate from `make prepare`:

```sh
make prepare
make install   # uv run --no-sync pre-commit install
```

The installed pre-commit hook runs the quick hooks only: standard
JSON/YAML/TOML and Git hygiene checks plus GDScript formatting and linting.
It does not run the schema, vector or native Godot suites. GDScript tooling is
taken from `PATH` (`gdformat` and `gdlint`), matching the CI image toolchain,
so pre-commit does not install a second copy.

## CI stages

The Contract workflow uses the existing `godot-ci:1.0.1` image as the complete
toolchain: Godot 4.7.2, uv 0.14.0, system Python 3.12 and gdformat/gdlint 4.5.0
on `PATH`. It sets `defaults.run.shell: bash`, caches the uv package cache with
`actions/cache` and explicitly prepares the environment before the three
sequential make steps:

1. `make prepare`
2. `make godot`
3. `make python`

No separate Python or uv installation, no `UV_PYTHON` override and no version
reading step is used; uv resolves the image's Python 3.12 from `.python-version`
and `.python-version` is kept for local parity. No sync or check commands are
duplicated in YAML. In CI, `make godot` runs `gdformat` and `gdlint` from
`PATH` and the standard pre-commit hooks with the local GDScript hooks skipped,
so every quick check runs once without duplicate execution. The Python stage
does not invoke Godot and the Godot stage does not import Python modules.

## Coverage ownership

| Requirement | Owner | Tests and evidence |
| --- | --- | --- |
| GDScript compilation, inheritance and class names | Godot stage | `tests/godot/test_contract.gd` loads all three shipped scripts, instantiates them, checks base types (`Node`/`RefCounted`), class names and probe subclass inheritance. |
| Contract constants | Godot stage | Native script reflection compares schema version, system author, difficulty sides, field lists and every `network_paths.gd` constant with independent expected values. |
| Signals and method surface | Godot stage | Native reflection checks the exact signal arguments and the complete method surface (RPC methods, hooks and `_rpc_sender_id`) with argument types, defaults and return types. |
| RPC declarations and behavior | Godot stage | `Script.get_rpc_config()` verifies the engine-parsed `@rpc` mode, transfer mode, local-call setting and channel for every endpoint; probe subclasses verify hook dispatch and argument forwarding for all 13 endpoints, including `request_join` default and explicit protocol versions. |
| GDScript formatting and lint | Godot stage | `gdformat --check` and `gdlint` 4.5.0 from `PATH`; local pre-commit hooks use the same `PATH` tools without a second install. |
| Quick JSON/YAML/TOML and Git hygiene | Godot stage | `pre-commit-hooks` v6.0.0 standard hooks configured in `.pre-commit-config.yaml`, run on commit and in CI by `make godot` with the local GDScript hooks skipped. |
| All 11 protocol schemas | Python stage | `tests/test_protocol_schemas.py`: exact schema inventory, draft 2020-12 validity, original source metadata validated before a synthetic registry `$id` is assigned, local `$ref` resolution, every common definition and enum with positive, negative and boundary cases. |
| Catalog and vector JSON Schemas | Python stage | `tests/test_catalog_vector_schemas.py`: `docs/protocol/vectors/catalog.schema.json` and `vectors.schema.json` are valid Draft 2020-12 schemas, accept the real documents and reject malformed mutations. |
| Normative conformance vectors | Python stage | `tests/test_conformance_vectors.py`: every vector is materialized from its base and merge patch (or own payload), checked against its category schema and normative outcome, and after structural acceptance against the documented payload-local semantic invariants including positive vectors; the semantic-only allowlist is pinned and every named rule is exercised in both directions. No fixed vector/ref count is asserted. |
| Catalog consistency and version compatibility | Python stage | `tests/test_catalog_consistency.py`, `tests/test_version_compatibility.py`: catalog metadata, limits, transport, network paths, enums, fields, commands, rejection codes and RPC inventory are checked against schemas and independent documented expectations; schema version 3 compatibility boundaries and legacy rule-set rejection remain covered. |
| Static GDScript cross-verification | Python stage | `tests/test_gdscript_static.py` uses the gdtoolkit parser to parse the actual shipped scripts, catalog `func` declarations and `@rpc` annotations; it cross-checks constants, imports, method signatures, node paths and RPC annotations against the catalog. |

## Technical choices and limitations

- **GDScript parsing**: `tests/gdscript.py` uses the public
  `gdtoolkit.parser.parser.parse` Lark tree API (gdtoolkit 4.5.0, pinned in the
  dev dependency group) rather than regular expressions. The grammar/node
  names are coupled to the pinned gdtoolkit release; compatibility is verified
  by parsing every shipped script and every catalog `func` declaration in the
  test suite. A future gdtoolkit upgrade must rerun `make python` and adjust
  only this adapter if the parse tree changes.
- **Toolchain placement**: `gdformat` and `gdlint` are resolved from `PATH` in
  both the Make targets and the local pre-commit hooks, matching the
  `godot-ci` image toolchain (gdtoolkit 4.5.0). The isolated uv project
  environment is kept for Python test imports and tooling; `gdtoolkit` and
  `lark` remain dev dependencies because `tests/gdscript.py` imports both
  directly.
- **Godot reflection**: the native suite uses engine facilities only:
  `Script.get_script_method_list()`, `get_script_signal_list()`,
  `get_script_constant_map()`, `get_global_name()`,
  `get_instance_base_type()` and `get_rpc_config()`. A minimal native
  `SceneTree` runner is used. GdUnit4 was evaluated and not adopted because it
  would add a test framework and addon dependency for a small contract surface;
  the checked-in test project stays under `tests/godot/` and no test-only code
  is added to the shipped `contract/` bindings.
- **Machine-readable runtime observations**: not emitted. The native stage
  observes engine reflection directly against independent expectations, while
  the Python stage independently parses the same sources with gdtoolkit and
  validates the schemas, catalog and vectors. A runtime report would duplicate
  the native assertions and require cross-stage artifacts; the current design
  avoids copying fixtures or echoing catalog values as observations.
- **Removed redundancy**: the obsolete `scripts/` checkers and wrapper are
  gone; pytest imports the validation helpers directly, the native Godot tests
  replace the Python-orchestrated probe, fixed vector/reference counts and the
  historical audit SHA gate are removed, and mutation checks are not kept as
  subprocess fixture copies.
- **Scope**: consumer-owned authorization, seating, gameplay rules,
  projections, real network transport and end-to-end RPC integration remain
  consumer responsibilities. The suite requires Godot 4.7.2 for the native
  stage; a missing binary is a hard failure, never a silent skip.

## Maintaining the contract

- **Add or change a schema**: update the schema, the catalog mapping and the
  vector payloads; keep the published document valid as stored because the
  loader validates its original metadata before assigning the synthetic local
  registry URI; add or adjust boundary cases in `tests/test_protocol_schemas.py`
  and keep `SCHEMA_FILES` in `tests/helpers.py` in sync.
- **Add or change a vector**: no test edit is needed for ordinary vectors; each
  entry is automatically parameterized and the vector JSON Schema validates
  its shape. A structurally valid vector is also checked against every
  payload-local invariant registered for its category, including normative
  accepts. If a normative reject stays valid for its structural schema, add it
  to the catalog allowlist and define the semantic rule in
  `tests/protocol_contract.py`, then extend the semantic-rule tests.
- **Add or change a command or constant**: update the catalog, the schema or
  Godot source, and the independent expectation in `tests/helpers.py` and the
  native expectations in `tests/godot/test_contract.gd`.
- **Add or change an RPC**: update the catalog entry, the contract script and
  the native probe/expectation; the static Python test, native RPC config check
  and hook dispatch check must all pass.
- **Change a gdtoolkit version**: update the pinned dev dependency and the
  matching `PATH` toolchain (image or local gdformat/gdlint) together, rerun
  `uv lock`, and run `make godot` and `make python` to verify the parser
  adapter against the actual contract syntax.
