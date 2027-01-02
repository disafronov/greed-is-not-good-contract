class_name CommandRejection
extends RefCounted

## Stable machine-readable codes for authoritative gameplay command results.
## These codes are protocol-facing; localized display text lives with the
## client presentation layer and is derived separately.

const ACCEPTED := "accepted"
const NO_ACTIVE_MATCH := "no_active_match"
const MATCH_PAUSED := "match_paused"
const NOT_SEATED := "not_seated"
const STALE_MATCH := "stale_match"
const STALE_REVISION := "stale_revision"
const INVALID_COMMAND := "invalid_command"
const ENGINE_REJECTED := "engine_rejected"
