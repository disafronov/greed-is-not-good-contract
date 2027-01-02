extends GdUnitTestSuite

## Unit tests for peer authentication encoding and transport constants.

const PeerAuthentication := preload("res://addons/common/runtime/network/peer_authentication.gd")
const TransportContract := preload("res://addons/common/runtime/network/transport_contract.gd")


func test_constants_match_the_documented_handshake_limits() -> void:
	assert_float(PeerAuthentication.TIMEOUT_SECONDS).is_equal(5.0)
	assert_int(PeerAuthentication.MAX_TOKEN_BYTES).is_equal(256)
	assert_str(TransportContract.TLS_CA_ENV).is_equal("GREED_TLS_CA")


func test_encode_rejects_empty_and_oversized_identities() -> void:
	assert_array(PeerAuthentication.encode("")).is_empty()
	assert_array(PeerAuthentication.encode("a".repeat(257))).is_empty()
	assert_int(PeerAuthentication.encode("a".repeat(256)).size()).is_equal(256)


func test_encode_measures_utf8_bytes_not_characters() -> void:
	# Each two-byte character fits exactly at the 256-byte boundary.
	var fits := "\u00e9".repeat(128)
	assert_int(fits.to_utf8_buffer().size()).is_equal(256)
	assert_int(PeerAuthentication.encode(fits).size()).is_equal(256)
	var too_long := "\u00e9".repeat(129)
	assert_int(too_long.to_utf8_buffer().size()).is_equal(258)
	assert_array(PeerAuthentication.encode(too_long)).is_empty()


func test_decode_rejects_empty_oversized_and_invalid_utf8_payloads() -> void:
	assert_str(PeerAuthentication.decode(PackedByteArray())).is_equal("")
	(
		assert_str(PeerAuthentication.decode(PackedByteArray("a".repeat(257).to_utf8_buffer())))
		. is_equal("")
	)
	# 0xC3 starts a two-byte sequence but 0x28 is not a continuation byte.
	assert_str(PeerAuthentication.decode(PackedByteArray([0xC3, 0x28]))).is_equal("")
	assert_str(PeerAuthentication.decode(PackedByteArray([0xFF]))).is_equal("")


func test_encode_and_decode_roundtrip_ascii_and_unicode() -> void:
	for identity: String in [
		"player", "a".repeat(256), "\u0421\u0438\u0441\u0442\u0435\u043c\u0430", "name with spaces"
	]:
		var payload := PeerAuthentication.encode(identity)
		assert_bool(payload.is_empty()).is_false()
		assert_str(PeerAuthentication.decode(payload)).is_equal(identity)


func test_decode_rejects_payloads_that_are_not_canonical_utf8() -> void:
	# Overlong encoding of "/" is invalid UTF-8 even though it decodes to a
	# string; the round-trip guard rejects it.
	assert_str(PeerAuthentication.decode(PackedByteArray([0xC0, 0xAF]))).is_equal("")
