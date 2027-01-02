@tool
extends EditorPlugin


func _enter_tree() -> void:
	var project := ProjectSettings.globalize_path("res://")
	var result := sync(project, project.path_join("addons/common"))
	if result != OK:
		push_error("Common: vendor synchronization failed: " + error_string(result))
		return
	EditorInterface.get_resource_filesystem().scan.call_deferred()


static func sync(project: String, common: String, check_only: bool = false) -> Error:
	var manifest := common.path_join("vendor/addons.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	if not parsed is Dictionary or parsed.get("version") != 1 or not parsed.get("addons") is Array:
		push_error("Common: invalid vendor manifest")
		return ERR_INVALID_DATA
	var addons := DirAccess.open(project.path_join("addons"))
	if addons == null:
		return ERR_CANT_OPEN
	var seen := {}
	for entry in parsed["addons"]:
		if not entry is Dictionary:
			return ERR_INVALID_DATA
		var source := str(entry.get("source", ""))
		var target := str(entry.get("target", ""))
		if not _safe_relative(source) or not _safe_relative(target):
			return ERR_INVALID_DATA
		if not source.begins_with("vendor/") or not target.begins_with("addons/"):
			return ERR_INVALID_DATA
		var name := target.trim_prefix("addons/")
		if name.contains("/") or seen.has(name):
			return ERR_INVALID_DATA
		seen[name] = true
		var absolute_source := common.path_join(source).simplify_path()
		var relative_source := "common/".path_join(source)
		if not DirAccess.dir_exists_absolute(absolute_source):
			push_error("Common: missing vendor source: " + absolute_source)
			return ERR_FILE_NOT_FOUND
		if addons.is_link(name):
			var existing := addons.read_link(name)
			if existing == relative_source or existing == absolute_source:
				continue
			push_error("Common: conflicting addon link: " + target)
			return ERR_ALREADY_EXISTS
		if addons.dir_exists(name) or addons.file_exists(name):
			push_error("Common: refusing to overwrite " + target)
			return ERR_ALREADY_EXISTS
		if check_only:
			return ERR_FILE_NOT_FOUND
		var err := addons.create_link(relative_source, name)
		if err != OK:
			push_error("Common: cannot link " + target + ": " + error_string(err))
			return err
		print("Common: linked " + target + " -> " + relative_source)
	return OK


static func _safe_relative(value: String) -> bool:
	if value.is_empty() or value.begins_with("/") or value.contains("\\"):
		return false
	for segment in value.split("/"):
		if segment.is_empty() or segment == "." or segment == "..":
			return false
	return true
