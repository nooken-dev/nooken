class_name GameConfig
extends Timer
## One snapshot of the game's TOML settings. Accessors are safe before the
## island starts so scenes and small standalone QA scripts can use them too.

const MASTER := "res://game.toml"
const LOCAL := "game.local.toml"
const STOCK_PATCH := "stock-settings.toml"
const FRAGMENTS := "config.d"
const POLL_SECONDS := .35
const PaletteNames := preload("res://config/palette_names.gd")
const Platform := preload("res://desktop/platform.gd")
static var _active: GameConfig
static var revision := 0
static var _sections: Dictionary = {}
static var _local_sections: Dictionary = {}
static var _bundled: Dictionary = {}
static var _bundled_loaded := false

var paths: PackedStringArray
var profile_patch := ""
var _masters: PackedStringArray
var _parser: RefCounted
var _watch: RefCounted
var _watch_inputs: Variant
var _watch_paths: PackedStringArray
var _observed: Array = []
var _attempted: Array = []

signal changed(sections: Array)


static func active() -> GameConfig:
    return _active if is_instance_valid(_active) else null


func _ready() -> void:
    _active = self
    _replace_sections({}, {})
    if not ClassDB.class_exists("GameConfigParser"): return
    _parser = ClassDB.instantiate("GameConfigParser")
    if ClassDB.class_exists("GameConfigWatch") and OS.get_environment("NOOKEN_WSLG") != "1" \
            and not OS.has_environment("WSL_DISTRO_NAME") and not OS.has_environment("WSL_INTEROP"):
        _watch = ClassDB.instantiate("GameConfigWatch")
        _watch_inputs = PackedStringArray()
    if paths.is_empty(): _configure_paths()
    _poll(true,true)
    ignore_time_scale = true
    process_mode = Node.PROCESS_MODE_ALWAYS
    timeout.connect(_poll)
    start(POLL_SECONDS)


func _exit_tree() -> void:
    if _active == self:
        _active = null
        _replace_sections({}, {})


## A launch can reuse this service across test saves. Never carry the last
## island's overrides into the new save or edit the player's manual TOML.
func use_profile(folder: String) -> void:
    var next := Platform.host_path(folder).path_join(STOCK_PATCH) if folder else ""
    if next == profile_patch: return
    profile_patch = next
    if _parser:
        _configure_paths()
        _poll(true,true)


static func _same_path(a: String, b: String) -> bool:
    a = ProjectSettings.globalize_path(a).simplify_path()
    b = ProjectSettings.globalize_path(b).simplify_path()
    return a.nocasecmp_to(b)==0 if OS.get_name()=="Windows" else a==b


func _configure_paths() -> void:
    var source := OS.get_environment("NOOKEN_GAME_CONFIG_SOURCE")
    var selected := OS.get_environment("NOOKEN_GAME_CONFIG")
    _masters = [source if source else MASTER]
    var folder := _masters[0].get_base_dir()
    if not source and OS.has_feature("template"):
        folder = OS.get_executable_path().get_base_dir()
        if OS.get_name() == "macOS": folder = folder.path_join("../../..").simplify_path()
        _masters.append(folder.path_join(MASTER.get_file()))
    paths = _masters.duplicate()
    var manual := selected if selected else folder.path_join(LOCAL)
    if profile_patch:
        if _same_path(profile_patch,manual) or _same_path(profile_patch,_masters[0]):
            profile_patch = ""
        else:
            paths.append(profile_patch)
    paths.append(manual)


static func _layer_files(master: String) -> PackedStringArray:
    var files := PackedStringArray([master])
    var folder := master.get_base_dir().path_join(FRAGMENTS)
    var directory := DirAccess.open(folder)
    if not directory: return files
    directory.include_hidden = true
    var names := directory.get_files()
    names.sort()
    for name in names:
        if name.get_extension().to_lower() == "toml": files.append(folder.path_join(name))
    return files


func _poll(immediate := false, opening_profile := false) -> void:
    # Arm the watch *before* reading the last poll's inputs. A new input list
    # always gets a full scan, as does the second poll of a pending save.
    if _watch_inputs != null:
        if _watch.sources_unchanged(_watch_inputs) and not immediate \
                and paths == _watch_paths and is_same(_observed, _attempted):
            return
        _watch_paths = paths.duplicate()
        _watch_inputs = PackedStringArray()
    var files := PackedStringArray()
    for path in paths:
        if path in _masters:
            if _watch_inputs != null:
                _watch_inputs.append(ProjectSettings.globalize_path(path.get_base_dir().path_join(FRAGMENTS)))
            files.append_array(_layer_files(path))
        else: files.append(path)
    var sources := _read_sources(files, _watch_inputs)
    # A file may briefly disappear or contain part of an edit during a save.
    # Wait for the same contents on two polls and compare text, since several
    # atomic replaces can happen within one filesystem timestamp tick.
    if not immediate and sources != _observed:
        _observed = sources
        return
    if sources == _attempted:
        _observed = _attempted
        return
    _observed = sources
    _attempted = sources
    var local := {}
    var stock := Array(_layer_files(MASTER))
    var values: Variant = _merge_sources(sources, _parser, stock, local)
    if values == null and opening_profile:
        # Never reuse the previous island's settings when a new profile's
        # patch is damaged. Leave the bad file in place for manual recovery.
        local.clear()
        if profile_patch:
            var base := sources.filter(func(entry: Array): return entry[0] != profile_patch)
            values = _merge_sources(base, _parser, stock, local)
        if values == null:
            values = {}
            local.clear()
    if values == null: return
    var sections := {}
    var local_sections := {}
    _index_sections(values, "", sections)
    _index_sections(local, "", local_sections)
    _set_sections(sections, local_sections)


func _set_sections(sections: Dictionary, local_sections: Dictionary) -> void:
    var modified := []
    for key: String in sections.keys() + _sections.keys() + local_sections.keys() + _local_sections.keys():
        if key not in modified and (_sections.get(key) != sections.get(key)
                or _local_sections.get(key) != local_sections.get(key)):
            modified.append(key)
    _replace_sections(sections, local_sections)
    if not modified.is_empty(): changed.emit(modified)


# Publish both layers before listeners run. Starting and removing a service
# can also replace the snapshot without emitting changed.
static func _replace_sections(sections: Dictionary, local_sections: Dictionary) -> void:
    _sections = sections
    _local_sections = local_sections
    revision += 1


static func _read_sources(files: PackedStringArray, watch: Variant = null) -> Array:
    var sources: Array = []
    for path in files:
        var file := FileAccess.open(path, FileAccess.READ)
        if file:
            if watch != null: watch.append(file.get_path_absolute())
            sources.append([path, file.get_as_text()])
        else:
            var error := FileAccess.get_open_error()
            if watch != null:
                if error == ERR_FILE_NOT_FOUND:
                    watch.append(ProjectSettings.globalize_path(path))
                else:
                    watch.clear()
                    watch = null
            sources.append([path, null if error == ERR_FILE_NOT_FOUND else error])
    return sources


static func _merge_sources(sources: Array, parser: RefCounted, stock := [],
        local := {}) -> Variant:
    var values := {}
    # An export’s res:// is the packed data, even when globalize_path points
    # at the same folder as an external master beside the executable.
    var source_project := not OS.has_feature("template")
    for entry: Array in sources:
        var source: Variant = entry[1]
        if source == null: continue
        if source is int:
            push_warning("Nooken config kept its previous settings. Cannot read %s (%s)." % [entry[0], error_string(source)])
            return null
        var parsed: Dictionary = parser.parse(source)
        if parsed.has("error"):
            push_warning("Nooken config kept its previous settings. %s\n%s" % [entry[0], parsed.error])
            return null
        PaletteNames.migrate(parsed.values)
        _merge_tables(values, parsed.values)
        if not stock.is_empty() and not stock.any(func(path: String):
            return path == entry[0] or (source_project and _same_path(path, entry[0]))):
            _merge_tables(local, parsed.values.duplicate(true))
    return values


static func stock_sources() -> Array:
    return _read_sources(_layer_files(MASTER))


func patch_sections(source: String) -> Variant:
    if not _parser: return null
    var parsed: Dictionary = _parser.parse(source)
    if parsed.has("error"): return null
    var sections := {}
    _index_sections(parsed.values, "", sections)
    return sections


static func bundled_values() -> Dictionary:
    if not ClassDB.class_exists("GameConfigParser"): return {}
    var parser: RefCounted = ClassDB.instantiate("GameConfigParser")
    var values: Variant = _merge_sources(stock_sources(), parser)
    return values if values is Dictionary else {}


static func _merge_tables(target: Dictionary, patch: Dictionary) -> void:
    for key in patch:
        var value: Variant = patch[key]
        if value is Dictionary and target.get(key) is Dictionary:
            _merge_tables(target[key], value)
        else:
            target[key] = value


static func _index_sections(values: Dictionary, path: String, sections: Dictionary) -> void:
    var entries := {}
    for key in values:
        if values[key] is Dictionary:
            _index_sections(values[key], key if path.is_empty() else path + "." + key, sections)
        else:
            entries[key] = values[key]
    if not entries.is_empty(): sections[path] = entries


static func watch(owner: Node, sections: Array, callback: Callable) -> void:
    if not is_instance_valid(_active): return
    var source := _active
    var notify := func(modified: Array) -> void:
        if not callback.is_valid(): return
        if sections.is_empty() or sections.any(func(section): return section in modified):
            callback.call()
    source.changed.connect(notify)
    owner.tree_exiting.connect(func():
        if is_instance_valid(source) and source.changed.is_connected(notify): source.changed.disconnect(notify), CONNECT_ONE_SHOT)


static func _value(section: String, key: String, fallback: Variant = null) -> Variant:
    var entries: Variant = _sections.get(section)
    return entries.get(key, fallback) if entries is Dictionary else fallback


## Only values set by Stock settings, a manual patch or an alternate master.
static func local_value(section: String, key: String) -> Variant:
    var entries: Dictionary = _local_sections.get(section, {})
    return entries.get(key)


static func _numeric(value: Variant) -> bool:
    return (value is int or value is float) and is_finite(float(value))


static func integer(section: String, key: String, fallback: int, minimum := -2147483648, maximum := 2147483647) -> int:
    var value: Variant = _value(section, key)
    if not _numeric(value) or floorf(float(value)) != float(value): return fallback
    return int(clampf(float(value), minimum, maximum))


static func number(section: String, key: String, fallback: float, minimum := -INF, maximum := INF) -> float:
    var value: Variant = _value(section, key)
    return clampf(float(value), minimum, maximum) if _numeric(value) else fallback


static func flag(section: String, key: String, fallback: bool) -> bool:
    var value: Variant = _value(section, key)
    return value if value is bool else fallback


static func text(section: String, key: String, fallback: String, choices: Array = []) -> String:
    var value: Variant = _value(section, key)
    return value if value is String and (choices.is_empty() or value in choices) else fallback


static func color(section: String, key: String, fallback: Color) -> Color:
    var value: Variant = color_value(section, key)
    return value if value is Color else fallback


static func color_value(section: String, key: String, bundled := false, variables := PackedStringArray()) -> Variant:
    return resolve_color(_color_setting(section, key, bundled), variables)


static func has_bundled_color(section: String, key: String) -> bool:
    var value: Variant = _color_setting(section, key, true)
    return value is String and (value.begins_with("$") or Color.html_is_valid(value))


static func local_color_value(section: String, key: String, variables: PackedStringArray) -> Variant:
    var local: Variant = local_value(section, key)
    if local != null: return resolve_color(local, variables)
    return resolve_color(_value(section, key), variables, true)


static func bundled_color_value(section: String, key: String, variables: PackedStringArray) -> Variant:
    return resolve_color(_color_setting(section, key, true), variables, false, true)


static func resolve_color(value: Variant, variables: PackedStringArray, require_local_variable := false,
        bundled_only := false) -> Variant:
    if not value is String: return null
    if not value.begins_with("$"):
        return Color.html(value) if not require_local_variable and Color.html_is_valid(value) else null
    # Named colors may point to another variable. Reject loops rather than
    # letting a malformed local patch recurse while repainting the interface.
    var visited := {}
    while value is String and value.begins_with("$"):
        var name := PaletteNames.current(value.substr(1))
        if visited.has(name): return null
        visited[name] = true
        value = null
        # Local variables take priority over a bundled accent, including at the shared scope.
        for source: String in (["bundled"] if bundled_only else ["local", "effective", "bundled"]):
            for table in variables:
                var local: Variant = local_value(table, name)
                var hex: Variant = local if source == "local" else _color_setting(table, name, source == "bundled")
                if not hex is String: continue
                var needs_local := require_local_variable and (source == "bundled" or local == null)
                if Color.html_is_valid(hex): return null if needs_local else Color.html(hex)
                if hex.begins_with("$"):
                    require_local_variable = needs_local
                    value = hex
                    break
            if value != null: break
    return null


static func _color_setting(section: String, key: String, bundled: bool) -> Variant:
    if not bundled: return _value(section, key)
    if not _bundled_loaded and ClassDB.class_exists("GameConfigParser"):
        _bundled_loaded = true
        _index_sections(bundled_values(), "", _bundled)
    var entries: Dictionary = _bundled.get(section, {})
    return entries.get(key)


static func _coordinates(section: String, key: String, count: int) -> Array:
    var value: Variant = _value(section, key)
    return value if value is Array and value.size() == count and value.all(_numeric) else []


static func vector2(section: String, key: String, fallback: Vector2) -> Vector2:
    var values := _coordinates(section, key, 2)
    var result := Vector2(values[0], values[1]) if not values.is_empty() else fallback
    return result if result.is_finite() else fallback


static func vector3(section: String, key: String, fallback: Vector3) -> Vector3:
    var values := _coordinates(section, key, 3)
    var result := Vector3(values[0], values[1], values[2]) if not values.is_empty() else fallback
    return result if result.is_finite() else fallback


static func array(section: String, key: String, fallback: Array) -> Array:
    var value: Variant = _value(section, key)
    return value.duplicate(true) if value is Array else fallback.duplicate(true)


static func prefers_file(section: String, key: String) -> bool:
    return flag("profile", "override_saved_preferences", false) and _value(section, key) != null


static func preferred(saved: Dictionary, section: String, key: String, fallback: Variant, choices: Array = []) -> Variant:
    var profile_value: Variant = saved.get(key)
    if profile_value != null and not prefers_file(section, key): return profile_value
    # A value of the wrong type in TOML leaves an existing profile choice in place.
    var default: Variant = profile_value if profile_value != null else fallback
    match typeof(fallback):
        TYPE_BOOL: return flag(section, key, bool(default))
        TYPE_INT: return integer(section, key, int(default))
        TYPE_FLOAT: return number(section, key, float(default))
        TYPE_STRING: return text(section, key, str(default), choices)
        TYPE_ARRAY: return array(section, key, default if default is Array else fallback)
        _: return default
