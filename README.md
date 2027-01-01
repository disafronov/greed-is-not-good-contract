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
  https://github.com/disafronov/greed-is-not-good-contract.git addons/contract
```

The shared GDScript declares RPCs and dispatches to consumer hooks. The server owns
projection building, authorization, game rules and state. The client owns
connection handling, snapshot application and presentation.

Read access to the contract is required for source checkouts and CI builds.
A build can fetch it using read-only credentials configured in CI secrets.
The distributed game does not need access to GitHub.

## Checks

Use uv and Godot 4.7.2. uv selects Python from `.python-version`. The
same pytest suite runs locally and in CI:

```sh
uv run --locked pytest
```

`scripts/check.sh` is a thin compatibility wrapper around the same
invocation. The Python tools are a non-packaged uv project. Commit `uv.lock`
with any dependency change. Godot consumers only use the contract files.

The schema checker uses a local reference registry and verifies the schemas,
catalog metadata, enums, fields, commands and rejection codes against each
other. The binding checker verifies RPC declarations, annotations, node paths,
handler hooks and consumer independence. Python orchestrates the standalone
Godot probe in an isolated temporary project: it checks the contract script
constants, signals, method signatures and RPC hook dispatch against the
catalog. See [docs/testing.md](docs/testing.md) for the coverage map.
Consumer integration tests remain in the consumer repositories and exercise
the actual RPC endpoints, authorization, gameplay and network behavior.
