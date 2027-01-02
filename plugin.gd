@tool
extends EditorPlugin

## On enabling Common in a Godot editor, link only the declared vendor addons.
## Never delete or replace existing paths: resolve collisions in the project.

const MANIFEST := "res://addons/common/vendor/addons.json"
const COMMON_ROOT := "res://addons/common/"
var _attempted := false


func _enter_tree() -> void:
    _sync_vendor_addons()


func _sync_vendor_addons() -> void:
    if _attempted:
        return
    _attempted = true
    if not FileAccess.file_exists(MANIFEST):
        push_error("Common: vendor manifest not found: " + MANIFEST)
        return
    var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
    if typeof(parsed) != TYPE_DICTIONARY:
        push_error("Common: invalid vendor manifest JSON")
        return
    if parsed.get("version") != 1 or typeof(parsed.get("addons")) != TYPE_ARRAY:
        push_error("Common: unsupported vendor manifest")
        return
    var project := ProjectSettings.globalize_path("res://").simplify_path()
    var common := ProjectSettings.globalize_path(COMMON_ROOT).simplify_path()
    var addons_access := DirAccess.open("res://addons")
    if addons_access == null:
        push_error("Common: cannot open project addons directory")
        return
    var seen := {}
    var changed := false
    for addon in parsed["addons"]:
        if typeof(addon) != TYPE_DICTIONARY:
            push_error("Common: malformed vendor entry")
            return
        if not addon.has("source") or not addon.has("target"):
            push_error("Common: incomplete vendor entry")
            return
        var source := str(addon["source"])
        var target := str(addon["target"])
        if not _safe_relative(source) or not _safe_relative(target):
            push_error("Common: invalid vendor paths")
            return
        if not source.begins_with("vendor/") or not target.begins_with("addons/"):
            push_error("Common: unexpected vendor mapping")
            return
        if target.trim_prefix("addons/").contains("/") or seen.has(target):
            push_error("Common: invalid or duplicated addon destination")
            return
        seen[target] = true
        var absolute_source := common.path_join(source).simplify_path()
        var absolute_target := project.path_join(target).simplify_path()
        if not DirAccess.dir_exists_absolute(absolute_source):
            push_error("Common: initialize nested submodule: " + absolute_source)
            continue
        if FileAccess.file_exists(absolute_target) or DirAccess.dir_exists_absolute(absolute_target):
            # Existing real directories or already-correct links are left untouched.
            if addons_access.is_link(absolute_target):
                var old_target := addons_access.read_link(absolute_target)
                if old_target == project.path_join("addons").path_to(absolute_source):
                    continue
            push_warning("Common: existing addon not replaced: " + absolute_target)
            continue
        if addons_access.is_link(absolute_target):
            push_warning("Common: existing broken addon link not replaced: " + absolute_target)
            continue
        var link_from := project.path_join("addons")
        var relative_source := link_from.path_to(absolute_source)
        var err := addons_access.create_link(relative_source, absolute_target)
        if err != OK:
            push_error("Common: failed to link " + target + ": " + error_string(err))
        else:
            changed = true
            print("Common: linked " + target + " -> " + relative_source)
    if changed:
        EditorInterface.get_resource_filesystem().scan.call_deferred()


func _safe_relative(value: String) -> bool:
    if value.is_empty() or value.begins_with("/") or value.contains("\\"):
        return false
    for segment in value.split("/"):
        if segment.is_empty() or segment == "." or segment == "..":
            return false
    return true
