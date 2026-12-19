extends SceneTree
## Use disposable game data and edit TOML files through the same poller as a player.
const App := preload("res://core/island.gd")
const Config := preload("res://config/game_config.gd")
const Appearance := preload("res://desktop/window_appearance.gd")
const Motion := preload("res://ui/hud_motion.gd")
const U := preload("res://ui/paint.gd")

var _failures := 0
var _checks := 0


func _initialize() -> void:
    _exercise.call_deferred()


func _exercise() -> void:
    var folder := ProjectSettings.globalize_path("user://").path_join("game-config-qa-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(folder)
    var master := folder.path_join("game.toml")
    var patch := folder.path_join("game.local.toml")
    var stock := FileAccess.get_file_as_string(Config.MASTER)
    _write(master, stock)
    var app := App.new()
    app.qa_path = folder.path_join("save")
    app.game_config = Config.new()
    app.game_config.paths = [master, patch]
    root.add_child(app)
    await app.started
    _check(Config.text("input","super_key","missing") == "windows", "The native parser reads the complete master file")
    _check(app.stage.walking_speed(false) == 2.94 and app.stage.weather.mode == "Clear", "Stock config starts with the usual world settings")
    _check(app.db.pocket_slots == 6, "Stock config uses the ordinary new island pocket capacity")
    var stock_paper := U.tint(U.PAPER)
    var window := Appearance.preferences({})
    _check(window.show_title_bar and window.show_border and window.border_width_px == 2.
        and window.show_shadow and window.shadow_quality == "medium", "Stock app windows use the draggable title bar and a slim border")
    app.db.settings.weather = "Snow"
    app.db.settings.lighting = "Day"
    app.db.settings.hud_animation = {"exit_ms": 290}
    app.db.settings[Appearance.PROFILE] = {"show_title_bar":true, "border_color":"#eb834b"}
    app.apply_settings()
    app.stage.zoom = 17.

    var night := stock.replace('lighting = "saved"','lighting = "night"')
    _replace(master, night)
    await _wait_for_reload(app.game_config, night, 0)
    _check(app.wall_clock_mode == "Night" and app.stage.night > .9 and app.db.settings.lighting == "Day",
        "Setting Night in the master relights the island without overwriting a saved Day preference")
    _replace(master, stock)
    await _wait_for_reload(app.game_config, stock, 0)
    _check(app.wall_clock_mode == "Day" and app.stage.night < .01, "Saved mode restores the previous island lighting")

    var edit := """
[preferences.world]
weather = "Rain"
[preferences.hud_animation]
exit_ms = 340
return_ms = 410
[desktop.windows]
show_title_bar = false
show_border = false
border_width_px = 22
border_color = "#184052"
corner_radius_px = 16
show_shadow = false
shadow_quality = "high"
shadow_size_px = 18
shadow_opacity = 0.63
[world.movement]
walk_speed = 3.45
[world.camera]
min_zoom_distance = 6.0
max_zoom_distance = 9.0
[builder.camera]
min_zoom_distance = 11.0
max_zoom_distance = 16.0
[photo.camera]
min_zoom_distance = 4.0
max_zoom_distance = 7.0
[ui.palette]
paper = "#a6b9c8"
"""
    _replace(patch, edit)
    await _wait_for_reload(app.game_config, edit)
    var motion := Motion.preferences(app.db.settings.hud_animation)
    _check(is_equal_approx(app.stage.walking_speed(false),3.45), "An atomic save updates live game movement")
    _check(U.tint(U.PAPER) == Color("a6b9c8"), "The shared UI palette picks up the patch")
    window = Appearance.preferences(app.db.settings[Appearance.PROFILE])
    _check(window.show_title_bar and window.border_color == "#eb834b" and not window.show_border
        and window.border_width_px == 12. and window.corner_radius_px == 16. and not window.show_shadow
        and window.shadow_quality == "high" and window.shadow_size_px == 18. and is_equal_approx(window.shadow_opacity,.63),
        "App appearance takes live TOML settings and keeps explicit player choices")
    _check(app.stage.weather.mode == "Snow" and motion.exit_ms == 290 and motion.return_ms == 410,
        "A patch provides defaults while explicit profile choices take precedence")
    _check(is_equal_approx(app.stage.distance,9.) and app.stage.zoom == 17.,
        "Narrower live camera limits clamp the rendered view and preserve the saved zoom")
    _check_zoom(app,6.,9.,"Walking")
    app.open("build")
    _check_zoom(app,11.,16.,"Builder")
    app.close_all()
    app.open("camera")
    _check_zoom(app,4.,7.,"Snapshot")
    app.close_all()

    var forced := edit + "\n[profile]\noverride_saved_preferences = true\n"
    _replace(patch, forced)
    await _wait_for_reload(app.game_config, forced)
    motion = Motion.preferences(app.db.settings.hud_animation)
    _check(app.stage.weather.mode == "Rain" and motion.exit_ms == 340, "The file can take precedence over saved choices")
    _check(app.db.settings.weather == "Snow" and app.db.settings.hud_animation.exit_ms == 290,
        "Effective settings leave the profile choices intact")
    window = Appearance.preferences(app.db.settings[Appearance.PROFILE])
    _check(not window.show_title_bar and window.border_color == "#184052"
        and app.db.settings[Appearance.PROFILE].show_title_bar,
        "The TOML override policy changes app appearance without overwriting the profile")

    var broken := "[world.movement\nwalk_speed = 2.0\n"
    _replace(patch, broken)
    await _wait_for_reload(app.game_config, broken)
    _check(is_equal_approx(app.stage.walking_speed(false),3.45) and app.stage.weather.mode == "Rain",
        "Malformed TOML leaves the previous snapshot active")

    var bounded := "[world.movement]\nwalk_speed = 100\n[ui.palette]\npaper = false\n"
    _replace(patch, bounded)
    await _wait_for_reload(app.game_config, bounded)
    _check(is_equal_approx(app.stage.walking_speed(false),4.) and U.tint(U.PAPER) == stock_paper,
        "The next valid save applies bounded values and uses the default for a mismatched type")

    DirAccess.remove_absolute(patch)
    await _wait_for_reload(app.game_config, null)
    _check(is_equal_approx(app.stage.walking_speed(false),2.94) and app.stage.weather.mode == "Snow",
        "Removing the patch restores the master and profile settings")
    await app.shutdown()
    print("GAME CONFIG %d checks, %d failures" % [_checks, _failures])
    quit(1 if _failures else 0)


func _check_zoom(app: App, minimum: float, maximum: float, mode: String) -> void:
    _wheel(MOUSE_BUTTON_WHEEL_UP)
    var near: float = app.stage.plan_zoom if app.stage.editing else app.stage.zoom
    _wheel(MOUSE_BUTTON_WHEEL_DOWN)
    var far: float = app.stage.plan_zoom if app.stage.editing else app.stage.zoom
    _check(is_equal_approx(near, minimum) and is_equal_approx(far, maximum),
        "%s mouse wheel stops at the configured near and far limits (%.2f, %.2f)" % [mode,near,far])


func _wheel(button: MouseButton) -> void:
    var event := InputEventMouseButton.new()
    event.button_index = button
    event.pressed = true
    event.position = root.get_visible_rect().size * .5
    event.global_position = event.position
    for i in 70: root.push_input(event,true)


func _wait_for_reload(config: Config, contents: Variant, layer := 1) -> void:
    var deadline := Time.get_ticks_msec() + 5000
    # Rejected edits do not emit the settings change signal. In that case
    # wait for the poller to attempt the file before checking the old values.
    while config._attempted.size() <= layer or config._attempted[layer] != contents:
        if Time.get_ticks_msec() >= deadline:
            _check(false,"Observe the config save before the reload timeout")
            return
        await create_timer(.05,true,false,true).timeout


func _write(path: String, contents: String) -> void:
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_string(contents)
    file.close()


func _replace(path: String, contents: String) -> void:
    var next := path + ".new"
    _write(next, contents)
    _check(DirAccess.rename_absolute(next, path) == OK, "Atomically save the TOML patch")


func _check(ok: bool, message: String) -> void:
    _checks += 1
    if ok: print("PASS ", message)
    else:
        _failures += 1
        printerr("FAIL ", message)
