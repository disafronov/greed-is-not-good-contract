# Greed Is (Not) Good protocol contract

This package contains the version 3 [client/server protocol](docs/protocol.md),
Draft 2020-12 schemas, conformance vectors and shared Godot RPC bindings.
The normative baseline comes from monorepo PR #236. The contract release tag
identifies the published files and the wire version identifies message
compatibility.

Both consumers use the same submodule name, `contract`, and the same mount
path, `addons/contract`. Each pins the commit of a published release.

```sh
git submodule add --name contract \
  https://github.com/disafronov/greed-is-not-good-common.git addons/contract
```

The shared GDScript declares RPCs and dispatches to consumer hooks. The server owns
projection building, authorization, game rules and state. The client owns
connection handling, snapshot application and presentation.

Read access to the contract is required for source checkouts and CI builds.
A build can fetch it using read-only credentials configured in CI secrets.
The distributed game does not need access to GitHub.

## Checks

Local prerequisites are `uv`, GNU `make`, Godot 4.7.2 (override the binary with
`GODOT`) and `gdformat`/`gdlint` 4.5.0 on `PATH`. uv selects Python 3.12 from
`.python-version` and provisions the pinned Python dependencies from `uv.lock`;
nothing is installed into the system Python. The `gdtoolkit==4.5.0` dev
dependency provides the same GDScript tools in the uv environment created by
`make prepare`; `source .venv/bin/activate` puts them on `PATH`.

```sh
make prepare   # uv sync --locked
make godot     # gdformat, gdlint, quick pre-commit hooks and native Godot tests
make python    # pytest protocol and static GDScript checks
make all       # prepare, godot and python, run sequentially
```

`make install` installs the pre-commit Git hook explicitly and is not part of
`make prepare`. The hook runs only the quick checks in `.pre-commit-config.yaml`,
not the full contract suite. The Godot stage runs `gdformat` and `gdlint` from
`PATH`. The Python tools are a non-packaged uv project; all dependencies live
in the `dev` dependency group. Commit `uv.lock` with any dependency change.
Godot consumers only use the contract files.

The native Godot test project under `tests/godot/` checks compilation,
inheritance, signals, method signatures, constants, native RPC configuration
and hook dispatch against independent expectations. The pytest suite validates
the protocol schemas, the catalog and vector JSON Schemas, normative
conformance vectors, catalog consistency, version compatibility and static
GDScript declarations through the gdtoolkit parser. The Contract workflow runs
the same three `make` stages. See [docs/testing.md](docs/testing.md) for the
coverage map, maintenance workflow, technical choices and limitations.
Consumer integration tests remain in the consumer repositories and exercise
the actual RPC endpoints, authorization, gameplay and network behavior.

## Shared Godot vendor addons

Common pins upstream Git submodules under `vendor/` (currently ForgeJSONGD
5.1.3, gdUnit4 6.2.1 and Godot MCP Toolkit 1.1.2). The manifest `vendor/addons.json` is the only
mapping from nested upstream `addons/` directories to a consumer's root
`addons/` paths. Godot MCP Toolkit is an editor development dependency;
the client-specific gameplay MCP server is not managed here.

Consumers mount this repository as `addons/common` and recursively initialize
submodules (`git submodule update --init --recursive`). Enable the Common editor
plugin once in the consumer's `project.godot` with
`res://addons/common/plugin.cfg`. On subsequent editor launches it creates
relative symlinks for missing vendored addons, leaving any existing paths
untouched. The editor plugin cannot enable itself when merely checked out.
### First launch and headless builds

Run from the consumer project root, with Common enabled in `project.godot`:

```sh
git submodule update --init --recursive
godot --headless --editor --path . --quit
godot --headless --editor --path . --import
```

The first editor invocation bootstraps vendor links. The second imports the
project with those links already present. Check that the first invocation
created the links declared in `vendor/addons.json`; do not ignore missing
links or unrelated startup failures. Run tests or exports only after the
second invocation succeeds. For interactive use, open the project in Godot
and reopen it if dependencies were not available during the initial scan.
The editor plugin is the sole implementation of vendor synchronization.

Existing copied addon folders must be removed deliberately in the consumer
migration; the synchronizer refuses to overwrite them. On Windows, creating
symlinks may require Developer Mode or elevation. Never include development-only
gdUnit4 or Godot MCP Toolkit in a game export; ForgeJSONGD is required by runtime wire validation.
