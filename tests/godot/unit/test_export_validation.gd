extends GdUnitTestSuite

## Unit tests for the shared export-validation GDScript inspector.

const INSPECTOR_PATH := "res://addons/common/tools/export_validation/list_pck_files.gd"


func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child := path.path_join(entry)
			if dir.current_is_dir() and not dir.is_link(entry):
				_remove_tree(child)
			else:
				DirAccess.remove_absolute(child)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)


func _work_dir(name: String) -> String:
	var temp := create_temp_dir("export_validation/" + name)
	var path := ProjectSettings.globalize_path(temp)
	_remove_tree(path)
	DirAccess.make_dir_recursive_absolute(path)
	return path


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert_object(file).is_not_null()
	file.store_string(text)
	file.close()


func _write_project(project: String) -> void:
	_write(project.path_join("project.godot"), "config_version=5\n")


func _inspector() -> String:
	return ProjectSettings.globalize_path(INSPECTOR_PATH)


func test_list_pck_files_reports_nested_paths_and_drops_inspector_config() -> void:
	var work := _work_dir("report")
	var source_dir := work.path_join("source")
	DirAccess.make_dir_recursive_absolute(source_dir.path_join("sub"))
	_write(source_dir.path_join("a.txt"), "alpha")
	_write(source_dir.path_join("sub/b.txt"), "beta")
	_write(source_dir.path_join("project.godot"), "packed")
	var pack_path := work.path_join("test.pck")
	var packer := PCKPacker.new()
	assert_int(packer.pck_start(pack_path)).is_equal(OK)
	assert_int(packer.add_file("res://a.txt", source_dir.path_join("a.txt"))).is_equal(OK)
	assert_int(packer.add_file("res://sub/b.txt", source_dir.path_join("sub/b.txt"))).is_equal(OK)
	(
		assert_int(packer.add_file("res://project.godot", source_dir.path_join("project.godot")))
		. is_equal(OK)
	)
	assert_int(packer.flush()).is_equal(OK)

	var inspector_project := work.path_join("inspector")
	DirAccess.make_dir_recursive_absolute(inspector_project)
	_write_project(inspector_project)
	var output: Array = []
	var code := (
		OS
		. execute(
			OS.get_executable_path(),
			[
				"--headless",
				"--path",
				inspector_project,
				"--script",
				_inspector(),
				"--",
				pack_path,
			],
			output,
			true
		)
	)
	assert_int(code).is_equal(0)
	var marker := ""
	var text := "\n".join(PackedStringArray(output))
	for line: String in text.split("\n"):
		if line.begins_with("PCK_PATHS "):
			marker = line.trim_prefix("PCK_PATHS ")
	var paths: Variant = JSON.parse_string(marker)
	assert_array(paths).is_not_null()
	var sorted_paths: Array = paths.duplicate()
	sorted_paths.sort()
	assert_array(sorted_paths).is_equal(["res://a.txt", "res://sub/b.txt"])


func test_list_pck_files_rejects_missing_argument_and_unmountable_pack() -> void:
	var work := _work_dir("invalid")
	var inspector_project := work.path_join("inspector")
	DirAccess.make_dir_recursive_absolute(inspector_project)
	_write_project(inspector_project)
	var output: Array = []
	var code := (
		OS
		. execute(
			OS.get_executable_path(),
			[
				"--headless",
				"--path",
				inspector_project,
				"--script",
				_inspector(),
			],
			output,
			true
		)
	)
	assert_int(code).is_not_equal(0)
	assert_str("\n".join(PackedStringArray(output))).contains("Cannot mount export PCK")

	var invalid_pack := work.path_join("invalid.pck")
	_write(invalid_pack, "not a pack")
	output = []
	code = (
		OS
		. execute(
			OS.get_executable_path(),
			[
				"--headless",
				"--path",
				inspector_project,
				"--script",
				_inspector(),
				"--",
				invalid_pack,
			],
			output,
			true
		)
	)
	assert_int(code).is_not_equal(0)
	assert_str("\n".join(PackedStringArray(output))).contains("Cannot mount export PCK")
