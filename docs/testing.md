# Contract verification

The contract repository is a non-packaged Python/uv tooling project with three
verification stages, all driven by shared `make` targets:

- **Lint stage (`make lint`)** — pre-commit static checks, including `gdformat --check` and `gdlint` from `PATH` over first-party scripts.
- **Godot unit stage (`make godot-unit`, called by `make test`)** — vendor bootstrap, headless import, native contract and GdUnit4 tests in a temporary project. `make test-integration` independently checks consumer bootstrap and script loading.
- **Python stage (`make python`, called by `make test`)** — pytest schema, meta-schema, reference,
  catalog, vector, static GDScript and export-validation tool verification.

All stages observe only this contract repository and the published protocol
documents; neither requires a consumer repository.

## Local prerequisites and targets

Local prerequisites are `uv`, GNU `make`, Godot and an existing Python toolchain with gdtoolkit, pre-commit and their dependencies, including `gdformat` and `gdlint` on PATH. Override the interpreter with `PYTHON`, or activate a local virtual environment containing the toolchain. `make prepare` installs only the additional locked test dependencies into that interpreter. CI uses the same commands in the disposable `godot-ci` image.

```sh
make prepare   # install additional locked test dependencies
make lint      # pre-commit static checks, including gdformat and gdlint
make test      # native and GdUnit4 unit tests, plus pytest contract checks
make test-integration # consumer bootstrap and script loading
make check     # prepare, lint, test and test-integration, sequentially
```

`make check` (also `make all`) invokes each stage in order even when `make -j` is used. The lint stage runs the same pre-commit hooks as local commits, including `gdformat` and `gdlint` from `PATH`.

Git hook installation is explicit and separate from `make prepare`:

```sh
make prepare
make install   # pre-commit install
```

The installed pre-commit hook runs the quick hooks only: standard
JSON/YAML/TOML and Git hygiene checks, plus GDScript formatting and linting.
It does not run schema, vector or native Godot suites.

## CI stages

The Lint and test workflow uses the existing `godot-ci` image as the complete
toolchain: Godot, uv, system Python and gdformat/gdlint
on `PATH`. It sets `defaults.run.shell: bash`, caches the uv package cache with
`actions/cache` before dependency preparation. Lint runs `make lint`; after it succeeds, the unit job runs `make prepare` and `make test`, while the integration job runs `make test-integration`. The final check requires all three jobs to succeed.

No separate Python or uv installation is needed. The Makefile streams locked requirements into `uv pip install` in system mode, without a second virtual environment. No sync or check commands are duplicated in YAML. In CI, `make lint` runs all pre-commit hooks; `make python` runs pytest only. The Python stage
does not invoke Godot and the Godot stage does not import Python modules.

The Makefile creates and cleans up the temporary consumer, initializes it with
`vendor.gd` and imports it once before
running tests. The native contract suite verifies the RPC interface and hook
behavior. The consumer smoke test explicitly loads shared runtime and vendored
addon scripts to catch compilation failures not surfaced by import alone.
The vendored GdUnit4 suites under `tests/godot/unit/` exercise the shared
runtime command helpers, projections, protocol validator, vendor bootstrap and
export-validation GDScript inspector in the same imported project. The native
contract and unit suites do not inspect symlink implementation details or
activate graphical editor plugins.

### Coverage reporting

CI also downloads the pinned Nano Coverage release `v0.1.2` from
`disafronov/nano-coverage-godot` (cached by version), copies its addon into the
temporary consumer project and enables its GdUnit4 session hook. The upstream
latest release predates the merged upstream PR #6, so this pinned fork release
stays until a suitable upstream release exists. `make test` runs the same
tests locally and in CI; when CI passes `COVERAGE_ADDON`, it copies the
generated LCOV report to `coverage-report/` instead of discarding it with the
temporary project. Coverage is informational: there is no threshold or
required coverage check, and unit-test or contract-test failures remain job
failures.

The generated project settings set `general/ignore_addons=false` so first-party
Common code under `res://addons/common/` is measured, and explicitly exclude
`res://tests/**`, `res://addons/common/vendor/**` and the symlinked upstream
addons `gdUnit4`, `godot_mcp_toolkit`, `ForgeJSONGD` and
`nano_coverage_godot`. The report step parses the LCOV into a per-file summary
in the job step summary, lists every first-party GDScript file absent from the
report, rewrites the mount prefix for `genhtml` (provided by `godot-ci`) and
uploads `coverage-report/` and `coverage-html/` as the `gdscript-coverage`
artifact. Constants-only scripts (`contract/network_paths.gd`,
`runtime/network/command_rejection.gd` and
`runtime/network/transport_contract.gd`) have no instrumentable executable
lines and therefore remain absent; `tools/export_validation/list_pck_files.gd`
is instrumented with zero in-process hits because its behavior runs in a
separate Godot process exercised by the Godot stage test.

## Coverage ownership

| Requirement | Owner | Tests and evidence |
| --- | --- | --- |
| GDScript compilation, inheritance and class names | Godot stage | `tests/godot/test_contract.gd` loads all three shipped scripts, instantiates them, checks base types (`Node`/`RefCounted`), class names and probe subclass inheritance. |
| Contract constants | Godot stage | Native script reflection compares schema version, system author, difficulty sides, field lists and every `network_paths.gd` constant with independent expected values. |
| Signals and method surface | Godot stage | Native reflection checks the exact signal arguments and the complete method surface (RPC methods, hooks and `_rpc_sender_id`) with argument types, defaults and return types. |
| RPC declarations and behavior | Godot stage | `Script.get_rpc_config()` verifies the engine-parsed `@rpc` mode, transfer mode, local-call setting and channel for every endpoint; probe subclasses verify hook dispatch and argument forwarding for all 13 endpoints, including `request_join` default and explicit protocol versions. |
| GDScript formatting and lint | Lint stage | `gdformat --check` and `gdlint` from `PATH` through pre-commit. |
| Quick JSON/YAML/TOML and Git hygiene | Lint stage | `pre-commit-hooks` standard hooks configured in `.pre-commit-config.yaml`, run locally on commit and in CI. |
| All 11 protocol schemas | Python stage | `tests/test_protocol_schemas.py`: exact schema inventory, draft 2020-12 validity, original source metadata validated before a synthetic registry `$id` is assigned, local `$ref` resolution, every common definition and enum with positive, negative and boundary cases. |
| Catalog and vector JSON Schemas | Python stage | `tests/test_catalog_vector_schemas.py`: `docs/protocol/vectors/catalog.schema.json` and `vectors.schema.json` are valid Draft 2020-12 schemas, accept the real documents and reject malformed mutations. |
| Normative conformance vectors | Python stage | `tests/test_conformance_vectors.py`: every vector is materialized from its base and merge patch (or own payload), checked against its category schema and normative outcome, and after structural acceptance against the documented payload-local semantic invariants including positive vectors; the semantic-only allowlist is pinned and every named rule is exercised in both directions. No fixed vector/ref count is asserted. |
| Catalog consistency and version compatibility | Python stage | `tests/test_catalog_consistency.py`, `tests/test_version_compatibility.py`: catalog metadata, limits, transport, network paths, enums, fields, commands, rejection codes and RPC inventory are checked against schemas and independent documented expectations; schema version 3 compatibility boundaries and legacy rule-set rejection remain covered. |
| Static GDScript cross-verification | Python stage | `tests/test_gdscript_static.py` uses the gdtoolkit parser to parse the actual shipped scripts, catalog `func` declarations and `@rpc` annotations; it cross-checks constants, imports, method signatures, node paths and RPC annotations against the catalog. |
| Command metadata, envelopes and rejection codes | Godot stage | `tests/godot/unit/test_command_handling.gd`: supported kinds and documentation entries, independent copies, `bind_command` preservation/deep copy, result base defaults, result normalization and rejection/transient policies. |
| Peer authentication and transport constants | Godot stage | `tests/godot/unit/test_peer_authentication.gd`: encode/decode UTF-8 byte boundaries, invalid/oversized payloads, round trips and handshake/transport constants. |
| Board, position, fragment and cell projections | Godot stage | `tests/godot/unit/test_board_projections.gd`: factories, keys and snapshot round trips, rotation normalization, occupant sorting/deduplication and mutation, tile/treasure mutation, empty-cell filtering and projection instance conversion. |
| Match control and roll projections | Godot stage | `tests/godot/unit/test_control_projection.gd`, `tests/godot/unit/test_roll_projections.gd`: defaults and clamping, full snapshot parsing and round trips, recipient-filtered collections, target helpers, die/spec/pending-roll boundaries and copy semantics. |
| Table, lobby and settings projections | Godot stage | `tests/godot/unit/test_table_projections.gd`, `tests/godot/unit/test_lobby_projections.gd`: level/deck/prisoner/turn/table round trips, cursor and count boundaries, lobby reset/option gating/name normalization/apply rejection, settings normalization and rejection. |
| Protocol validator | Godot stage | `tests/godot/unit/test_protocol_validator_lobby.gd`, `test_protocol_validator_match.gd`, `test_protocol_validator_chat_commands.gd`: valid contract payloads plus schema, Godot binding and semantic failures for lobby, settings, match seats/waiting/table/visibility, chat entries/journal and command requests/results/normalization. |
| Vendor bootstrap | Godot stage | `tests/godot/unit/test_vendor_bootstrap.gd`: temporary filesystem fixtures cover manifest validation, unsafe/misplaced paths, missing sources or addons directory, relative/absolute idempotent links, conflicts and check-only mode. |
| Export validation tools | Python and Godot stages | `tests/test_export_validation.py` covers `check_logs.py` fault scanning/allowed/limited rules/CLI validation and `pck.py` environment/error paths; `tests/godot/unit/test_export_validation.gd` builds a real PCK fixture and exercises `list_pck_files.gd` recursion, configuration erasure and mount errors. |

## Technical choices and limitations

- **GDScript parsing**: `tests/gdscript.py` uses the public
  `gdtoolkit.parser.parser.parse` Lark tree API (gdtoolkit, provided by the toolchain) rather than regular expressions. The grammar/node
  names are coupled to the toolchain gdtoolkit release; compatibility is verified
  by parsing every shipped script and every catalog `func` declaration in the
  test suite. A future gdtoolkit upgrade must rerun `make python` and adjust
  only this adapter if the parse tree changes.
- **Toolchain placement**: `gdformat` and `gdlint` are resolved from `PATH` in
  the local pre-commit hooks, matching the `godot-ci` image toolchain.
  Common installs only additional test dependencies; gdtoolkit, Lark and
  their dependencies are provided by the existing toolchain.
- **Godot reflection and GdUnit4**: the native contract suite uses engine
  facilities only: `Script.get_script_method_list()`,
  `get_script_signal_list()`, `get_script_constant_map()`,
  `get_global_name()`, `get_instance_base_type()` and `get_rpc_config()`, with
  a minimal native `SceneTree` runner. The vendored `gdUnit4` submodule is
  reused for the runtime unit suites under `tests/godot/unit/`, which run in
  the same imported temporary consumer project with `--ignoreHeadlessMode` and
  no additional framework installation. Existing native contract tests stay
  unchanged, no upstream vendor internals are tested and no test-only code is
  added to the shipped `contract/` or `runtime/` bindings.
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
- **Coverage limitations**: Nano Coverage is CI-only tooling and does not
  gate the build. In-memory instrumentation covers scripts loaded by the
  GdUnit4 runner, not code paths exercised in subprocesses or the separate
  native contract process; constants-only scripts have no line records.
  `make test` with an optional local `COVERAGE_ADDON` path produces the same
  LCOV report locally.
- **Scope**: consumer-owned authorization, seating, gameplay rules, state
  application, real network transport and end-to-end RPC integration remain
  consumer responsibilities. The suite requires Godot for the native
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
  Godot source, the independent expectation in `tests/helpers.py` and the
  native expectations in `tests/godot/test_contract.gd`; update the runtime
  unit suites when shared command helpers or projection shapes change.
- **Add or change an RPC**: update the catalog entry, the contract script and
  the native probe/expectation; the static Python test, native RPC config check
  and hook dispatch check must all pass.
- **Change runtime projections, validation or vendor bootstrap**: update the
  corresponding `tests/godot/unit/` suites and the coverage ownership rows
  above; use temporary fixtures for filesystem behavior.
- **Change export validation tools**: update `tests/test_export_validation.py`
  and, for the PCK inspector, `tests/godot/unit/test_export_validation.gd`.
- **Change a gdtoolkit version**: update the `PATH` toolchain (image or local gdformat/gdlint), and run `make lint`, `make godot` and `make python` to verify the parser
  adapter against the actual contract syntax.
