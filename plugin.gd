@tool
extends EditorPlugin

const VendorSync = preload("res://addons/common/tools/vendor_sync.gd")


func _enter_tree() -> void:
	var project := ProjectSettings.globalize_path("res://")
	var result := VendorSync.sync(project, project.path_join("addons/common"))
	if result != OK:
		push_error("Common: vendor synchronization failed: " + error_string(result))
		return
	EditorInterface.get_resource_filesystem().scan.call_deferred()
