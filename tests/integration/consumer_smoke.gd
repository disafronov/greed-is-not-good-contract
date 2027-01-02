extends SceneTree

## Verify that shared runtime and vendored addon scripts compile in a consumer.
## Vendor initialization and project import are prerequisites, not test cases.
## This does not activate graphical editor plugins.


func _initialize() -> void:
	var errors := 0
	for script in [
		"res://addons/common/contract/lobby_contract.gd",
		"res://addons/common/contract/match_session_contract.gd",
		"res://addons/common/runtime/projections/lobby_projection.gd",
		"res://addons/common/runtime/network/protocol_validator.gd",
		"res://addons/ForgeJSONGD/ForgeJSONGD.gd",
		"res://addons/gdUnit4/plugin.gd",
		"res://addons/godot_mcp_toolkit/plugin.gd",
	]:
		var resource := load(script)
		if not resource is Script or not resource.can_instantiate():
			push_error("Consumer script loading: failed to compile: " + script)
			errors += 1
	if errors == 0:
		print("Consumer script loading passed")
	quit(1 if errors else 0)
