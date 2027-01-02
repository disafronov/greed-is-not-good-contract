extends GdUnitTestSuite

## Unit tests for chat and command envelope validation.

const ProtocolValidator := preload("res://addons/common/runtime/network/protocol_validator.gd")
const Fixtures := preload("res://tests/unit/fixtures.gd")

const SYSTEM_AUTHOR := "\u0421\u0438\u0441\u0442\u0435\u043c\u0430"


func _expect_error(error: String, substring: String) -> void:
	assert_str(error).is_not_empty()
	assert_str(error).contains(substring)


func test_chat_entry_accepts_user_system_and_lobby_entries() -> void:
	assert_str(ProtocolValidator.validate_chat_entry(Fixtures.chat_entry())).is_equal("")
	(
		assert_str(
			ProtocolValidator.validate_chat_entry(Fixtures.chat_entry(2, SYSTEM_AUTHOR, true, ""))
		)
		. is_equal("")
	)
	(
		assert_str(ProtocolValidator.validate_chat_entry(Fixtures.chat_entry(3, "Anna", false, "")))
		. is_equal("")
	)


func test_chat_entry_rejects_invalid_payloads() -> void:
	for invalid: Variant in [null, [], "text"]:
		_expect_error(ProtocolValidator.validate_chat_entry(invalid), "expected object")
	var entry := Fixtures.chat_entry()
	entry.erase("text")
	_expect_error(ProtocolValidator.validate_chat_entry(entry), "invalid chat entry")
	entry = Fixtures.chat_entry()
	entry["extra"] = true
	_expect_error(ProtocolValidator.validate_chat_entry(entry), "invalid chat entry")
	entry = Fixtures.chat_entry()
	entry["sequence"] = 4.0
	_expect_error(ProtocolValidator.validate_chat_entry(entry), "must be a integer")
	entry = Fixtures.chat_entry()
	entry["author"] = "Wrong"
	entry["system"] = true
	entry["color"] = ""
	_expect_error(
		ProtocolValidator.validate_chat_entry(entry),
		"chat system entry must use the reserved system author"
	)
	entry = Fixtures.chat_entry()
	entry["author"] = SYSTEM_AUTHOR
	entry["system"] = true
	entry["color"] = "R"
	_expect_error(
		ProtocolValidator.validate_chat_entry(entry), "chat system entry must have an empty color"
	)


func test_chat_journal_accepts_ordered_empty_and_maximum_journals() -> void:
	assert_str(ProtocolValidator.validate_chat_journal(Fixtures.chat_journal())).is_equal("")
	assert_str(ProtocolValidator.validate_chat_journal([])).is_equal("")
	var maximum: Array = []
	for sequence in range(1, 51):
		maximum.append(Fixtures.chat_entry(sequence))
	assert_str(ProtocolValidator.validate_chat_journal(maximum)).is_equal("")


func test_chat_journal_rejects_invalid_shape_order_and_entries() -> void:
	_expect_error(ProtocolValidator.validate_chat_journal({}), "expected array")
	var duplicate: Array = [
		Fixtures.chat_entry(1),
		Fixtures.chat_entry(1),
	]
	_expect_error(ProtocolValidator.validate_chat_journal(duplicate), "sequence order")
	var descending: Array = [
		Fixtures.chat_entry(2),
		Fixtures.chat_entry(1),
	]
	_expect_error(ProtocolValidator.validate_chat_journal(descending), "sequence order")
	var too_many: Array = []
	for sequence in range(1, 52):
		too_many.append(Fixtures.chat_entry(sequence))
	_expect_error(ProtocolValidator.validate_chat_journal(too_many), "invalid chat journal")
	var invalid_system: Array = [
		Fixtures.chat_entry(1),
		Fixtures.chat_entry(2, "Wrong", true, ""),
	]
	_expect_error(ProtocolValidator.validate_chat_journal(invalid_system), "reserved system author")
	_expect_error(
		ProtocolValidator.validate_chat_journal([Fixtures.chat_entry(1), "bad"]),
		"invalid chat journal"
	)


func test_command_request_accepts_documented_commands_and_string_name_kind() -> void:
	var cell := {"area": "cell", "row": 0, "column": 1}
	var line := {"area": "line", "side": "north", "index": 0}
	var valid_commands := [
		Fixtures.command("stay"),
		Fixtures.command("move", {"position": cell, "charge": true}),
		Fixtures.command("place_start", {"position": cell, "rotation": 3}),
		Fixtures.command("place_setup_tile", {"exit": "north", "rotation": 0}),
		Fixtures.command("place_turn_tile", {"exit": "east", "rotation": 2}),
		Fixtures.command("choose_fall_line", {"position": line}),
		Fixtures.command("pass_key", {"recipient": "R"}),
		Fixtures.command("reroll_die", {"index": 0}),
		Fixtures.command("give_recovery_cube", {"type": "heal", "target": "G"}),
		Fixtures.command("roll_recovery_cube", {"type": "develop"}),
	]
	for command: Dictionary in valid_commands:
		assert_str(ProtocolValidator.validate_command_request(command)).is_equal("")
	var with_name := Fixtures.command("stay")
	with_name["kind"] = &"stay"
	assert_str(ProtocolValidator.validate_command_request(with_name)).is_equal("")


func test_command_request_rejects_invalid_payloads_and_bindings() -> void:
	_expect_error(ProtocolValidator.validate_command_request(null), "expected object")
	var command := Fixtures.command("stay")
	command.erase("request_id")
	_expect_error(ProtocolValidator.validate_command_request(command), "invalid command request")
	_expect_error(
		ProtocolValidator.validate_command_request(Fixtures.command("unknown")),
		"invalid command request"
	)
	command = Fixtures.command("stay")
	command["extra"] = true
	_expect_error(ProtocolValidator.validate_command_request(command), "invalid command request")
	command = Fixtures.command("stay")
	command["request_id"] = 0
	_expect_error(ProtocolValidator.validate_command_request(command), "invalid command request")
	command = Fixtures.command("stay")
	command["request_id"] = 1.0
	_expect_error(ProtocolValidator.validate_command_request(command), "must be a integer")
	command = Fixtures.command("move", {"position": {"area": "cell", "row": 1, "column": 1}})
	command["state_revision"] = -1
	_expect_error(ProtocolValidator.validate_command_request(command), "invalid command request")
	command = Fixtures.command(
		"place_start", {"position": {"area": "cell", "row": 0, "column": 0}, "rotation": 4}
	)
	_expect_error(ProtocolValidator.validate_command_request(command), "invalid command request")
	command = Fixtures.command(
		"choose_fall_line", {"position": {"area": "line", "side": "up", "index": 0}}
	)
	_expect_error(ProtocolValidator.validate_command_request(command), "invalid command request")


func test_command_result_validation_accepts_and_rejects_envelopes() -> void:
	var accepted := Fixtures.accepted_result()
	assert_str(ProtocolValidator.validate_command_result(accepted)).is_equal("")
	var rejected := Fixtures.accepted_result()
	rejected["accepted"] = false
	rejected["code"] = "engine_rejected"
	rejected["kind"] = "move"
	assert_str(ProtocolValidator.validate_command_result(rejected)).is_equal("")

	var inconsistent := Fixtures.accepted_result()
	inconsistent["code"] = "engine_rejected"
	_expect_error(ProtocolValidator.validate_command_result(inconsistent), "invalid command result")
	inconsistent = Fixtures.accepted_result()
	inconsistent["accepted"] = false
	_expect_error(ProtocolValidator.validate_command_result(inconsistent), "invalid command result")
	inconsistent = Fixtures.accepted_result()
	inconsistent["extra"] = true
	_expect_error(ProtocolValidator.validate_command_result(inconsistent), "invalid command result")
	inconsistent = Fixtures.accepted_result()
	inconsistent.erase("code")
	_expect_error(ProtocolValidator.validate_command_result(inconsistent), "invalid command result")
	inconsistent = Fixtures.accepted_result()
	inconsistent["match_id"] = 5.0
	_expect_error(ProtocolValidator.validate_command_result(inconsistent), "must be a integer")
	var named := Fixtures.accepted_result()
	named["kind"] = &"stay"
	named["code"] = &"accepted"
	assert_str(ProtocolValidator.validate_command_result(named)).is_equal("")


func test_normalize_command_result_returns_normalized_shape_or_empty() -> void:
	var accepted := Fixtures.accepted_result()
	accepted["kind"] = &"stay"
	accepted["code"] = &"accepted"
	(
		assert_dict(ProtocolValidator.normalize_command_result(accepted))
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
	var rejected := Fixtures.accepted_result()
	rejected["accepted"] = false
	rejected["code"] = "engine_rejected"
	rejected["kind"] = "move"
	(
		assert_dict(ProtocolValidator.normalize_command_result(rejected))
		. is_equal(
			{
				"match_id": 5,
				"authoritative_match_id": 5,
				"request_id": 1,
				"kind": "move",
				"accepted": false,
				"code": "engine_rejected",
				"state_revision": 10,
			}
		)
	)
	var invalid := Fixtures.accepted_result()
	invalid["code"] = "engine_rejected"
	assert_dict(ProtocolValidator.normalize_command_result(invalid)).is_empty()
	invalid = Fixtures.accepted_result()
	invalid.erase("request_id")
	assert_dict(ProtocolValidator.normalize_command_result(invalid)).is_empty()
