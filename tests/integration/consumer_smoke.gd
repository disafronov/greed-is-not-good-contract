extends SceneTree

const EXPECTED := {
    "ForgeJSONGD": "vendor/ForgeJSONGD/addons/ForgeJSONGD",
    "gdUnit4": "vendor/gdUnit4/addons/gdUnit4",
    "godot_mcp_toolkit": "vendor/godot-mcp-toolkit/addons/godot_mcp_toolkit",
}


func _initialize() -> void:
    call_deferred("_verify")


func _verify() -> void:
    var addons := DirAccess.open("res://addons")
    if addons == null:
        push_error("Consumer integration: missing addons directory")
        quit(1)
        return
    var errors := 0
    for name in EXPECTED:
        var link := "res://addons/".path_join(name)
        if not addons.is_link(name):
            push_error("Consumer integration: missing vendor link: " + link)
            errors += 1
            continue
        if addons.read_link(name) != "common/".path_join(EXPECTED[name]):
            push_error("Consumer integration: wrong vendor target: " + link)
            errors += 1
            continue
        if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(link)):
            push_error("Consumer integration: broken vendor link: " + link)
            errors += 1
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
            push_error("Consumer integration: failed to load: " + script)
            errors += 1
    if errors == 0:
        print("COMMON_CONSUMER_INTEGRATION_OK")
    quit(1 if errors else 0)
