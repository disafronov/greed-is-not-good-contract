extends GdUnitTestSuite

## Unit tests for shared command metadata, envelopes and rejection codes.

const CommandCatalog := preload("res://addons/common/runtime/commands/command_catalog.gd")
const CommandRejection := preload("res://addons/common/runtime/network/command_rejection.gd")
const JoinRejection := preload("res://addons/common/runtime/network/join_rejection.gd")
const Fixtures := preload("res://tests/unit/fixtures.gd")

const EXPECTED_KINDS := [
	&"move",
	&"stay",
	&"replace_fragment",
	&"extra_move",
	&"end_turn",
	&"place_turn_tile",
	&"place_start",
	&"place_setup_tile",
	&"choose_fall_line",
	&"choose_fall_landing",
	&"scramble",
	&"place_fall_tile",
	&"claim_key",
	&"decline_key",
	&"pass_key",
	&"resist_greed",
	&"confirm_roll",
	&"reroll_die",
	&"give_recovery_cube",
	&"roll_recovery_cube",
]
const EXPECTED_REJECTION_CODES := [
	"accepted",
	"no_active_match",
	"match_paused",
	"not_seated",
	"stale_match",
	"stale_revision",
	"invalid_command",
	"engine_rejected",
]
const EXPECTED_JOIN_CODES := [
	"invalid_peer",
	"lobby_full",
	"seat_unavailable",
	"match_started",
	"ambiguous_identity",
	"identity_connected",
	"seat_not_restored",
	"unsupported_version",
]
const EXPECTED_TRANSIENT := ["identity_connected", "lobby_full", "seat_not_restored"]


func test_supported_kinds_and_envelope_fields_are_exact() -> void:
	assert_array(CommandCatalog.KINDS).is_equal(EXPECTED_KINDS)
	assert_array(CommandCatalog.REQUEST_FIELDS).is_equal(
		["match_id", "state_revision", "request_id", "kind"]
	)
	(
		assert_array(CommandCatalog.RESULT_FIELDS)
		. is_equal(
			[
				"match_id",
				"authoritative_match_id",
				"request_id",
				"kind",
				"accepted",
				"code",
				"state_revision",
			]
		)
	)


func test_is_supported_recognizes_only_known_kinds() -> void:
	for kind: StringName in EXPECTED_KINDS:
		assert_bool(CommandCatalog.is_supported(kind)).is_true()
	assert_bool(CommandCatalog.is_supported(&"unknown")).is_false()
	assert_bool(CommandCatalog.is_supported(&"")).is_false()
	assert_bool(CommandCatalog.is_supported(&"Move")).is_false()


func test_entries_preserve_order_and_document_every_command() -> void:
	var entries := CommandCatalog.entries()
	assert_int(entries.size()).is_equal(EXPECTED_KINDS.size())
	for index in entries.size():
		var entry: Dictionary = entries[index]
		var kind: StringName = EXPECTED_KINDS[index]
		assert_str(entry["kind"]).is_equal(str(kind))
		assert_bool(entry["phase"] is String and not entry["phase"].is_empty()).is_true()
		assert_bool(entry["arguments"] is Dictionary).is_true()
	assert_dict(entries[0]["arguments"]).contains_key_value("position", "board position object")
	assert_dict(entries[0]["arguments"]).contains_key_value("charge", "optional bool")
	assert_str(entries[0]["phase"]).is_equal("PLAY, PLAY_GREED, PLAY_EXTRA_MOVE")
	assert_dict(entries[14]["arguments"]).contains_key_value("recipient", "colour R|G|B|Y")


func test_entries_return_copies_that_do_not_mutate_the_catalog() -> void:
	var first := CommandCatalog.entries()
	first[0]["phase"] = "CHANGED"
	first.clear()
	var second := CommandCatalog.entries()
	assert_str(second[0]["phase"]).is_equal("PLAY, PLAY_GREED, PLAY_EXTRA_MOVE")
	assert_dict(second[0]["arguments"]).contains_key_value("position", "board position object")
	assert_int(second.size()).is_equal(EXPECTED_KINDS.size())


func test_bind_command_adds_identity_without_overwriting_or_mutating() -> void:
	var original := {
		"kind": "move",
		"position": {"area": "cell", "row": 1, "column": 2},
	}
	var bound := CommandCatalog.bind_command(original, 7, 9)
	assert_int(bound["match_id"]).is_equal(7)
	assert_int(bound["state_revision"]).is_equal(9)
	assert_bool(original.has("match_id")).is_false()
	assert_bool(original.has("state_revision")).is_false()
	bound["position"]["row"] = 5
	assert_int(original["position"]["row"]).is_equal(1)

	var explicit := CommandCatalog.bind_command(
		{"kind": "stay", "match_id": 99, "state_revision": 3}, 7, 9
	)
	assert_int(explicit["match_id"]).is_equal(99)
	assert_int(explicit["state_revision"]).is_equal(3)


func test_command_result_base_uses_the_documented_defaults() -> void:
	var base := CommandCatalog.command_result_base()
	(
		assert_dict(base)
		. is_equal(
			{
				"match_id": 0,
				"authoritative_match_id": 0,
				"request_id": 0,
				"kind": "",
				"accepted": false,
				"code": "invalid_command",
				"state_revision": 0,
			}
		)
	)
	assert_str(str(base["code"])).is_equal(CommandRejection.INVALID_COMMAND)


func test_normalize_command_result_accepts_valid_and_normalizes_wire_types() -> void:
	var result := Fixtures.accepted_result()
	result["kind"] = &"stay"
	result["code"] = &"accepted"
	var normalized := CommandCatalog.normalize_command_result(result)
	(
		assert_dict(normalized)
		. is_equal(
			{
				"match_id": 5,
				"authoritative_match_id": 5,
				"request_id": 1,
				"kind": "stay",
				"accepted": true,
				"code": "accepted",
				"state_revision": 10,
			}
		)
	)
	assert_bool(is_same(normalized, result)).is_false()


func test_normalize_command_result_rejects_invalid_payloads() -> void:
	assert_dict(CommandCatalog.normalize_command_result({})).is_empty()
	var missing := Fixtures.accepted_result()
	missing.erase("request_id")
	assert_dict(CommandCatalog.normalize_command_result(missing)).is_empty()
	var inconsistent := Fixtures.accepted_result()
	inconsistent["code"] = "engine_rejected"
	assert_dict(CommandCatalog.normalize_command_result(inconsistent)).is_empty()
	var fractional := Fixtures.accepted_result()
	fractional["match_id"] = 5.0
	assert_dict(CommandCatalog.normalize_command_result(fractional)).is_empty()


func test_command_rejection_codes_are_stable() -> void:
	assert_str(CommandRejection.ACCEPTED).is_equal(EXPECTED_REJECTION_CODES[0])
	assert_str(CommandRejection.NO_ACTIVE_MATCH).is_equal(EXPECTED_REJECTION_CODES[1])
	assert_str(CommandRejection.MATCH_PAUSED).is_equal(EXPECTED_REJECTION_CODES[2])
	assert_str(CommandRejection.NOT_SEATED).is_equal(EXPECTED_REJECTION_CODES[3])
	assert_str(CommandRejection.STALE_MATCH).is_equal(EXPECTED_REJECTION_CODES[4])
	assert_str(CommandRejection.STALE_REVISION).is_equal(EXPECTED_REJECTION_CODES[5])
	assert_str(CommandRejection.INVALID_COMMAND).is_equal(EXPECTED_REJECTION_CODES[6])
	assert_str(CommandRejection.ENGINE_REJECTED).is_equal(EXPECTED_REJECTION_CODES[7])


func test_join_rejection_codes_and_transient_policy_are_stable() -> void:
	(
		assert_array(
			[
				JoinRejection.INVALID_PEER,
				JoinRejection.LOBBY_FULL,
				JoinRejection.SEAT_UNAVAILABLE,
				JoinRejection.MATCH_STARTED,
				JoinRejection.AMBIGUOUS_IDENTITY,
				JoinRejection.IDENTITY_CONNECTED,
				JoinRejection.SEAT_NOT_RESTORED,
				JoinRejection.UNSUPPORTED_VERSION,
			]
		)
		. is_equal(EXPECTED_JOIN_CODES)
	)
	assert_array(JoinRejection.TRANSIENT).is_equal(EXPECTED_TRANSIENT)
	for code: String in EXPECTED_JOIN_CODES:
		assert_bool(JoinRejection.is_transient(code)).is_equal(EXPECTED_TRANSIENT.has(code))
	assert_bool(JoinRejection.is_transient("")).is_false()
	assert_bool(JoinRejection.is_transient("unknown_code")).is_false()
