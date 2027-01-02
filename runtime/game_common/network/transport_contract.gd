class_name TransportContract
extends RefCounted

## Protocol constants shared by both transport implementations. TLS setup
## itself stays with the server and client transports; this file carries only
## the wire-contract environment variable name.

## Optional client trust-anchor override: a filesystem path to a PEM/CRT CA
## certificate. It replaces the system trust store with that one CA while
## keeping chain and hostname verification enabled.
const TLS_CA_ENV := "GREED_TLS_CA"
