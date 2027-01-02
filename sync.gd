extends SceneTree

const VENDOR_SYNC := preload("res://addons/common/vendor_sync.gd")


func _initialize() -> void:
	var project := ProjectSettings.globalize_path("res://")
	var result := VENDOR_SYNC.sync(project, project.path_join("addons/common"))
	quit(int(result))
