# Contract regression tests

The contract repository is a non-packaged Python/uv tooling project. Its
standalone contract regression suite runs with pytest and observes the
normative protocol schemas, catalog, conformance vectors and Godot binding
without requiring either consumer repository.

## Commands

Use uv and Godot 4.7.2. uv selects Python from `.python-version`.

```sh
uv run --locked pytest
```

`scripts/check.sh` is a thin compatibility wrapper around that command. The
godot executable is resolved from `GODOT` or from `PATH`; a missing Godot
binary is a hard test failure, never a silent skip.

## Test layout and coverage map

| Requirement | Tests | What is covered |
| --- | --- | --- |
| All 11 schemas, positive/negative/boundary cases | `tests/test_protocol_schemas.py` | The exact schema file set, draft 2020-12 validity, local `$ref` resolution, every `common` definition and enum beside positive, negative and boundary payloads for all root and embedded schemas. |
| All documented command/control/result/rejection variants | `tests/test_protocol_schemas.py`, `tests/test_catalog_consistency.py` | All 20 command kinds and their argument shapes, all control phases, roll reasons, reroll policies, snapshot and chat limits, all command rejection codes and every join rejection code with its transient classification. |
| All conformance vectors (currently 155) | `tests/test_conformance_vectors.py` | Every vector in `docs/protocol/vectors/vectors.json` is parameterized and materialized from its base plus merge patch or own payload, then checked against its category schema and normative outcome. The semantic-only allowlist is pinned to its one documented entry and the named rule is exercised directly. |
| Catalog consistency | `tests/test_catalog_consistency.py` | Catalog metadata, limits, transport, network paths, enums, field lists, command argument tables, rejection codes and the 13-RPC inventory are checked against independent documented expectations and against the schemas through the checker library. |
| Version compatibility | `tests/test_version_compatibility.py` | Schema version 3 is shared by the catalog, the three versioned schemas and the Godot contract constants; missing, legacy 2, fractional, wrong-type and boolean versions fail; legacy rule-set options fail; `request_join` keeps `protocol_version` with its `-1` default and rejects mismatches as `unsupported_version`. |
| All 13 RPC declarations, annotations, constants and node paths | `tests/test_binding_static.py`, `tests/test_binding_godot.py` | The static checker validates every catalog RPC entry, its exact `@rpc` annotation, declaration, handler hook, node path and consumer independence. The isolated Godot probe verifies the script constants and `network_paths.gd` constants at runtime. |
| Actual GDScript hook dispatch and argument forwarding | `tests/test_binding_godot.py` | One isolated headless Godot subprocess loads the contract scripts, calls every RPC endpoint directly, captures the hook call and verifies `_rpc_sender_id()` forwarding and every argument value, including `request_join` defaults and explicit protocol version. The same run observes the documented contract signals and runtime method signatures. |
| Checker failure paths with corrupted temporary fixtures | `tests/test_checker_failures.py`, `tests/test_binding_godot.py` | Each failure case copies the repository material into a temporary root, applies one deliberate corruption, runs the checker or Godot probe and asserts the specific independent expected error or named failed check. |
| CI integration | `.github/workflows/contract.yml` | The existing Contract PR job runs `uv sync --locked` and the same `uv run --locked pytest` command. No redundant workflow job is added. |

The underlying implementations audited from the repository remain used by the
suite and by direct invocations:

- `scripts/check_protocol_contract.py` — schema, catalog and vector checker;
  tests import its pure helpers and exercise its CLI on corrupted fixtures.
- `scripts/check_binding.py` — static RPC binding checker; tests call its
  validation helpers per RPC and run its CLI on corrupted fixtures.
- `scripts/check_contract.gd` — Godot probe copied into a temporary scratch
  project by `tests/helpers.py`; no permanent Godot project is committed.
- `tests/helpers.py` and `tests/conftest.py` — shared fixtures for loaded
  schema context, payload mutation, checker subprocesses and the isolated
  Godot project runner.

## Isolation and determinism

- Every Godot run copies `godot/` and `docs/` into a pytest temporary
  directory, writes a minimal `project.godot` there, and isolates
  `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and `XDG_CACHE_HOME` inside that
  directory. Nothing is written into the checkout or the user's Godot data.
- The Godot probe runs sequentially; the suite uses no GDUnit, no separate
  Godot test framework, no permanent project and no parallel test
  orchestration.
- The suite depends only on the pinned Python packages in `pyproject.toml`,
  `uv.lock` and Godot 4.7.2. Failure fixtures use independent expected
  outcomes rather than deriving expectations from the corrupted input.

## Maintaining the contract

- **Add or change a schema**: update the schema, the catalog mapping and the
  vector payloads; add or adjust boundary cases in `tests/test_protocol_schemas.py`.
  If a new schema file is added, update `SCHEMA_FILES` and the expected
  mapping in `tests/helpers.py` so the exact schema inventory stays pinned.
- **Add or change a vector**: no test edit is needed for ordinary vectors;
  each entry is automatically parameterized. If a normative reject stays
  valid for its structural schema, add it to the catalog allowlist and define
  the semantic rule in `scripts/check_protocol_contract.py`, then extend the
  semantic-rule tests in `tests/test_conformance_vectors.py`.
- **Add or change a command**: update the catalog command table, the
  `command_request` branch and `COMMAND_KINDS` (plus the expected arguments in
  `tests/test_catalog_consistency.py` and the positive payload builder in
  `tests/test_protocol_schemas.py`); the catalog-vs-schema checks fail until
  all three agree.
- **Add or change a constant, enum, field list or limit**: update the catalog,
  the Godot constant and the independent expected table in `tests/helpers.py`;
  the Godot probe and Python catalog tests then pin the value together.
- **Add or change an RPC**: update the catalog entry, the contract script and
  the Godot probe expectations in `tests/test_binding_godot.py`; the static
  checker verifies the annotation, declaration, hook and node path, and the
  Godot probe verifies the runtime signature, signal surface and forwarded
  arguments.
- **Change a checker**: run `uv run --locked pytest`; every failure case is
  named and reports the exact expected error substring. Add a temporary
  corrupted fixture case for each newly discovered checker failure mode.

## Demonstrated intentional regression failures

Representative regressions were introduced temporarily in the working copy
and the matching named pytest tests failed as intended; the repository was
then restored and the full suite passed:

| Intentional regression | Failing test evidence |
| --- | --- |
| Change a vector's normative outcome to accept a payload rejected by its schema | `tests/test_conformance_vectors.py` and `test_protocol_checker_detects_corrupted_fixture[vector-normative-accept-rejected]` |
| Change the catalog `schema_version` or an RPC annotation | catalog metadata and binding declaration tests respectively |
| Remove a handler hook or change an argument-forwarding expression | `scripts/check_binding.py` hook failure and Godot `rpc_hook:*` failure tests |
| Change a contract constant such as `SCHEMA_VERSION` or a network path | Godot `constant:*` named check failures |
| Corrupt a schema `$ref` or reject allowlist entry | `tests/test_checker_failures.py` named protocol checker failures |

The fixture tests above keep those failure paths executable in the normal
suite, so a checker that stops detecting a corrupted fixture fails its own
test instead of silently passing.

## Limitations and non-goals

- Consumer-owned authorization, seating, gameplay rules, projections, real
  network transport and end-to-end RPC integration remain consumer
  responsibilities and are not exercised from this contract repository.
- Vectors record both `normative` contract behavior and the audited `current`
  consumer behavior; this repository checks the structural schema outcome and
  normative vector classification, not the consumer implementation.
- The suite requires Godot 4.7.2 for the binding probe; it intentionally does
  not skip the binding tests when Godot is unavailable.
