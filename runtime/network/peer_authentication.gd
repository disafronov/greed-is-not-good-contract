class_name PeerAuthentication
extends RefCounted

## SceneMultiplayer authentication handshake shared by the dedicated server and
## every client. The payload is the existing per-install identity token from
## PlayerIdentity: no account system or additional credential protocol exists.
## The server binds a non-empty token to the transport peer before normal RPCs
## are accepted, then the lobby applies its existing seat and reclaim rules to
## that identity. TLS (when configured) protects the token in transit.

## Peers that do not complete the handshake lose the connection after this
## duration. It covers the three-second WebSocket handshake with margin.
const TIMEOUT_SECONDS := 5.0
## Generous upper bound for one identity token in UTF-8 bytes.
const MAX_TOKEN_BYTES := 256


## Encodes an identity token into the authentication payload. Empty or
## oversized tokens have no valid payload.
static func encode(identity: String) -> PackedByteArray:
	if identity.is_empty():
		return PackedByteArray()
	var payload := identity.to_utf8_buffer()
	if payload.size() > MAX_TOKEN_BYTES:
		return PackedByteArray()
	return payload


## Decodes an authentication payload. Empty, oversized or non-UTF-8 payloads
## are rejected with an empty string.
static func decode(payload: PackedByteArray) -> String:
	if payload.is_empty() or payload.size() > MAX_TOKEN_BYTES:
		return ""
	var identity := payload.get_string_from_utf8()
	if identity.is_empty() or identity.to_utf8_buffer() != payload:
		return ""
	return identity
