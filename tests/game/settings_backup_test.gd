extends "res://qa/ui_test.gd"

const Backup := preload("res://config/settings_backup.gd")
const Config := preload("res://config/game_config.gd")
const Effects := preload("res://world/graphics_effects.gd")
const CUSTOM := {"emissive_bloom": 0, "camera_damping": 75, "turn_damping": 83}
const STOCK := "[ui.motion]\nduration_scale = 0.75\n"


func _press(id: String) -> void:
    var button := game.ui.overlay.find_child(id, true, false) as Button
    check(button != null and not button.disabled, id + " is available")
    if button: button.pressed.emit()
    await process_frame


func _write(path: String, source: String) -> void:
    var file := FileAccess.open(path, FileAccess.WRITE)
    check(file != null, "Open " + path.get_file() + " in the test profile")
    if file: file.store_string(source)


func exercise() -> void:
    var profiles := profile_root().path_join("settings-backup-%d" % Time.get_ticks_usec())
    await boot(profiles.path_join("source"))
    db.settings.master = 0.38
    db.settings.app_theme = "light"
    db.settings.graphics_effects = CUSTOM.duplicate()
    db.settings.hud_shortcuts = {"top": ["bag"], "bottom": ["camera"]}
    db.settings.key_level = 0.66
    db.settings.personal_apps = [{"path": "/private/example-only"}]
    _write(db.root.path_join("Studio/source.txt"), "Source island notes")
    _write(game.game_config.profile_patch, STOCK)
    game.open("settings", {"category": "system"})
    await _press("Backups")
    await _press("CreateBackup")
    var source_dir := Backup.folder(db.root)
    var copies := DirAccess.get_files_at(source_dir)
    check(copies.size() == 1 and game.mode == "backup" and not game.checking_quit,
        "Make a settings copy without closing the island")
    if copies.is_empty():
        await done()
        return
    var path := source_dir.path_join(copies[0])
    var data := Backup.read(path, game.game_config)
    check(data.get("stock_settings") == STOCK and data.get("preferences", {}).get("app_theme") == "light",
        "Read the preferences and TOML override in the portable backup")
    check(Effects.saved(data.preferences) == CUSTOM, "Back up disabled effects, strengths and detail sliders")
    var raw := FileAccess.get_file_as_string(path)
    check(not "/private/example-only" in raw and not "Source island notes" in raw and not "island.json" in raw,
        "Exclude local apps, documents and island data")
    check(not data.preferences.has("key_level"), "Exclude the retired desk key level from new backups")
    await _press("RestoreBackup")
    check(game.mode == "confirm_quit", "Restoring from history asks for confirmation")
    await _press("CancelQuit")
    check(game.mode == "backup", "Cancel returns to backup history")
    await _press("MenuBack")
    check(game.mode == "settings" and game.args.category == "system", "Back returns to System")
    db.settings.erase("personal_apps")
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await process_frame

    var target := profiles.path_join("destination")
    await boot(target)
    db.settings.master = 0.9
    db.settings.app_theme = "dark"
    db.settings.graphics_effects = {"soft_shadows": 90}
    db.settings.hud_shortcuts = {"top": [], "bottom": []}
    db.settings.fps = true
    db.settings.tutorial_step = 6
    var document := target.path_join("Studio/notes.txt")
    _write(document, "Destination island notes")
    _write(game.game_config.profile_patch, "[ui.motion]\nduration_scale = 0.4\n")
    var bad := profiles.path_join("invalid.baysettings")
    var legacy := profiles.path_join("legacy.baybackup")
    var legacy_sound := profiles.path_join("legacy-sound.baysettings")
    _write(bad, '{"format":"nooken-settings","version":1,"preferences":{"where":["bay"]},"stock_settings":""}')
    _write(legacy, raw)
    data.preferences.key_level = 0.66
    _write(legacy_sound, JSON.stringify(data))
    game.open("backup")
    game.modules.options._confirm_settings_restore(bad)
    game.modules.options._confirm_settings_restore(legacy)
    check(game.mode == "backup" and db.settings.master == 0.9,
        "An invalid settings backup or a full-island archive leaves the destination alone")

    # This is the selected-file callback shared by the native and Linux pickers.
    game.modules.options._confirm_settings_restore(legacy_sound)
    check(game.mode == "confirm_quit", "Import an older settings backup from another profile")
    var old_id: int = game.get_instance_id()
    db = null
    await _press("ApproveQuit")
    var deadline := Time.get_ticks_msec() + 30000
    var reopened: Node
    while not reopened and Time.get_ticks_msec() < deadline:
        await process_frame
        for child in root.get_children():
            if child is App and child.get_instance_id() != old_id and child.initialized:
                reopened = child
                break
    check(reopened != null, "Reload the destination with restored settings")
    if not reopened:
        quit(1)
        return
    game = reopened
    db = game.db
    check(db.root == target and is_equal_approx(AudioServer.get_bus_volume_linear(0), 0.38) and not game.ui.U.Palette.dark,
        "Apply the backed-up sound and appearance in the ordinary startup path")
    check(db.settings.hud_shortcuts.bottom == ["camera"] and not db.settings.get("fps", false),
        "Restore the backed-up pins and defaults")
    check(Effects.saved(db.settings) == CUSTOM and game.stage._damping_rate < game.stage._follow_damping
        and not game.stage.light.env.glow_enabled, "Replace the previous effect choices and apply the restored tuning")
    check(not db.settings.has("key_level"), "Ignore the retired desk key level in an older backup")
    check(Config.number("ui.motion", "duration_scale", 1., 0., 2.) == 0.75,
        "Reload the backed-up TOML override")
    check(db.settings.tutorial_step == 6 and FileAccess.get_file_as_string(document) == "Destination island notes"
        and not FileAccess.file_exists(target.path_join("Studio/source.txt")),
        "Keep the destination’s progress and local documents")
    var saved := DirAccess.get_files_at(Backup.folder(target))
    check(saved.size() == 1 and saved[0].begins_with("Settings before restore"), "Keep a copy of the old settings")
    if saved.size() == 1:
        var rollback := Backup.read(Backup.folder(target).path_join(saved[0]), game.game_config)
        check(rollback.get("preferences", {}).get("master") == 0.9, "The rollback holds the previous preferences")
        check(Effects.saved(rollback.preferences) == {"soft_shadows": 90}, "Keep the previous effects in the rollback")
    await done()
