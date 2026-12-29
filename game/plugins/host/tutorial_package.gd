extends RefCounted
## The tutorial is a trusted native package installed alongside the player.
const Release := preload("res://runtime/release_version.gd")
const FILE := "nooken-tutorial.zip"
const PREFIX := "plugins/native/tutorial/"
const API := 1

static var _checked := false
static var _entry: GDScript


static func entry() -> GDScript:
    if not _checked:
        _checked = true
        _entry = _load_entry()
    return _entry


static func _load_entry() -> GDScript:
    var path := _package_path()
    if not path.is_absolute_path() or not FileAccess.file_exists(path): return null
    var archive := ZIPReader.new()
    if archive.open(path) != OK:
        push_warning("Could not read the installed Nooken tutorial package.")
        return null
    var manifest: Variant = JSON.parse_string(archive.read_file(PREFIX + "manifest.json").get_string_from_utf8()) \
        if archive.file_exists(PREFIX + "manifest.json") else null
    var compatible: bool = manifest is Dictionary and manifest.get("id") == "nooken.tutorial" \
        and manifest.get("tutorial_api") == API and not Release.components(manifest.get("version")).is_empty() \
        and Release.minimum_error(manifest.get("min_game_version")).is_empty()
    var files := archive.get_files()
    archive.close()
    if not compatible or not files.has(PREFIX + "plugin.gd"):
        push_warning("The installed Nooken tutorial package is incompatible.")
        return null
    for file: String in files:
        var relative := file.trim_prefix(PREFIX)
        if not file.begins_with(PREFIX) or relative.is_absolute_path() or "\\" in relative \
                or "." in relative.split("/") or ".." in relative.split("/"):
            push_warning("The tutorial package contains a path outside its resource folder.")
            return null
    # Mount after validating the namespace, and keep existing game resources authoritative.
    if not ProjectSettings.load_resource_pack(path, false):
        push_warning("Could not mount the installed Nooken tutorial package.")
        return null
    var script := load("res://" + PREFIX + "plugin.gd") as GDScript
    return script if script and script.can_instantiate() else null


static func _package_path() -> String:
    var selected := OS.get_environment("NOOKEN_TUTORIAL_PACKAGE")
    if selected: return selected
    var installed := OS.get_data_dir().path_join("Nooken/SystemPlugins").path_join(FILE)
    if FileAccess.file_exists(installed): return installed
    var directory := ProjectSettings.globalize_path("res://")
    var project_archive := directory.path_join(FILE)
    if FileAccess.file_exists(project_archive): return project_archive
    if OS.has_feature("template"):
        directory = OS.get_executable_path().get_base_dir()
        if OS.get_name() == "macOS": directory = directory.path_join("../../..").simplify_path()
    return directory.path_join(FILE)
