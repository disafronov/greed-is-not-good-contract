# Greed Is (Not) Good protocol contract

This package contains the version 3 [client/server protocol](docs/protocol.md),
Draft 2020-12 schemas, conformance vectors and shared Godot RPC bindings.
The normative baseline comes from monorepo PR #236. The contract release tag
identifies the published files and the wire version identifies message
compatibility.

Consumers mount the repository as a Git submodule at
`addons/greed_contract` and pin the commit of a published release. The shared
GDScript declares RPCs and dispatches to consumer hooks. The server owns
projection building, authorization, game rules and state. The client owns
connection handling, snapshot application and presentation.

Read access to the contract is required for source checkouts and CI builds.
A build can fetch it using read-only credentials configured in CI secrets.
The distributed game does not need access to GitHub.

## Checks

Use uv and Godot 4.7.2. The same command runs locally and in CI:

```sh
uv run --locked ./scripts/check.sh
```

The Python tools are a non-packaged uv project. Commit `uv.lock` with any
dependency change. Godot consumers only use the contract files.

The schema checker uses a local reference registry. The binding check imports
the addon in an isolated scratch Godot project. Consumer integration tests
exercise the actual RPC endpoints and rejection behavior.
