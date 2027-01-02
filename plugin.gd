@tool
extends EditorPlugin

const VENDOR_SYNC := preload("res://addons/common/vendor_sync.gd")


func _enter_tree() -> void:
	var project := ProjectSettings.globalize_path("res://")
	var result := VENDOR_SYNC.sync(project, project.path_join("addons/common"))
	if result != OK:
		push_error("Common: vendor synchronization failed: " + error_string(result))
