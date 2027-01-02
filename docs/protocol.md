# Client / server protocol

This document is the normative wire contract between the dedicated server and
every graphical or headless client. It defines the protocol that existed at
audit revision `c07e1c6d40aa03c403311a8c3bf114e5062f4bca` (previous architecture
audit: #157). Game rules live in [the standalone rules](https://github.com/disafronov/greed-is-not-good/blob/9b6adb03356ac32228d16e9a893183db52c01c8a/docs/rules.md) and
[the mod rules](https://github.com/disafronov/greed-is-not-good/blob/9b6adb03356ac32228d16e9a893183db52c01c8a/docs/mod.md); this document never changes a rule. Working notes about
process launch and test commands live in
[Server and client processes](https://github.com/disafronov/greed-is-not-good/blob/9b6adb03356ac32228d16e9a893183db52c01c8a/docs/wip/server-client.md).

The key words MUST, MUST NOT, SHOULD, SHOULD NOT and MAY are used as in
RFC 2119. "Normative contract" below means the logical messages, identifiers,
field shapes, directions, authority, reliability, visibility and lifecycle
rules. "Godot binding" means the concrete Godot 4.7 encoding of those messages
through `WebSocketMultiplayerPeer`, `SceneMultiplayer`, RPC annotations and
`NodePath` dispatch. The binding is normative only where this document says
so; Godot's internal packet bytes and transport framing are not part of this
contract.

Machine-readable material lives next to this file:

- `docs/protocol/schemas/*.schema.json` - JSON Schema (draft 2020-12) for every
  wire snapshot, command request and command result.
- `docs/protocol/vectors/catalog.json` - pinned constants, enums, field lists,
  RPC declarations, rejection codes, limits, root schema mapping and the
  semantic-only reject allowlist.
- `docs/protocol/vectors/vectors.json` - positive and negative conformance
  vectors.
- `docs/protocol/vectors/catalog.schema.json` and `vectors.schema.json` -
  Draft 2020-12 JSON Schemas for the catalog and conformance vector documents.
- `tests/` - independent draft 2020-12 schema, catalog, vector and static
  GDScript checks run by `make python` with pinned dependencies; they need no
  Godot runtime.
- `tests/godot/test_contract.gd` - native Godot checks of the shipped bindings,
  run by `make godot`.

## Status and normative language

- The server is authoritative. A client MUST NEVER create, restore or run the
  authoritative engine over the network path; it applies published snapshots
  and sends explicit requests.
- Every value on the wire is a Godot `Variant` sent through RPC. JSON examples
  and schemas describe the logical value and its type; they do not prescribe
  JSON text framing on the socket. StringName values in GDScript are converted
  to `String` before they enter a snapshot; a request `kind` and result
  `kind`/`code` may be received as `String` or `StringName` by the Godot
  binding, but the logical wire type is `string`.
- Integer fields are logical integers. The Godot binding carries them as
  `TYPE_INT` and the strict validator rejects every other Variant type,
  including an integral float, for every snapshot, command and result field.
- A field listed as optional MUST be absent when it has no value. The protocol
  never uses `null` for an optional field except `looter.fall_line`, which is
  explicitly `null` or a line position.
- Unknown top-level envelope fields are forbidden. Underscore-prefixed fields
  (`_actor`, `_auto`) and any other server-internal field MUST NOT be sent by a
  client.

## Transport and Godot binding

### Network endpoints and node paths

Both entry points use the same network node layout:

| Node path | Contract script | Client script | Server script |
| --- | --- | --- | --- |
| `Game` | - | `game/client/game.gd` | `game/server/server_main.gd` |
| `Game/Network` | - | `game/client/network/client_network.gd` | transport host only |
| `Game/Network/Lobby` | `addons/common/contract/lobby_contract.gd` | `game/client/network/client_lobby.gd` | `game/server/server_lobby.gd` |
| `Game/Network/MatchSession` | `addons/common/contract/match_session_contract.gd` | `game/client/network/client_match_session.gd` | `game/server/server_match_session.gd` |

The relative paths are constants in
`addons/common/contract/network_paths.gd`:

- `Game/Network/Lobby` and `Game/Network/MatchSession` are absolute RPC targets.
- From `Game/Network`: `Lobby`, `MatchSession`.
- From a sibling of `Network`: `Network/Lobby`, `Network/MatchSession`.
- From a sibling child of `Network`: `../Lobby`, `../MatchSession`.
- From the lobby: `../MatchSession`; from the match session: `../Lobby`.

The client entry scene adds `LocalServer`, `StartScreen`, `LobbyScreen` and
`MatchScreen` nodes that are never RPC targets. The dedicated server entry
scene contains only `Game`, `Network`, `Lobby` and `MatchSession`.

### WebSocket transport

- Both ends use Godot `WebSocketMultiplayerPeer`. Desktop, Web, Android and
  the headless server use the same WebSocket protocol. ENet and raw UDP are not
  part of the contract.
- The dedicated server listens on `--port` (default `9999`), binds `*`, and
  speaks plain `ws://` unless both `--tls-cert` and `--tls-key` are given, in
  which case it listens with `wss://`. TLS uses normal certificate and
  hostname verification; certificate verification is never disabled.
- The client dials `ws://<host>:<port>` for a bare or `ws://` address and
  `wss://<host>:<port>` for an explicit `wss://` address. The separate port
  field owns the port. `GREED_TLS_CA` names an optional native CA file; a Web
  export always uses the browser trust store.
- `--max-clients` (default `4`) is the server admission limit for transport
  peers. The server refuses new handshakes once capacity is reached and
  disconnects an excess peer before application hooks run. The peer limit is a
  server admission rule, not a game rule; the lobby itself also caps seats at
  four.
- The server prints `SERVER_READY port=<port> pid=<pid>` after binding; TLS adds
  `tls=1` and a fixed match seed adds `seed=<int>`. The optional ready file and
  the `--parent-pid` / `--parent-watch` lifecycle flags are process-launcher
  contracts, not RPC messages.

### RPC binding rules

- Client-to-server RPC methods use `@rpc("any_peer", "call_remote", "reliable")`.
- Server-to-client RPC methods use `@rpc("authority", "call_remote", "reliable")`.
- All RPCs use channel `0` (the Godot default omitted by the annotations) and
  the `reliable` transfer mode. Reliable ordering on that channel is part of
  the observable contract: a server MUST NOT rely on a later snapshot arriving
  before an earlier one.
- `call_remote` means the method is not executed locally by the caller. The
  client sends with `rpc_id(1, method, ...)`; the server sends with
  `rpc_id(peer_id, method, ...)`. The server peer id is `1`. Client peer ids
  are assigned by Godot and are positive distinct integers greater than 1.
- Direct calls used by unit tests and server-side callers enter the same
  contract hook with sender id `0`. That is a test binding, not a wire sender.
- RPC names, parameter order, parameter types and NodePaths are part of the
  contract. Changing any of them is a wire incompatibility and requires a
  schema version change.

### Contract signals (client-local)

The contract scripts declare local signals; none is sent over the wire.

| Contract | Signal | Meaning |
| --- | --- | --- |
| Lobby | `state_changed()` | Applied lobby snapshot changed local state. |
| Lobby | `chat_changed()` | Applied chat journal or local notice changed. |
| Lobby | `rejected(reason: String)` | Local join rejection display text. |
| MatchSession | `state_changed()` | Applied snapshot or local end changed state. |
| MatchSession | `chat_changed()` | Chat view or local command notice changed. |
| MatchSession | `command_resolved(result: Dictionary)` | Accepted/rejected result correlated to a request. |
| MatchSession | `snapshot_rejected(reason: String)` | Received snapshot failed local schema validation; state unchanged. |
| MatchSession | `command_outcome(request_id: int, outcome: StringName, result: Dictionary)` | Terminal outcome `accepted`, `rejected` or `unknown`. |

`ClientNetwork` additionally emits `connected_to_server`, `connection_failed`,
`server_disconnected` and `connection_status_changed` for local transport
state.

## Authentication and admission

### SceneMultiplayer handshake

Every transport peer completes Godot's native `SceneMultiplayer`
authentication handshake before normal RPCs are accepted.

- The client installs `auth_callback`, sets `auth_timeout = 5.0` seconds and
  answers `peer_authenticating` by sending the per-install identity token from
  `PlayerIdentity` with `send_auth`, then `complete_auth`.
- The handshake payload is the raw UTF-8 bytes of one identity token. It MUST
  be non-empty, valid UTF-8, and at most `256` bytes. `PeerAuthentication.encode`
  returns an empty payload for an empty or oversized token; the client closes
  the connection immediately with a diagnostic instead of waiting for the
  timeout.
- The server's `auth_callback` decodes the payload. Empty, oversized or invalid
  UTF-8 payloads terminate the handshake; a malformed payload permanently
  rejects that handshake, so a later valid payload in the same frame cannot
  authenticate the peer. A peer that does not complete authentication loses
  the connection after the timeout and never reaches an RPC.
- A valid token is bound by the server to the transport peer id. It is never
  broadcast, never stored in a lobby or match snapshot, and is erased when the
  peer disconnects.
- The token is a self-issued seat and reconnect capability, not an account
  credential or administrator token. There is no account system, password or
  shared secret. Anyone may join an open lobby with a new token. TLS protects
  the token in transit; the handshake binds token possession; seat checks
  authorize every action.

### Admission and seat identity

- `request_join` carries only the display name and the protocol schema
  version. The server reads the authenticated identity bound to the sender; a
  missing identity yields `reject_join` with code `invalid_peer`.
- The server rejects a peer id `<= 0` or `== 1` with `invalid_peer`.
- Pre-match, a new peer is seated if fewer than four seats are taken. The
  token is stored with the seat; joining a peer that already owns a seat
  republishes its snapshot and chat instead of adding a second seat.
- During an active match a new peer can only reclaim a reserved seat by its
  same identity token. A token matching one reserved seat whose old peer is no
  longer live moves the seat to the new peer without changing its seat color;
  multiple seats with the same token are `ambiguous_identity`; a live old peer
  is `identity_connected`; a match that cannot yet reclaim is
  `seat_not_restored`; no seat for the token is `match_started`.
- Four clients on one machine MUST use distinct identity tokens. A token that
  matches several seats is refused as ambiguous, and a token whose seat is
  still connected cannot take it over.

## RPC catalog

All thirteen methods are declared in the two contract scripts. Signatures,
annotations and hooks are pinned in
`docs/protocol/vectors/catalog.json`. Node paths refer to
`Game/Network/Lobby` and `Game/Network/MatchSession`.

| Method | Node | Direction | Annotation mode | Signature | Handler hook |
| --- | --- | --- | --- | --- | --- |
| `request_join` | Lobby | client to server | `any_peer` | `(player_name: String, protocol_version: int = -1) -> void` | `_handle_request_join` |
| `request_lobby_ready` | Lobby | client to server | `any_peer` | `(is_ready: bool, config_revision: int, lobby_cycle: int) -> void` | `_handle_request_lobby_ready` |
| `request_setting` | Lobby | client to server | `any_peer` | `(option: String, value: Variant, lobby_cycle: int) -> void` | `_handle_request_setting` |
| `request_finish_match` | Lobby | client to server | `any_peer` | `(match_id: int) -> void` | `_handle_request_finish_match` |
| `request_abort_match` | Lobby | client to server | `any_peer` | `(match_id: int) -> void` | `_handle_request_abort_match` |
| `request_chat` | Lobby | client to server | `any_peer` | `(text: String) -> void` | `_handle_request_chat` |
| `apply_lobby_snapshot` | Lobby | server to client | `authority` | `(snapshot: Dictionary) -> void` | `_handle_apply_lobby_snapshot` |
| `apply_chat` | Lobby | server to client | `authority` | `(entries: Array) -> void` | `_handle_apply_chat` |
| `reject_join` | Lobby | server to client | `authority` | `(code: String, reason: String) -> void` | `_handle_reject_join` |
| `submit_command` | MatchSession | client to server | `any_peer` | `(command: Variant) -> void` | `_handle_submit_command` |
| `apply_snapshot` | MatchSession | server to client | `authority` | `(snapshot: Dictionary) -> void` | `_handle_apply_snapshot` |
| `end_match` | MatchSession | server to client | `authority` | `() -> void` | `_handle_end_match` |
| `command_result` | MatchSession | server to client | `authority` | `(result: Dictionary) -> void` | `_handle_command_result` |

Every row is `call_remote`, `reliable`, channel `0`. There is no other RPC
surface. The server never calls a client method other than these six
server-to-client methods, and a client never calls a server method other than
these seven client-to-server methods.

## Message schema index

The schemas describe the complete nested wire shapes. `common.schema.json`
defines shared enums (`color`, `optionalColor`, `direction`, `monster`,
`cubeType`, `fragmentKind`, `defeatReason`), integer enums (`controlPhase`,
`rollReason`, `rollReasonOrNone`, `rerollPolicy`), positions, fragments,
targets, command argument shapes and `availableAction`.

| Schema | Used by | Root shape |
| --- | --- | --- |
| `match_settings.schema.json` | `lobby_snapshot.match_config`, `MatchConfig` | Object, five fields, `schema_version = 4`. |
| `lobby_snapshot.schema.json` | `apply_lobby_snapshot` argument | Exact nine-field object, `schema_version = 4`. |
| `chat_entry.schema.json` | One item of the chat journal | Exact six-field object. |
| `chat_journal.schema.json` | `apply_chat` argument | Array of at most fifty entries. |
| `seat.schema.json` | One item of `match_snapshot.seats` | Exact three-field object. |
| `table_snapshot.schema.json` | `match_snapshot.table` | Open table object: board, looters, level, turn, gold, artifacts. |
| `match_control.schema.json` | `match_snapshot.control` | Recipient-filtered control with thirty-six required and two optional keys. |
| `match_snapshot.schema.json` | `apply_snapshot` argument | Exact eight-field object, `schema_version = 4`. |
| `command_request.schema.json` | `submit_command` argument | Flat command envelope, one of twenty kind variants. |
| `command_result.schema.json` | `command_result` argument | Exact seven-field acknowledgement. |

## Lobby protocol

### Lobby snapshot

`apply_lobby_snapshot(snapshot)` publishes one authoritative photograph. The
fields are exactly those in `LOBBY_CONTRACT.SNAPSHOT_FIELDS`; the complete
shape is `docs/protocol/schemas/lobby_snapshot.schema.json`.

| Field | Type | Semantics |
| --- | --- | --- |
| `schema_version` | int, `4` | Snapshot schema. A missing, fractional, non-integral or non-4 value is rejected before mutation. |
| `revision` | int >= 0 | Monotonic lobby photograph counter; bumped by every roster, readiness or configuration change. |
| `config_revision` | int >= 0 | Bumped only by an actual configuration change. Readiness confirms this value. |
| `lobby_cycle` | int >= 0 | Preparation cycle counter; bumped when a match starts or the players return to the lobby. |
| `player_ids` | array[int] | Sorted ascending unique seated peer ids; at most four. |
| `ready_player_ids` | array[int] | Sorted ascending unique subset of `player_ids` that confirmed the current `config_revision` and `lobby_cycle`. |
| `player_names` | map[peer_id]string | One display name per seated peer id, normalized by the server: trimmed, empty replaced by the localized default, at most 24 characters. The Godot binding carries keys as `int`; JSON vectors carry decimal string keys. |
| `match_config` | object | Public settings snapshot described below. |
| `locked_options` | array[string] | Options the server holds fixed; every entry is a supported option name. |

The server starts an empty lobby with `revision = config_revision =
lobby_cycle = 1` and no players. It never occupies a seat. `player_tokens` and
any other identity state MUST NOT appear in a snapshot.

### Settings snapshot and lobby settings

`match_config` and the standalone `MatchConfig` snapshot share
[schema `match_settings.schema.json`](protocol/schemas/match_settings.schema.json):

| Field | Type | Accepted values |
| --- | --- | --- |
| `schema_version` | int, `4` | Exact schema version. |
| `difficulty_sides` | int | One of `4`, `6`, `8`, `10`, `12`, `20`. |
| `fragile_t` | bool | `true` or `false`. |
| `victory_artifact_target` | int >= -1 | `-1` means unconfigured; tests may set values >= 0. |
| `level_threat_counts` | map[level]map[kind]int | Level key is a canonical positive decimal string; threat kind is one of `worm`, `abomination`, `straight_fissure`, `diagonal_fissure`, `instability_point`; count is an integer >= 0. |

`request_setting(option, value, lobby_cycle)` accepts only:

| Option | Value type | Accepted values | Stored property |
| --- | --- | --- | --- |
| `difficulty` | integral int | `4`, `6`, `8`, `10`, `12`, `20`; an integral float such as `8.0` is accepted currently | `difficulty_sides` |
| `fragile_t` | bool | `true`, `false` | `fragile_t` |
| `level_threat_counts` | dictionary | Level -> threat kind -> non-negative integer | `level_threat_counts` |

Rules for `request_setting`:

- The sender MUST be seated; the request is ignored while a match is active,
  when the sender is not seated, when `lobby_cycle` is not the current lobby
  cycle, or when the option is locked.
- An unknown option, a legacy rule-set option, a wrong type, an unsupported
  value, or a repeated current value is ignored. Configuration, revisions and
  readiness stay unchanged.
- Only an actual change updates the configuration, increments
  `config_revision` and `revision`, clears every readiness confirmation, posts
  one system notice and broadcasts the new lobby snapshot.
- `locked_options` values are not editable; an attempted change is ignored and
  the sender receives a snapshot republish.
- `option_editable` is presentation gating only; the server validates every
  value independently.

### Chat journal

The server owns one journal for the whole session: lobby, every match, results
and rematch. `apply_chat(entries)` always sends the complete journal, never a
delta.

| Field | Type | Semantics |
| --- | --- | --- |
| `sequence` | int >= 1 | Monotonic per server process; starts at 1 for the first appended line and never resets during the process. |
| `timestamp` | int >= 0 | UTC Unix seconds assigned once at authoritative append. |
| `author` | string, 1..24 chars | Seated player's normalized display name, or the reserved system author `Система`. |
| `text` | string, 1..500 chars | Trimmed and truncated to 500 characters by the server; an empty message is not appended. |
| `system` | bool | `true` for server-owned notices, `false` for player chat. |
| `color` | string | `""` for system entries and lobby player lines; the author's seat color during an active match player line. |

- The journal is bounded to 50 entries; the oldest entries are dropped. A full
  journal rebroadcast therefore stays bounded.
- A player line uses the peer mapping for authorship; a client never supplies
  its own author string.
- System notice wording is server-localized display text and may change
  independently of the protocol. The reserved author marker `Система` and the
  `system` flag are protocol values.
- The journal survives reconnects and match transitions; a late joiner or
  reclaimed seat receives the full current journal after its lobby snapshot.

### Join, readiness and lobby lifecycle

- The client sends `request_join(player_name, protocol_version)` after the
  transport authentication completes. `protocol_version` is the client schema
  version (`4`). A mismatch is answered with `reject_join` code
  `unsupported_version`.
- A successful join seats the peer (or republishes an already seated peer),
  posts a system notice, broadcasts the lobby snapshot and sends the full chat
  journal to the joining peer.
- `request_lobby_ready(is_ready, config_revision, lobby_cycle)` requires a
  seated peer, no active match, the exact current `config_revision` and
  `lobby_cycle`, and an actual state change. A stale or repeated confirmation
  is ignored. An accepted confirmation bumps `revision` and publishes the
  lobby; when all four seated and connected players are ready for the same
  revision and cycle, the server starts the match atomically.
- The server starts a match only with exactly four seated players and all four
  ready for the same configuration revision and cycle. There is no start
  command, handshake authority or administrator. Start validation and match
  creation happen before lobby mutation; a rejected start leaves the
  preparation cycle intact and posts a system notice.
- On an accepted start, the server resets readiness, increments `lobby_cycle`
  and `revision`, publishes the new lobby snapshot first, then publishes the
  first match snapshot, so every peer observes the new cycle before the first
  match state of the same transition.
- `request_finish_match(match_id)` requires a seated sender, matching current
  match identity and a finished match; it ends the finished match, publishes
  `end_match` to clients and returns everyone to a new lobby cycle.
- `request_abort_match(match_id)` requires a seated sender, matching current
  match identity and a paused match; it ends the match without victory or
  defeat and returns everyone to a new lobby cycle.
- A disconnect before or outside an active match removes the seat and
  publishes the lobby. During an active unfinished match the seat stays
  reserved, the match enters the waiting list and pauses, and only a matching
  identity token can reclaim it. A finished match releases its seats on
  disconnect; when the last seat is released, the empty-match release window
  still opens the lobby for a new group.
- If every reserved seat is in the match waiting list, the server arms a
  confirmed two-minute (120 second) release window bound to the match
  identity. A returning participant cancels it. At expiry the server rechecks
  the same match identity and the all-waiting list, ends the match without a
  result, frees every seat and publishes the opened lobby. The timer cannot end
  a later match.
- Lobby snapshots and chat are broadcast to every connected authenticated
  transport peer; seat-mutating requests require a seat. Match snapshots are
  sent only to seated peers.
- Reconnect attempts, backoff and attempt budget are client-local policy, not
  wire messages. The client branches only on `reject_join.code`; an unknown or
  empty code is terminal. The server does not send a separate acknowledgement
  to ignored lobby requests.

### Lobby error codes

`reject_join(code, reason)` is the only lobby error response. `code` is a
stable ASCII identifier; `reason` is server-localized display text and MUST
NOT be parsed for control flow.

| Code | Transient | Meaning |
| --- | --- | --- |
| `invalid_peer` | no | Invalid peer id or missing authenticated identity. |
| `lobby_full` | yes | Pre-match roster is still full while the previous connection is being processed. |
| `seat_unavailable` | no | The seat could not be added. |
| `match_started` | no | No reserved seat exists for this identity during an active match. |
| `ambiguous_identity` | no | The identity token matches several reserved seats. |
| `identity_connected` | yes | The old peer of this seat is still live at the server. |
| `seat_not_restored` | yes | The match could not reclaim the seat yet because its disconnect processing lagged. |
| `unsupported_version` | no | `request_join.protocol_version` is not the current schema version. |

Transient codes only absorb a rejection while the client's bounded reconnect
schedule is active; an explicit user join is rejected immediately even with a
transient code. A transient rejection never seats the peer, so only the
existing live seat can control its character until the server processes the
old disconnect.

## Match protocol

### Match snapshot and visibility

`apply_snapshot(snapshot)` sends one snapshot per recipient. It is never
broadcast identically to every seat: `control` is built for the recipient's
color. Fields are exactly those in
`MATCH_SESSION_CONTRACT.SNAPSHOT_FIELDS`; the shape is
[schema `match_snapshot.schema.json`](protocol/schemas/match_snapshot.schema.json).

| Field | Type | Visibility and semantics |
| --- | --- | --- |
| `schema_version` | int, `4` | Missing, fractional or non-4 snapshot is rejected locally before state mutation and emits `snapshot_rejected`. |
| `table` | object | The open table shared by every recipient: `GameState.to_open_snapshot()` mapped through the public projection. It never contains RNG state, the ordered draw pile, reserved reserves or engine events. |
| `match_id` | int >= 1 | Session-unique authoritative match identity, assigned from the server's monotonic counter and never reused. It survives `_clear` so an old-match command cannot match a rematch. |
| `state_revision` | int >= 0 | Authoritative gameplay state revision of this match. It advances when an applied command attempt actually mutates the authoritative table, including deferred automatic consequences; repeated publishes do not advance it. It resets with a new match. |
| `local_color` | color | The recipient's seat color (`R`, `G`, `B` or `Y`). |
| `control` | object | Recipient-filtered control projection defined below. |
| `seats` | array[seat] | All seated records sorted by peer id ascending: `{peer_id, color, player_name}`. The four seats carry the distinct colors `R`, `G`, `B`, `Y` assigned at match start; a reclaimed seat keeps its color under its new peer id, so seat colors are not ordered by peer id. A disconnected reserved seat stays listed while the match is active. |
| `waiting` | array[int] | Sorted ascending unique peer ids of seated peers currently in the match waiting list (disconnected/paused). |

The server MUST NEVER send a full authoritative dump over the network. The
following server-internal values are forbidden from every snapshot:
`rng_state`, ordered `draw_pile`, `event_queue`, `fall_attack_triggers`,
`scramble_relit`, `key_start_owners`, `resume_play_after_reveal`,
`complete_turn_after_reveal`, `reveal_queue`, `fall_queue`, `scramble_queue`,
`pending_attacks`, `attack_chain_stack`, `identity_token`,
`token_fingerprint`, `identity_path`, `player_tokens` and any other token or
secret field. `dump_full` / `_host_match` exist only on the server for
diagnostics and tests.

### Open table snapshot

The table object is [schema
`table_snapshot.schema.json`](protocol/schemas/table_snapshot.schema.json). Its
six fields are `board`, `looters`, `level`, `turn`, `gold`, `artifacts`.

- `board.cells` is an array of non-empty cell objects with distinct positions
  sorted by canonical position key (`cell:<row>:<column>` /
  `line:<side>:<index>`). Each cell has
  `position` (cell or line position), sorted unique `occupants` colors, optional
  `tile` fragment (present when a floor fragment is placed) and optional
  `treasures` integer >= 1 (omitted when zero). A falling looter occupies a
  line-position board cell with no tile or treasure markers. Empty cells are
  omitted entirely.
- A fragment has exact fields `kind`, `rotation`, `is_armed`, `is_pit`,
  `has_key`, `monster`, `crumbling_variant`. `kind` is one of the eleven
  fragment kinds; `rotation` is 0..3; `monster` is `""`, `worm` or `abomination`.
- `looters` has exactly four entries (one per seat color, sorted by color
  string `B`, `G`, `R`, `Y`). Each entry has `color`, `stress >= 0`,
  `stress_limit >= 0`, `has_key` and `fall_line` (`null` or a line position).
  The spatial position of the pawn lives in the board cell's `occupants`, not
  in the looter entry.
- `level` has `number >= 1`, `gold_cap >= 0`, `initial_gold_cap >= 0` and
  `deck`. The deck has `draw_count >= 0` (only the size of the ordered draw
  pile), `discard_pile` (fragment array in pile order) and `initial_counts`
  (fragment kind -> integer >= 0). The ordered draw pile itself is never sent.
- `turn` has `round_queue` (`players`, `order`, `cursor`) and `round_number >=
  1`. `players` is the seat order (`R`, `G`, `B`, `Y`), `order` is the current
  round permutation of the players, and `cursor` is the current index into
  `order` (0..4). The legacy `order` / `current_index` alternative accepted by
  the local decoder is not emitted and is not a current wire shape.
- `gold` and `artifacts` are non-negative team resources.

### Control projection

The control object has exactly the thirty-six required fields in
`MATCH_CONTROL_PROJECTION.SNAPSHOT_FIELDS` plus the two optional fields
`pending_tile` and `pending_roll`. The optional fields are absent when the
recipient does not own that decision. The complete shape is
[schema `match_control.schema.json`](protocol/schemas/match_control.schema.json).

| Field | Type | Semantics |
| --- | --- | --- |
| `phase` | int enum 0..14 | Current decision phase, pinned below. |
| `active_color` | optional color | Color whose decision owns the phase, or `""` at `GAME_OVER`. |
| `roll_owner` | optional color | Color whose pending roll is being resolved, or `""`. |
| `roll_reason` | int `-1` or 0..7 | Roll reason enum, or `-1` when no roll is pending. |
| `roll_monster` | monster | Monster identity for a monster-attack roll context, else `""`. |
| `roll_color` | optional color | Roll owner projected from the running roll event, or `""`. |
| `can_end_turn` | bool | Whether the recipient may end the turn now. |
| `can_stay` | bool | Whether the recipient may stay now. |
| `can_resist_greed` | bool | Whether the recipient may resist Greed now. |
| `can_extra_move` | bool | Whether the recipient may buy an extra move now. |
| `victory_threshold` | int >= 0 | Effective published artifact target (`0` means unconfigured). |
| `initial_stress_limit` | int >= 0 | Starting stress limit (`4 * difficulty_sides`). |
| `recovery_can_give` | bool | Whether the acting recipient may hand a rest cube now. |
| `recovery_give_targets` | array[color] | Unique recipients available to the acting recipient. |
| `setup_index` | int >= 0 | Setup seat index. |
| `remaining_exits` | array[direction] | Unique remaining reveal exits, published only to the acting recipient when relevant. |
| `targets` | array[target] | Public legal target descriptors for this recipient. |
| `key_offers` | map[color]array[color] | Pass offers visible to the local key holder only (at most one giver key on the wire). |
| `claim_key_color` | optional color | Local recipient who may claim a key now, else `""`. |
| `key_pickup_decision` | optional color | Local recipient owing a key pickup decision, else `""`. |
| `attack_hits` | array[color] | Local recipient attack decisions in resolution order; duplicates may repeat for stacked hits. |
| `attack_hit_monsters` | array[monster] | Monster for each attack hit, same order. |
| `attack_monster` | monster | Current attack monster, else `""`. |
| `moved_this_turn` | bool | Whether the active looter moved this turn. |
| `recovery_order` | array[color] | Current rest round order. |
| `recovery_round` | int >= 1 | Current rest round number. |
| `recovery_heal` | map[color]int | Positive unrolled healing cube counts by color. |
| `recovery_develop` | map[color]int | Positive unrolled development cube counts by color. |
| `recovery_active_color` | optional color | Color whose rest turn is being resolved, else `""`. |
| `victory` | bool | Terminal victory flag. |
| `defeat_reason` | defeatReason | `""`, `isolated` or `stress_limit`. |
| `revision` | int >= 0 | Per-recipient projection counter; monotonically increases for that recipient viewer session. It is a presentation hint, never a command concurrency token. |
| `result_verdict` | string | Server-localized verdict sentence when `phase == GAME_OVER`, else `""`. |
| `result_summary` | string | Server-localized summary sentence when `phase == GAME_OVER`, else `""`. |
| `available_actions` | array[availableAction] | Server-derived legal action descriptors for this recipient (advisory; server revalidates every command). |
| `pending_tile_rotations` | array[int] | Unique selectable orientations 0..3 for the recipient's pending fragment; empty when the server orients the fragment or no choice exists. |
| `pending_tile` | fragment, optional | Present only for the recipient owning the pending fragment decision. |
| `pending_roll` | pendingRoll, optional | Present only for the recipient owning the pending roll decision. |

Visibility filtering is mandatory: `pending_tile` and `pending_roll` MUST be
omitted (not null) for non-owning recipients; `targets`, `available_actions`
and `pending_tile_rotations` are built only from the local recipient's legal
choices; `remaining_exits` and `recovery_give_targets` are published only to
the acting recipient; `key_offers` contains only the local holder's offers;
`claim_key_color` and `key_pickup_decision` name only the local recipient;
`attack_hits` and `attack_hit_monsters` are published only to the local
attacker. Public fields (`phase`, `active_color`, `roll_owner`, `roll_reason`,
`roll_monster`, `roll_color`, flags for the local seat, thresholds, rest counts
and order, victory/defeat facts, result text) may be seen by every seat. Raw
queues, continuations, triggers and other server internals are never
projected.

A target object always has `position`; it may also carry `charge` (bool),
`exit` (direction), `direction` (direction), `rotation` (int 0..3) and
`rotations` (unique array of int 0..3). Server enrichment adds `rotation` and
`rotations` to rotation/exit/replacement targets; replacement targets publish
the orientation the engine will use and their command remains position-only.

An available action has exact keys `kind` (command kind enum), `arguments`
(object matching that kind's argument shape), optional `note` (non-empty
string) and optional `rotation_options` (unique array of int 0..3). Actions are
server-published descriptors; a client can submit an action's kind and
arguments with its observation binding, but the authoritative server validates
the command again.

A pending roll has `spec` (`actor` color, `dice_count >= 1`, `sides` in the
difficulty set, `reason` 0..7, `context`, `reroll_policy` 0 or 1), `dice` (at
least one die `{raw, sides, rerolled, effective}`), `sum >= 0`, `resolved`,
`confirmed` and `can_reroll`. `context` contains only public roll facts:
optional `monster`, `end_turn`, `position` and `type` (`heal` or `develop`).
Effective die values are published by the server; the client never derives
reroll rules.

### Command request envelope

`submit_command(command)` accepts a dictionary with flat envelope and argument
fields. Required correlation fields are `match_id`, `state_revision`,
`request_id` and `kind` (`COMMAND_CATALOG.REQUEST_FIELDS`). The complete shape
is [schema `command_request.schema.json`](protocol/schemas/command_request.schema.json).

- `match_id` is an integer, normally the observed live match identity.
- `state_revision` is an integer `>= 0`, normally the observed authoritative
  revision.
- `request_id` MUST be a positive integer (`TYPE_INT > 0`) for a network
  request. The client uses a monotonic client-process counter and never reuses
  an id. A request without a usable positive id is rejected as
  `invalid_command` and receives no `command_result` RPC response.
- `kind` is one of the twenty command kinds. The command arguments are flat on
  the same dictionary; the required arguments and their types are pinned by
  the command table below and by the command request schema.
- The underscore-prefixed fields `_actor` and `_auto` are server-internal. They
  are not part of the wire contract and MUST NOT be sent. The server uses the
  authenticated seat color as the actor; it does not trust a client-supplied
  actor.
- A command request with any unknown field, wrong type, unknown enum value,
  missing required argument or out-of-range argument is not conforming. The
  server validates the complete shape and rejects every malformed form
  atomically as `invalid_command` before any authoritative mutation.

Command validation and result codes proceed in this order:

1. Extract readable correlation metadata (`request_id` only if a positive
   integer, `match_id` if integer, `kind` if string) for the response.
2. A network request without a usable positive `request_id` yields
   `invalid_command` with `request_id = 0`; the RPC handler sends no response
   for such a request.
3. No active match yields `no_active_match`.
4. The active match identity and, for a confirmed seated sender, the current
   authoritative `state_revision` are recorded in the result.
5. A paused match yields `match_paused`, even for a seated sender.
6. A non-dictionary request yields `invalid_command`.
7. `match_id` or `state_revision` wrong type, a present non-positive or
   non-integer `request_id`, a missing required `request_id`, or a missing,
   empty or non-string `kind` yields `invalid_command`.
8. `match_id` differing from the live authoritative match yields
   `stale_match` (the original requested id is echoed back).
9. A sender that is not a confirmed seat yields `not_seated`.
10. `state_revision` differing from the current authoritative value yields
    `stale_revision`.
11. An unsupported `kind` yields `invalid_command`.
12. Otherwise the engine applies the command and the result is either
    `accepted` with code `accepted` or `engine_rejected`. `engine_rejected` is
    the only non-atomic rejection: the engine may still have advanced a
    deferred stage or recorded pending decision state before rejecting, so it
    may republish the control and its result `state_revision` is the actual
    post-processing revision.

Steps 1-11 reject atomically: the authoritative state, `state_revision` and
published snapshots remain unchanged. A seated command that reaches the engine
publishes the resulting snapshot before its `command_result` is sent. A
command rejected during steps 1-11 produces only the result, with no snapshot
rebroadcast. The contract test asserts immutability for every rejection code
other than `engine_rejected`; the focused server test
`test_engine_rejected_command_may_advance_deferred_stage` pins the documented
`engine_rejected` exception.

### Command result envelope

`command_result(result)` has exactly the seven fields in
`COMMAND_CATALOG.RESULT_FIELDS`; the shape is
[schema `command_result.schema.json`](protocol/schemas/command_result.schema.json).

| Field | Type | Semantics |
| --- | --- | --- |
| `match_id` | int >= 0 | Echo of the requested match identity, or `0` when missing/non-integer. |
| `authoritative_match_id` | int >= 0 | Live authoritative match id when a match exists, else `0`. |
| `request_id` | int >= 1 on the wire | Echoed positive correlation id. The wire sends a result only for a usable positive id; the base helper defaults to `0` for malformed direct calls. |
| `kind` | string | Echoed command kind when safely readable, else `""`; for an accepted result it is one of the twenty command kinds. |
| `accepted` | bool | `true` only when the engine accepted the command. |
| `code` | string enum | One of the eight `CommandRejection` codes below. `accepted == true` requires code `accepted`; `accepted == false` requires a code other than `accepted`. |
| `state_revision` | int >= 0 | Revision of the authoritative match disclosed only to a confirmed seated sender on an active match; otherwise `0`. For a seated request it is the current or post-processing authoritative revision, never the client's requested stale value. |

`command_result` is sent only to the requester, reliably. The client accepts
it only when `request_id` matches an actually transmitted outstanding request,
`result.match_id` equals the pending request's requested match id and the
normalized `kind` equals the pending request's kind. Wrong-match, mismatched
kind, duplicate, obsolete or unsolicited results are ignored. The client
tracks each transmitted request as `pending`, then `accepted` or `rejected`;
a match change, match end or disconnect turns unresolved pending requests into
`unknown`, never into a synthetic acceptance or rejection. A locally rejected
command (no match, blocked input, wrong input owner) or failed transmission
never becomes a wire request. A rejected authoritative result adds a local
system notice using the machine `code`; the server does not send a separate
chat notice for it.

### Gameplay command catalog

The complete command kind list, in stable presentation order, is
`COMMAND_CATALOG.KINDS`. The documentation strings and phase descriptions in
`COMMAND_CATALOG.entries()` are pinned in the catalog vectors.

| Kind | Wire arguments | Phases |
| --- | --- | --- |
| `move` | `position` cell position; optional `charge` bool | `PLAY`, `PLAY_GREED`, `PLAY_EXTRA_MOVE` |
| `stay` | none | `PLAY` |
| `replace_fragment` | `position` cell position | `PLAY_CHOOSE_REPLACEMENT` |
| `extra_move` | none | `PLAY`, `PLAY_EXTRA_MOVE_CHOICE` |
| `end_turn` | none | `PLAY`, `PLAY_EXTRA_MOVE_CHOICE`, `PLAY_EXTRA_MOVE` |
| `place_turn_tile` | `exit` direction; `rotation` int 0..3; optional `position` cell | `PLAY_REVEAL_EXIT` |
| `place_start` | `position` cell position; `rotation` int 0..3 | `SETUP_PLACE_START` |
| `place_setup_tile` | `exit` direction; `rotation` int 0..3; optional `position` cell | `SETUP_REVEAL_EXIT` |
| `choose_fall_line` | `position` line position | `PLAY_CHOOSE_FALL_LINE` |
| `choose_fall_landing` | `position` cell position | `PLAY_FALL_LANDING` |
| `scramble` | `position` cell position | `PLAY_SCRAMBLE` |
| `place_fall_tile` | `position` cell position; `rotation` int 0..3 | `PLAY_FALL_PLACE_TILE` |
| `claim_key` | none | key pickup decision |
| `decline_key` | none | key pickup decision |
| `pass_key` | `recipient` color | key pass offer |
| `resist_greed` | none | `PLAY_GREED`, `PLAY_EXTRA_MOVE` |
| `confirm_roll` | none | local pending roll |
| `reroll_die` | `index` integer >= 0 | local pending roll |
| `give_recovery_cube` | `type` `heal` or `develop`; `target` color | `RECOVERY` |
| `roll_recovery_cube` | `type` `heal` or `develop` | `RECOVERY` |

The optional `position` on `place_setup_tile` and `place_turn_tile` is
published in `available_actions.arguments` for client rendering and is
ignored by the authoritative handler; the command documentation lists only
`exit` and `rotation`. The strict schema accepts the optional published
position so an unchanged published action remains valid. `place_fall_tile`
carries `position` and `rotation` as documented even though the engine uses
the stored landing position.

### Match lifecycle and event order

1. With four ready connected players for the same `config_revision` and
   `lobby_cycle`, the lobby validates the snapshot and creates the match
   atomically. A rejected creation leaves the lobby cycle and readiness
   untouched and posts a system notice.
2. The server assigns colors `R`, `G`, `B`, `Y` to the four seated peer ids in
   sorted peer-id order once at match creation. `match_id` increments from the
   server's monotonic match counter; `state_revision` starts at 0 for the new
   match.
3. The server publishes the new lobby snapshot first, then the first match
   snapshot to every seated peer. Every subsequent command publishes per-
   recipient snapshots and the requester's result.
4. A disconnected seat during an unfinished active match stays reserved, is
   added to `waiting` and pauses the match (`is_paused()`); every recipient's
   snapshot carries the waiting list. Remaining players may abort a paused
   match with the current `match_id`.
5. Reclaiming a reserved seat with the same identity token requires the match
   to accept the rebind and the old peer to be gone; on success the lobby seat
   and match seat move together to the new peer id with the same color, a
   system notice is posted, and the reclaimed peer receives the restored
   private projection. A restored seat clears the pause when the waiting list
   becomes empty.
6. A finished match (`GAME_OVER`) may be returned to the lobby by any seated
   connected participant using the current `match_id`. A paused match may be
   aborted by any seated connected participant using the current `match_id`. A
   stale match id or a request in the wrong lifecycle state is ignored.
7. `finish_match` / `abort_match` sends `end_match` to clients and clears the
   match projection, then the lobby starts a new preparation cycle: readiness
   is cleared, `lobby_cycle` and `revision` increment, and a new lobby snapshot
   is published. Connected participants keep their seats and current
   configuration for a rematch; disconnected seats that never returned are
   dropped. A rematch requires a new readiness cycle.
8. The empty-match release window described in the lobby lifecycle ends a
   still-empty active match without victory or defeat after 120 seconds,
   clears all seats and publishes the open lobby.

## Errors and rejection behavior

### Command rejection codes

| Code | Meaning |
| --- | --- |
| `accepted` | The engine accepted the command. |
| `no_active_match` | No authoritative match exists. |
| `match_paused` | The match has at least one waiting seat. |
| `not_seated` | The sender is not a confirmed seat of the active match. |
| `stale_match` | The requested `match_id` is not the live match identity. |
| `stale_revision` | The requested `state_revision` does not match the current authoritative revision. |
| `invalid_command` | Malformed envelope, unsupported kind, or an envelope rejected before the engine. |
| `engine_rejected` | The envelope passed validation but the engine rejected the action for the current state. |

### Snapshot rejection and local errors

- Lobby snapshot validation failure emits the local `rejected(reason)` signal
  and leaves local lobby state untouched. The server does not send a separate
  snapshot error message; a rejected join is the only lobby error RPC.
- Match snapshot validation failure emits `snapshot_rejected(reason)` and
  leaves the current table, control, seats and waiting list untouched.
- Snapshot validation reason strings are local diagnostics, not protocol
  values. Clients MUST NOT parse them for control flow.
- `reject_join.reason` and `result_verdict` / `result_summary` are localized
  display text owned by the server; only the machine codes and flags are
  protocol identifiers.
- An ignored lobby request (for example a setting change with a stale cycle or
  an unsupported option) receives no protocol error response; the sender can
  observe the unchanged revision when the next snapshot arrives.

## Revisions and compatibility

### Revision fields

| Field | Scope | Meaning |
| --- | --- | --- |
| `lobby.revision` | Lobby snapshot | Changes on every lobby photograph change. |
| `lobby.config_revision` | Lobby snapshot | Changes only on an actual configuration change; readiness must name it. |
| `lobby.lobby_cycle` | Lobby snapshot | Changes when a preparation cycle starts or ends; late readiness from an older cycle is rejected. |
| `match.match_id` | Match snapshot and commands | Server-process-unique match identity; survives match cleanup so an old command cannot match a rematch. |
| `match.state_revision` | Match snapshot, command, result | Authoritative gameplay state revision within one match; resets to 0 when a new match is created. |
| `control.revision` | Control projection | Per-recipient projection counter within one viewer session; not an authoritative concurrency token. |
| `chat.sequence` | Chat entry | Monotonic per server process; not reset by lobby/match transitions. |
| `request_id` | Command request/result | Client-process monotonic positive correlation id; never reused. |

### Schema versioning

- One schema version, `4`, is shared by lobby snapshots, match snapshots,
  match settings snapshots and the standalone match configuration snapshot.
  `LobbyContract.SCHEMA_VERSION`, `MatchSessionContract.SCHEMA_VERSION`,
  `MatchSettingsProjection.SCHEMA_VERSION`, `MatchConfig.SCHEMA_VERSION` and
  `TurnMatch.SCHEMA_VERSION` all equal `4`.
- `request_join` carries the client's schema version as `protocol_version`
  (the concrete client sends `4`). A missing or different value is rejected
  with `reject_join` code `unsupported_version` before seating.
- A snapshot whose `schema_version` is missing, wrong type, fractional or not
  `4` is rejected before mutation. A legacy or unknown top-level field is
  rejected as well (the existing lobby/match validators enforce the exact
  top-level field set; the nested-field strictness is normative here and is
  enforced by the follow-up task).
- There is no backward compatibility with schema versions `2` and `3` or the
  removed original/mod legacy rule-set options. Legacy keys such as
  `mod_enabled`, `plus_mode`, `pathless` and similar options are rejected by
  lobby settings and settings-snapshot validation.
- An intentional incompatible change MUST bump the schema version, update the
  schemas and vectors, and keep the client and server on the same version. A
  message with an incompatible version is rejected explicitly; it is never
  reinterpreted or silently clamped.
- The contract lives in memory-level projections and contract scripts today;
  the later architecture stages may publish it as a versioned artifact
  repository, but the wire shapes, identifiers and version above are normative
  now.

### Migration to schema version 4

Schema version `4` makes two breaking changes to the per-seat table entry: the
rename described below and the removal of the legacy `candle_lit` boolean.
Illumination mechanics remain downstream and are not part of this contract. It
does not change gameplay rules or any other wire field. Historical names are
recorded here only for migration: the former `prisoners` array (schema
definition `prisoner`, Godot type `PrisonerProjection`, and
`MatchTableProjection.prisoners` / `prisoner(color)`) is now `looters` (schema
definition `looter`, Godot type `LooterProjection`, and
`MatchTableProjection.looters` / `looter(color)`), and the former `candle_lit`
boolean is removed.

- Clients MUST send `protocol_version = 4` in `request_join`, read
  `table.looters`, use `LooterProjection` and the renamed
  `MatchTableProjection` accessors, and omit `candle_lit` from looter
  projections. Snapshots with any other `schema_version`, including every
  version `3` snapshot, or with a legacy `candle_lit` field are rejected by the
  strict validator.
- Servers MUST emit `schema_version = 4` in lobby, match settings and match
  snapshots, emit the table field as `looters` without `candle_lit`, and answer
  `request_join` with `reject_join` code `unsupported_version` when a client
  sends `protocol_version = 3` or any other value other than `4`.
- Client and Server MUST be upgraded together through the existing contract
  release process by updating the pinned `common` submodule to the published
  release that carries schema version `4`; mixed schema versions are rejected
  explicitly and never reinterpreted.

## Pinned enum wire values

All enum values below are pinned in
`docs/protocol/vectors/catalog.json` and checked against the implementation
constants by `tests/unit/network/test_protocol_contract.gd`.

### Identifiers and vocabulary

| Enum | Wire values |
| --- | --- |
| Colors | `R`, `G`, `B`, `Y` (assigned once at match creation in initial sorted peer-id order; a reclaimed seat keeps its color). |
| Directions / fall lines | `north`, `east`, `south`, `west` (index 0..5 on a line). |
| Fragment kinds | `start`, `straight`, `t`, `cross`, `worm`, `abomination`, `straight_fissure`, `diagonal_fissure`, `instability_point`, `key`, `gate`. |
| Monster identity | `""`, `worm`, `abomination`. |
| Cube type | `heal`, `develop`. |
| Defeat reason | `""`, `isolated`, `stress_limit`. |
| Position area | `cell` (`area`, `row`, `column`), `line` (`area`, `side`, `index`). |
| Settings option | `difficulty`, `fragile_t`, `level_threat_counts`. |
| Difficulty die sides | `4`, `6`, `8`, `10`, `12`, `20`. |
| Configurable threat kinds | `worm`, `abomination`, `straight_fissure`, `diagonal_fissure`, `instability_point`. |
| System chat author | `Система` (UTF-8 literal, never localized). |

### Integer enums

`control.phase`:

| Name | Value |
| --- | --- |
| `SETUP_PLACE_START` | 0 |
| `SETUP_REVEAL_EXIT` | 1 |
| `PLAY` | 2 |
| `PLAY_REVEAL_EXIT` | 3 |
| `PLAY_EXTRA_MOVE_CHOICE` | 4 |
| `PLAY_EXTRA_MOVE` | 5 |
| `PLAY_CHOOSE_FALL_LINE` | 6 |
| `PLAY_FALL_LANDING` | 7 |
| `PLAY_FALL_PLACE_TILE` | 8 |
| `PLAY_SCRAMBLE` | 9 |
| `PLAY_CHOOSE_REPLACEMENT` | 10 |
| `RESOLVE_MONSTER_ATTACK` | 11 |
| `PLAY_GREED` | 12 |
| `RECOVERY` | 13 |
| `GAME_OVER` | 14 |

`roll_spec.reason`:

| Name | Value |
| --- | --- |
| `SCALE_CHECK` | 0 |
| `MONSTER_ATTACK` | 1 |
| `TREASURE_SEARCH` | 2 |
| `GREED_RESIST` | 3 |
| `RECOVERY_EFFECT` | 4 |
| `GOLD_CAP` | 5 |
| `TREASURE_PLACEMENT` | 6 |
| `TREASURE_PICKUP` | 7 |

`control.roll_reason` uses `-1` for no pending roll and the same `0..7`
values above when a roll is pending. `reroll_policy` is `ALLOWED = 0`,
`FORBIDDEN = 1`.

### Limits and constants

| Constant | Value |
| --- | --- |
| Schema version | `4` |
| Lobby players | a match starts with exactly `4` seated players; a lobby snapshot holds `0..4` entries. |
| Chat message length | `500` characters after server trim/truncation. |
| Chat journal | at most `50` entries; author at most `24` characters; timestamp is UTC Unix seconds. |
| Player display name | trimmed, at most `24` characters, empty normalized to the localized default. |
| Request outcomes retained by client | `64` settled records. |
| Authentication payload | `1..256` UTF-8 bytes, `5.0` second handshake timeout. |
| Server admission | default port `9999`, default `--max-clients 4`. |
| Empty-match release | `120.0` seconds assigned to the match identity. |
| Client reconnect | local policy: `5` attempts, `2.0` second delay; no wire message. |
| TLS trust-anchor environment variable | `GREED_TLS_CA`. |

## Conformance vectors

`docs/protocol/vectors/vectors.json` is the executable conformance suite for
this document. Each vector materializes from its named base (or own `payload`)
plus an RFC 7386 JSON Merge Patch, then has:

- `category`: `lobby_snapshot`, `match_settings`, `match_snapshot`,
  `chat_entry`, `chat_journal`, `command_result` or `command_request`.
- `normative`: required conforming behaviour (`accept` or `reject`).
- `current`: consumer conformance outcome after strict validation (#231).
  Entries that recorded the lenient c07e1c6d behaviour were updated to
  `reject` once the strict validator enforced them; every consumer now matches
  `normative`, and a positive vector is always accepted.
- For `command_request`, `current` means the server passed envelope validation
  (the result code is not `invalid_command`); `current_code` pins the observed
  result code in the controlled active-match fixture. `not_seated`,
  `stale_match` and `stale_revision` are valid request envelopes that the
  server rejects by correlation/authorization, so they are normative
  `accept` envelopes with those result codes.

The structural schema check is independent of Godot:
the pytest suite, run by `make prepare` and `make python` with pinned
`jsonschema==4.26.0` and `referencing==0.37.0` from the uv dev dependency group,
validates every schema document as draft 2020-12 after checking its untouched
published metadata and before assigning any synthetic local registry URI,
resolves every `$ref` against the local schema registry, and validates every
vector's materialized payload against its category schema, including vectors
that carry an authorization `peer_id` (authorization context never skips
structural validation). Payload-local semantic invariants from this document
are then applied to every structurally valid vector, including positive
vectors; known examples are ascending `player_ids`, ascending
`ready_player_ids`, the ready subset relation and `player_names` keys in lobby
snapshots, seat peer-id ordering and unique colors, waiting ordering and
seated subset, board-cell position uniqueness and ordering,
cell-occupant ordering, looters and round-queue ordering in match snapshots,
chat system markers and journal sequence order, and attack-hit monster
alignment. A normative `accept` vector must pass its schema and all semantic
invariants for its category. A normative `reject` vector must be rejected by
its schema, except for the exact allowlist in `catalog.json` under
`schema_validation.semantic_only_rejects`: currently the three `lobby_snapshot`
rejects `reject: ready player not seated`,
`reject: player_ids not ascending` and
`reject: ready_player_ids not ascending`, whose named semantic rules
`ready_player_ids_subset_of_player_ids`, `player_ids_sorted_ascending` and
`ready_player_ids_sorted_ascending` reject them. An unknown category, an
unexpected schema outcome, a stale or unknown allowlist entry, a positive
semantic-invariant violation or a failing semantic rule fails the check.
State-dependent authorization and gameplay decisions remain consumer
responsibilities and are not treated as payload-local semantic invariants.

`tests/unit/network/test_protocol_contract.gd` verifies:

- Every catalog constant, process limit, node path, enum value, field list,
  command documentation entry, rejection code and transient classification
  against the contract scripts, project scripts and both implementations'
  enum definitions.
- Every catalog RPC against the exact `@rpc` annotation, declaration and hook
  in the two contract scripts, and that both client and server scripts extend
  those contracts.
- Each schema's required fields and key enums against the contract constants
  and field lists.
- Every positive snapshot vector round-trips through the current decoders and
  projectors; every vector's current outcome matches the consumer
  implementation, and every positive command request is accepted by the
  controlled server fixture.
- Every command-request rejection other than the documented `engine_rejected`
  deferred-stage exception leaves `dump_full` and `state_revision` unchanged;
  `test_engine_rejected_command_may_advance_deferred_stage` in
  `test_server_match_session.gd` pins the exception.

The command-request immutability rule is therefore exact: `engine_rejected` is
the only rejection code exempt from the atomicity assertion, and the focused
test proves that the authoritative revision reported in the result is the
actual post-processing revision.

Existing unit and integration tests remain the runtime verification for the
rest of the behavior: `test_game_common`, `test_common_projections`,
`test_lobby_state`, `test_client_lobby`, `test_client_match_session`,
`test_server_lobby`, `test_server_match_session`,
`test_match_observation_boundary`, `test_control_projection_actions`,
`test_join_rejection`, `test_peer_authentication`, `test_client_network`,
`test_server_main`, `test_command_journal`, the targeted five-peer network
scenarios, TLS, capacity, local-server, scene and debug-UI smoke checks.

## Strict validation enforcement

The audit gaps recorded for revision c07e1c6d are closed by the strict
validator (#231):

1. `LobbyProjection.validate_snapshot` validates the complete lobby snapshot:
   nested match settings, field types and ranges, sorted unique peer ids,
   `ready_player_ids` as a seated subset, the `player_names` map keyed by
   seated int peer ids, normalized names and the supported locked options.
   `apply_snapshot` rejects a non-conforming snapshot before mutation and
   applies a conforming snapshot exactly as published, without coercion,
   truncation, deduplication or filtering.
2. `game/client/network/client_match_session.gd` validates the complete nested
   match snapshot: table, control (including pending decisions and all action
   and target shapes), seats, waiting list and recipient visibility. The
   client projection rejects a malformed snapshot before mutation, emits
   `snapshot_rejected` and leaves its previous state untouched.
3. The server validates every command request against the complete per-kind
   command schema before the engine runs: unknown and underscore-prefixed
   fields, wrong types, missing or out-of-range arguments and unknown enum
   values are rejected atomically as `invalid_command`. `normalize_command_result`
   enforces the full result envelope, including unknown codes, extra fields,
   invalid ranges and the `accepted`/`code`/`kind` agreement.
4. Chat entries and the complete journal are validated before the client
   replaces its local history; a malformed journal emits `chat_rejected` and
   preserves the previous journal.
5. `docs/wip/server-client.md` no longer mentions the stale `schema_version = 2`
   or `cells` target field.
6. `JoinRejection` and the catalog cover all eight join codes.

No gameplay or UI behavior is changed by strict validation. The schemas and
vectors describe the protocol that both implementations speak; the strict
validator enforces them without weakening the contract.
