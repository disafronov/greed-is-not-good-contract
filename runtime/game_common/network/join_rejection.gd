class_name JoinRejection
extends RefCounted

## Stable machine-readable codes for a rejected lobby join. The reconnect
## policy branches only on these codes; the display reason is server-owned text
## sent separately over `reject_join`.
##
## Transient means: the server has not finished processing the previous
## connection of this client, so the same bounded reconnect schedule can win
## the race with a later attempt. A transient rejection never seats the peer,
## so retries cannot put two connections in control of one character.

const INVALID_PEER := "invalid_peer"
const LOBBY_FULL := "lobby_full"
const SEAT_UNAVAILABLE := "seat_unavailable"
const MATCH_STARTED := "match_started"
const AMBIGUOUS_IDENTITY := "ambiguous_identity"
const IDENTITY_CONNECTED := "identity_connected"
const SEAT_NOT_RESTORED := "seat_not_restored"
const UNSUPPORTED_VERSION := "unsupported_version"

## Reasons for which a reconnect in progress must retry instead of stop:
## - the old peer is still live at the server (the transport-level race);
## - the pre-match roster still counts the zombie seat as full;
## - the match rejected the reclaim while its disconnect processing lagged.
const TRANSIENT: Array[String] = [IDENTITY_CONNECTED, LOBBY_FULL, SEAT_NOT_RESTORED]


## Whether the join rejection only reflects the still-processing disconnect of
## the previous connection. Unknown codes are terminal, so a rejection the
## client does not understand can never start an endless retry loop.
static func is_transient(code: String) -> bool:
	return TRANSIENT.has(code)
