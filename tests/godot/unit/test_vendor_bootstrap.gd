extends GdUnitTestSuite

## Unit tests for the shared vendor bootstrap synchronizer.

const VENDOR_PATH := "res://addons/common/vendor.gd"

var _vendor: Script


func before() -> void:
	_vendor = load(VENDOR_PATH)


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


func _project(name: String) -> Dictionary:
	var relative := "vendor_tests/" + name
	var temp := create_temp_dir(relative)
	var project := ProjectSettings.globalize_path(temp)
	_remove_tree(project)
	var addons := project.path_join("addons")
	var common := addons.path_join("common")
	DirAccess.make_dir_recursive_absolute(common.path_join("vendor"))
	DirAccess.make_dir_recursive_absolute(addons)
	return {"project": project, "common": common, "addons": addons}


func _manifest(entries: Variant) -> String:
	return JSON.stringify({"version": 1, "addons": entries})


func _write_manifest(common: String, text: String) -> void:
	var file := FileAccess.open(common.path_join("vendor/addons.json"), FileAccess.WRITE)
	assert_object(file).is_not_null()
	file.store_string(text)
	file.close()


func _valid_entry(source: String = "vendor/Demo", target: String = "addons/Demo") -> Dictionary:
	return {"source": source, "target": target}


func _add_demo(project: Dictionary, name: String = "Demo") -> void:
	DirAccess.make_dir_recursive_absolute(project["common"].path_join("vendor").path_join(name))


func _sync(project: String, common: String, check_only: bool = false) -> int:
	var previous := Engine.print_error_messages
	Engine.print_error_messages = false
	var result: int = _vendor.sync(project, common, check_only)
	Engine.print_error_messages = previous
	return result


func test_sync_links_missing_addon_and_is_idempotent() -> void:
	var fixture := _project("link")
	_add_demo(fixture)
	_write_manifest(fixture["common"], _manifest([_valid_entry()]))
	var addons := DirAccess.open(fixture["addons"])
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(OK)
	assert_bool(addons.is_link("Demo")).is_true()
	assert_str(addons.read_link("Demo")).is_equal("common/vendor/Demo")
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(OK)
	assert_bool(addons.is_link("Demo")).is_true()


func test_sync_accepts_existing_absolute_link_to_the_same_source() -> void:
	var fixture := _project("absolute_link")
	_add_demo(fixture)
	_write_manifest(fixture["common"], _manifest([_valid_entry()]))
	var addons := DirAccess.open(fixture["addons"])
	var absolute_source: String = fixture["common"].path_join("vendor/Demo")
	assert_int(addons.create_link(absolute_source, "Demo")).is_equal(OK)
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(OK)
	assert_str(addons.read_link("Demo")).is_equal(absolute_source)


func test_sync_check_only_reports_missing_without_creating_links() -> void:
	var fixture := _project("check_only")
	_add_demo(fixture)
	_write_manifest(fixture["common"], _manifest([_valid_entry()]))
	var addons := DirAccess.open(fixture["addons"])
	assert_int(_sync(fixture["project"], fixture["common"], true)).is_equal(ERR_FILE_NOT_FOUND)
	assert_bool(addons.is_link("Demo")).is_false()
	assert_bool(addons.dir_exists("Demo")).is_false()
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(OK)
	assert_int(_sync(fixture["project"], fixture["common"], true)).is_equal(OK)


func test_sync_rejects_missing_project_addons_directory() -> void:
	var temp := create_temp_dir("vendor_tests/missing_addons")
	var work := ProjectSettings.globalize_path(temp)
	_remove_tree(work)
	var project := work.path_join("project")
	var common := work.path_join("common")
	DirAccess.make_dir_recursive_absolute(project)
	DirAccess.make_dir_recursive_absolute(common.path_join("vendor/Demo"))
	_write_manifest(common, _manifest([_valid_entry()]))
	assert_int(_sync(project, common)).is_equal(ERR_CANT_OPEN)


func test_sync_rejects_missing_manifest_and_malformed_manifests() -> void:
	var fixture := _project("invalid_manifest")
	_add_demo(fixture)
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(ERR_INVALID_DATA)
	for text: String in [
		"{not json",
		"[]",
		JSON.stringify({"version": 2, "addons": []}),
		JSON.stringify({"version": 1, "addons": "not an array"}),
		_manifest(["not an object"]),
	]:
		_write_manifest(fixture["common"], text)
		assert_int(_sync(fixture["project"], fixture["common"])).is_equal(ERR_INVALID_DATA)


func test_sync_rejects_unsafe_or_misplaced_manifest_paths() -> void:
	var fixture := _project("unsafe_paths")
	_add_demo(fixture)
	var invalid_entries := [
		_valid_entry("", "addons/Demo"),
		_valid_entry("vendor/Demo", ""),
		_valid_entry("/vendor/Demo", "addons/Demo"),
		_valid_entry("vendor\\Demo", "addons/Demo"),
		_valid_entry("vendor//Demo", "addons/Demo"),
		_valid_entry("vendor/./Demo", "addons/Demo"),
		_valid_entry("vendor/../Demo", "addons/Demo"),
		_valid_entry("vendor/Demo", "addons/Demo/"),
		_valid_entry("other/Demo", "addons/Demo"),
		_valid_entry("vendor/Demo", "other/Demo"),
		_valid_entry("vendor/Demo", "addons/"),
		_valid_entry("vendor/Demo", "addons/One/Two"),
	]
	for entry: Variant in invalid_entries:
		_write_manifest(fixture["common"], _manifest([entry]))
		assert_int(_sync(fixture["project"], fixture["common"])).is_equal(ERR_INVALID_DATA)
	var addons := DirAccess.open(fixture["addons"])
	assert_bool(addons.is_link("Demo")).is_false()

	var duplicate := _project("duplicate_target")
	_add_demo(duplicate)
	_write_manifest(
		duplicate["common"],
		_manifest(
			[_valid_entry("vendor/Demo", "addons/Same"), _valid_entry("vendor/Demo", "addons/Same")]
		)
	)
	assert_int(_sync(duplicate["project"], duplicate["common"])).is_equal(ERR_INVALID_DATA)


func test_sync_rejects_missing_vendor_source_directory() -> void:
	var fixture := _project("missing_source")
	_write_manifest(fixture["common"], _manifest([_valid_entry()]))
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(ERR_FILE_NOT_FOUND)
	var addons := DirAccess.open(fixture["addons"])
	assert_bool(addons.is_link("Demo")).is_false()


func test_sync_refuses_conflicting_symlink_directory_or_file() -> void:
	var fixture := _project("conflicts")
	_add_demo(fixture)
	_write_manifest(fixture["common"], _manifest([_valid_entry()]))
	var addons := DirAccess.open(fixture["addons"])

	assert_int(addons.create_link("elsewhere", "Demo")).is_equal(OK)
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(ERR_ALREADY_EXISTS)
	assert_str(addons.read_link("Demo")).is_equal("elsewhere")
	DirAccess.remove_absolute(fixture["addons"].path_join("Demo"))

	DirAccess.make_dir_recursive_absolute(fixture["addons"].path_join("Demo"))
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(ERR_ALREADY_EXISTS)
	DirAccess.remove_absolute(fixture["addons"].path_join("Demo"))

	var file := FileAccess.open(fixture["addons"].path_join("Demo"), FileAccess.WRITE)
	file.store_string("keep")
	file.close()
	assert_int(_sync(fixture["project"], fixture["common"])).is_equal(ERR_ALREADY_EXISTS)
	assert_str(FileAccess.get_file_as_string(fixture["addons"].path_join("Demo"))).is_equal("keep")


func test_safe_relative_validates_every_segment() -> void:
	for valid: String in ["vendor/Demo", "a/b/c", "file.txt"]:
		assert_bool(_vendor._safe_relative(valid)).is_true()
	for invalid: String in [
		"",
		"/absolute",
		"vendor\\Demo",
		"a//b",
		"./a",
		"../a",
		"a/..",
		"a/.",
		"a/",
	]:
		assert_bool(_vendor._safe_relative(invalid)).is_false()
