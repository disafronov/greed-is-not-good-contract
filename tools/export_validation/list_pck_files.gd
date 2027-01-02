extends SceneTree

## Enumerate the actual exported pack using Godot's own virtual filesystem.
## The caller supplies an isolated empty project, never the source project.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not ProjectSettings.load_resource_pack(args[0]):
		printerr("Cannot mount export PCK")
		quit(1)
		return
	var paths: Array[String] = []
	if not _collect("res://", paths):
		quit(1)
		return
	# This file is the empty inspector project's configuration, not the pack.
	paths.erase("res://project.godot")
	print("PCK_PATHS " + JSON.stringify(paths))
	quit()


func _collect(path: String, paths: Array[String]) -> bool:
	var dir := DirAccess.open(path)
	if dir == null:
		printerr("Cannot enumerate PCK directory: " + path)
		return false
	dir.include_hidden = true
	for name: String in dir.get_files():
		paths.append(path.path_join(name))
	for name: String in dir.get_directories():
		if not _collect(path.path_join(name), paths):
			return false
	return true
