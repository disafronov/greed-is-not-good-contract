# Greed Is (Not) Good protocol contract

This package contains the version 3 [client/server protocol](docs/protocol.md),
Draft 2020-12 schemas, conformance vectors and shared Godot RPC bindings.
The normative baseline comes from monorepo PR #236. The contract release tag
identifies the published files and the wire version identifies message
compatibility.

Both consumers use the same submodule name, `common`, and the same mount
path, `addons/common`. Each pins the commit of a published release.

```sh
git submodule add --name common \
  https://github.com/disafronov/greed-is-not-good-common.git addons/common
```

The shared GDScript declares RPCs and dispatches to consumer hooks. The server owns
projection building, authorization, game rules and state. The client owns
connection handling, snapshot application and presentation.

Read access to the contract is required for source checkouts and CI builds.
A build can fetch it using read-only credentials configured in CI secrets.
The distributed game does not need access to GitHub.

## Checks

Local prerequisites are `uv`, GNU `make`, Godot, and an existing Python toolchain with gdtoolkit, pre-commit and their dependencies. Use an activated virtual environment locally if isolation is needed. `make prepare` installs only the additional locked test dependencies into the selected Python (`PYTHON`, default `python3`). CI uses the preinstalled toolchain in `godot-ci`.

```sh
make prepare   # install additional locked test dependencies
make lint      # pre-commit static checks, including gdformat and gdlint
make test      # native and GdUnit4 unit tests, plus pytest contract checks
make test-integration # consumer bootstrap and script loading
make check     # prepare, lint, test and test-integration, sequentially
```

`make install` installs the pre-commit Git hook explicitly and is not part of
`make prepare`. The hook runs only the quick checks in `.pre-commit-config.yaml`,
not the full contract suite. `make lint` runs the same hooks in CI, including
`gdformat` and `gdlint` from `PATH`. The Python tools are a non-packaged uv project; all dependencies live
in the `dev` dependency group. Commit `uv.lock` with any dependency change.
Godot consumers only use the contract files.

The native Godot test suite under `tests/godot/`, run in the imported temporary consumer project, checks compilation,
inheritance, signals, method signatures, constants, native RPC configuration
and hook dispatch against independent expectations. The vendored GdUnit4 suites
under `tests/godot/unit/` cover shared command helpers, projections, protocol
validation, vendor bootstrap and the PCK inspector. The pytest suite validates
the protocol schemas, the catalog and vector JSON Schemas, normative
conformance vectors, catalog consistency, version compatibility, export
validation tools and static GDScript declarations through the gdtoolkit parser.
The Lint and test workflow runs the same checks in separate lint, unit and integration jobs and attaches
informational GDScript coverage from the pinned Nano Coverage fork release. See
[docs/testing.md](docs/testing.md) for the coverage map, maintenance workflow,
technical choices and limitations. Consumer integration tests remain in the
consumer repositories and exercise the actual RPC endpoints, authorization,
gameplay and network behavior.

## Shared Godot vendor addons

Common pins upstream Git submodules under `vendor/` (ForgeJSONGD, gdUnit4 and Godot MCP Toolkit). The manifest `vendor/addons.json` is the only
mapping from nested upstream `addons/` directories to a consumer's root
`addons/` paths. Godot MCP Toolkit is an editor development dependency;
the client-specific gameplay MCP server is not managed here.

Consumers mount this repository as `addons/common`. Before opening the editor,
running tests or exporting, run from the consumer project root:

```sh
git submodule update --init --recursive
godot --headless --path . --script res://addons/common/vendor.gd
godot --headless --editor --path . --import
```

The vendor script creates relative symlinks for missing vendored addons before
Godot imports the project. It is idempotent and refuses conflicting paths.
No Common editor plugin is required; remove any old Common plugin entry from
`project.godot`. Run the same initialization in CI and after updating Common.

Existing copied addon folders must be removed deliberately in the consumer
migration; the synchronizer refuses to overwrite them. On Windows, creating
symlinks may require Developer Mode or elevation. Never include development-only
gdUnit4 or Godot MCP Toolkit in a game export; ForgeJSONGD is required by runtime wire validation.
