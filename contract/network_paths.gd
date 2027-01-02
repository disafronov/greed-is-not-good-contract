class_name GameCommonNetworkPaths
extends RefCounted

## Node paths shared by the client and dedicated server RPC endpoints.
## The root scene is named `Game` on both ends and the debug form copies the
## same two network node paths.

const ROOT := "Game"
const NETWORK := "Game/Network"
const LOBBY := "Game/Network/Lobby"
const MATCH_SESSION := "Game/Network/MatchSession"

const NETWORK_RELATIVE := "Network"
const LOBBY_RELATIVE := "Network/Lobby"
const MATCH_SESSION_RELATIVE := "Network/MatchSession"
const LOBBY_FROM_NETWORK := "Lobby"
const MATCH_SESSION_FROM_NETWORK := "MatchSession"
## Relative paths from a sibling child of the Network node.
const LOBBY_SIBLING := "../Lobby"
const MATCH_SESSION_SIBLING := "../MatchSession"
const MATCH_SESSION_FROM_LOBBY := "../MatchSession"
const LOBBY_FROM_MATCH_SESSION := "../Lobby"
