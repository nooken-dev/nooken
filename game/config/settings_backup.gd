extends RefCounted
## Portable profile preferences. The island, linked files and machine state
## live outside this format, even when their indexes share settings.json.
const Config := preload("res://config/game_config.gd")
const Platform := preload("res://desktop/platform.gd")
const EXTENSION := "baysettings"
const FORMAT := "puffin-bay-settings"
const VERSION := 1
const MAX_BYTES := 4 * 1024 * 1024
const PREFERENCES := {
    TYPE_BOOL: [
        "battery_saver", "cinematic", "desktop_ctrl_alt", "directional", "focus", "fps", "fullscreen",
        "glove_cursor", "host_vsync", "media_large_text", "media_resume", "play_at_work", "reduced_motion",
        "repeat", "tailscale_pendant", "visor", "vsync", "watch", "wildlife",
    ],
    TYPE_FLOAT: [
        "ambience", "disc_rate", "effects", "footsteps", "frame_limit",
        "last_volume", "master", "music", "quality", "render_percent", "snap",
        "tape_rate", "volume", "watch_band",
    ],
    TYPE_STRING: [
        "app_theme", "accent_color", "character", "default_window_layout", "dock_position", "dock_visibility", "dock_density",
        "dock_width", "dock_app_titles", "launcher_view",
        "lighting", "pockets_position", "sharing_position", "station", "weather",
    ],
    TYPE_ARRAY: ["agent_characters", "dock_items", "hud_widget_order", "watch_hud_metrics"],
    TYPE_DICTIONARY: [
        "app_key_shortcuts", "app_shortcut_overrides", "hud_animation", "hud_shortcut_appearance", "hud_shortcuts", "hud_widgets", "linux_keybindings",
        "plugins",
    ],
}


static func folder(root: String) -> String:
    return Platform.host_path(root).path_join("Settings Backups")


static func create(db, config: Config) -> Dictionary:
    var snapshot := _snapshot(db, config)
    if snapshot.has("error"): return snapshot
    if snapshot.stock_settings and config.patch_sections(snapshot.stock_settings) == null:
        return {"error": L10n.text("Fix the error in Stock settings before making a backup.")}
    return _save_copy(db, snapshot, L10n.text("Settings"))


static func read(path: String, config: Config) -> Dictionary:
    if path.get_extension().to_lower() != EXTENSION:
        return {"error": L10n.text("Choose a Nooken .baysettings backup.")}
    var source := _read_text(path)
    if source.has("error"): return source
    var data: Variant = JSON.parse_string(source.text)
    if not data is Dictionary or data.get("format") != FORMAT or data.get("version") != VERSION \
            or not data.get("preferences") is Dictionary or not data.get("stock_settings") is String:
        return {"error": L10n.text("This file isn’t a supported Nooken settings backup.")}
    for key: String in ["outfit", "hat", "hair", "skin", "key_level"]:
        data.preferences.erase(key)
    if _portable(data.preferences) != data.preferences:
        return {"error": L10n.text("This backup contains invalid preferences.")}
    if data.stock_settings and (not config.profile_patch or config.patch_sections(data.stock_settings) == null):
        return {"error": L10n.text("This backup’s Stock settings can’t be loaded by this profile.")}
    return data


static func restore(db, config: Config, data: Dictionary) -> String:
    var previous := _snapshot(db, config)
    if previous.has("error"): return previous.error
    var copy := _save_copy(db, previous, L10n.text("Settings before restore"))
    if copy.has("error"): return copy.error
    var patch_changed: bool = previous.stock_settings != data.stock_settings
    if patch_changed and _write_patch(config.profile_patch, data.stock_settings) != OK:
        return L10n.text("Couldn’t restore Stock settings. Check the save folder permissions.")

    var settings: Dictionary = db.settings.duplicate()
    for keys: Array in PREFERENCES.values():
        for key: String in keys: settings.erase(key)
    settings.merge(data.preferences)
    if not db.persist("settings", settings):
        if patch_changed and _write_patch(config.profile_patch, previous.stock_settings) != OK:
            return "Couldn’t finish restoring settings. The previous settings are in " + copy.path.get_file() + "."
        return L10n.text("Couldn’t save restored preferences. Check the save folder permissions.")
    db.settings = settings
    return ""


static func _portable(settings: Dictionary) -> Dictionary:
    var result := {}
    for type: int in PREFERENCES:
        for key: String in PREFERENCES[type]:
            var value: Variant = settings.get(key)
            if type == TYPE_FLOAT:
                if (value is int or value is float) and is_finite(float(value)): result[key] = value
            elif typeof(value) == type:
                result[key] = value
    return result


static func _snapshot(db, config: Config) -> Dictionary:
    var stock := ""
    if config.profile_patch:
        var source := _read_text(config.profile_patch)
        if source.has("error") and source.code != ERR_FILE_NOT_FOUND: return source
        stock = source.get("text", "")
    return {"format": FORMAT, "version": VERSION, "preferences": _portable(db.settings), "stock_settings": stock}


static func _save_copy(db, data: Dictionary, label: String) -> Dictionary:
    var dest := folder(db.root)
    if DirAccess.make_dir_recursive_absolute(dest) != OK:
        return {"error": L10n.text("Couldn’t create the settings backup folder.")}
    var stamp := Time.get_datetime_string_from_system().replace("T", " ").replace(":", "-")
    var path := dest.path_join("%s %s %s.%s" % [label, stamp, str(db.native.uid()).left(8), EXTENSION])
    var body := JSON.stringify(data, "\t", true, true)
    if body.to_utf8_buffer().size() > MAX_BYTES:
        return {"error": L10n.text("These settings exceed the backup size limit.")}
    if FileAccess.file_exists(path) or _write_text(path, body) != OK:
        return {"error": L10n.text("Couldn’t save the settings backup. Check the folder permissions and free space.")}
    return {"path": path}


static func _read_text(path: String) -> Dictionary:
    var input := FileAccess.open(path, FileAccess.READ)
    if not input:
        return {"error": "Couldn’t read " + path.get_file() + ".", "code": FileAccess.get_open_error()}
    if input.get_length() > MAX_BYTES:
        return {"error": L10n.text("This settings file is too large."), "code": ERR_FILE_CORRUPT}
    return {"text": input.get_as_text()}


static func _write_patch(path: String, source: String) -> Error:
    if source: return _write_text(path, source)
    return DirAccess.remove_absolute(path) if FileAccess.file_exists(path) else OK


static func _write_text(path: String, text: String) -> Error:
    var pending := path + ".%d.tmp" % Time.get_ticks_usec()
    var output := FileAccess.open(pending, FileAccess.WRITE)
    if not output: return FileAccess.get_open_error()
    output.store_string(text)
    output.flush()
    var error := output.get_error()
    output.close()
    if error == OK: error = DirAccess.rename_absolute(pending, path)
    if error != OK: DirAccess.remove_absolute(pending)
    return error
