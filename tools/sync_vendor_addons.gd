extends SceneTree

const VendorSync = preload("res://addons/common/tools/vendor_sync.gd")


func _initialize() -> void:
	var project := ProjectSettings.globalize_path("res://")
	var result := VendorSync.sync(
		project, project.path_join("addons/common"), "--check" in OS.get_cmdline_user_args()
	)
	quit(0 if result == OK else 1)
