extends SceneTree
## Use disposable game data and edit TOML files through the same poller as a player.
const App := preload("res://runtime/island.gd")
const Actor := preload("res://world/people/actor.gd")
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
    OS.set_environment("NOOKEN_GAME_CONFIG_SOURCE",master)
    OS.set_environment("NOOKEN_GAME_CONFIG",patch)
    _check_polling(patch)
    _check_palette_snapshots(folder)
    await _check_animation_snapshots(folder)
    var app := App.new()
    app.qa_path = folder.path_join("save")
    root.add_child(app)
    await app.started
    _check(Config.text("input","super_key","missing") == "windows", "The native parser reads the complete master file")
    _check(app.stage.walking_speed(false) == 2.94 and app.stage.weather.mode == "Clear", "Stock config starts with the usual world settings")
    _check(app.db.pocket_slots == 6, "Stock config uses the ordinary new island pocket capacity")
    var stock_paper := U.tint(U.PAPER)
    var original_appearance := "dark" if U.Palette.dark else "light"
    for appearance in ["light","dark"]:
        U.apply_theme(appearance)
        var frame := Appearance.settings()
        _check(not frame.show_title_bar and frame.show_border and frame.border_width_px == 4.
            and frame.border_color == U.color(&"desktop.window_border") and frame.corner_radius_px == 12. and not frame.show_shadow,
            "Stock %s windows use a rounded 4 px palette border with no title bar or shadow" % appearance)
    U.apply_theme(original_appearance)
    var window := Appearance.settings()
    var stock_border: Color = window.border_color
    app.db.settings.weather = "Snow"
    app.db.settings.lighting = "Day"
    app.db.settings.hud_animation = {"exit_ms": 290}
    var old_window_settings := {"show_title_bar":true, "border_color":"#eb834b"}
    app.db.settings.window_appearance = old_window_settings.duplicate()
    app.apply_settings()
    app.stage.zoom = 17.

    var night := stock.replace('lighting = "saved"','lighting = "night"')
    _replace(master, night)
    await _wait_for_reload(app.game_config, master, night)
    _check(app.wall_clock_mode == "Night" and app.stage.night > .9 and app.db.settings.lighting == "Day",
        "Setting Night in the master relights the island without overwriting a saved Day preference")
    _replace(master, stock)
    await _wait_for_reload(app.game_config, master, stock)
    _check(app.wall_clock_mode == "Day" and app.stage.night < .01, "Saved mode restores the previous island lighting")
    await _check_fragments(app,folder.path_join(Config.FRAGMENTS),patch)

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
show_shadow = true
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
    await _wait_for_reload(app.game_config, patch, edit)
    var motion := Motion.preferences(app.db.settings.hud_animation)
    _check(is_equal_approx(app.stage.walking_speed(false),3.45), "An atomic save updates live game movement")
    _check(U.tint(U.PAPER) == Color("a6b9c8"), "The shared UI palette picks up the patch")
    window = Appearance.settings()
    _check(not window.show_title_bar and window.border_color == Color("184052") and not window.show_border
        and window.border_width_px == 12. and window.corner_radius_px == 16. and window.show_shadow
        and window.shadow_quality == "high" and window.shadow_size_px == 18. and is_equal_approx(window.shadow_opacity,.63),
        "App appearance uses the live TOML even with older saved choices")
    _check(app.stage.weather.mode == "Snow" and motion.exit_ms == 290 and motion.return_ms == 410,
        "A patch provides defaults while explicit profile choices take precedence")
    _check(is_equal_approx(app.stage.distance,9.) and app.stage.zoom == 17.,
        "Narrower live camera limits clamp the rendered view and preserve the saved zoom")
    _check_zoom(app,6.,9.,"Walking")
    app.open("build")
    _check_zoom(app,11.,16.,"Builder")
    app.close_all()
    app.stage.free_cam = true
    _check_zoom(app,4.,7.,"Free camera")
    app.stage.free_cam = false

    var forced := edit + "\n[profile]\noverride_saved_preferences = true\n"
    _replace(patch, forced)
    await _wait_for_reload(app.game_config, patch, forced)
    motion = Motion.preferences(app.db.settings.hud_animation)
    _check(app.stage.weather.mode == "Rain" and motion.exit_ms == 340, "The file can take precedence over saved choices")
    _check(app.db.settings.weather == "Snow" and app.db.settings.hud_animation.exit_ms == 290,
        "Effective settings leave the profile choices intact")
    _check(Appearance.settings() == window and app.db.settings.window_appearance == old_window_settings,
        "Changing the profile policy leaves the TOML window appearance in control")

    var broken := "[world.movement\nwalk_speed = 2.0\n"
    _replace(patch, broken)
    await _wait_for_reload(app.game_config, patch, broken)
    _check(is_equal_approx(app.stage.walking_speed(false),3.45) and app.stage.weather.mode == "Rain"
        and U.tint(U.PAPER) == Color("a6b9c8"),
        "Malformed TOML leaves the previous snapshot active")

    var bounded := '[world.movement]\nwalk_speed = 100\n[ui.palette]\npaper = false\n[desktop.windows]\nborder_color = "invalid"\n'
    _replace(patch, bounded)
    await _wait_for_reload(app.game_config, patch, bounded)
    _check(is_equal_approx(app.stage.walking_speed(false),4.) and U.tint(U.PAPER) == stock_paper
        and Appearance.settings().border_color == stock_border,
        "The next valid save applies bounded values and uses the default for a mismatched type")

    DirAccess.remove_absolute(patch)
    await _wait_for_reload(app.game_config, patch, null)
    _check(is_equal_approx(app.stage.walking_speed(false),2.94) and app.stage.weather.mode == "Snow",
        "Removing the patch restores the master and profile settings")
    await app.shutdown()
    print("GAME CONFIG %d checks, %d failures" % [_checks, _failures])
    quit(1 if _failures else 0)


func _check_polling(patch: String) -> void:
    var first := '[poll]\r\nlabel = "café"\r\n'
    var second := '[poll]\r\nlabel = "cafè"\r\n'
    var staged := patch + ".new"
    # Prepare equal-length versions within one FileAccess timestamp tick.
    for attempt in 3:
        _write(patch, first)
        _write(staged, second)
        if FileAccess.get_modified_time(patch) == FileAccess.get_modified_time(staged): break
    _check(FileAccess.get_modified_time(patch) == FileAccess.get_modified_time(staged)
        and FileAccess.get_size(patch) == FileAccess.get_size(staged), "Matching save timestamps and sizes")
    var config := Config.new()
    root.add_child(config)
    config.stop()
    var initial := Config.revision
    var labels := []
    config.changed.connect(func(_sections: Array): labels.append(Config.local_value("poll", "label")))
    config._poll()
    _check(DirAccess.rename_absolute(staged, patch) == OK, "Replace a same-size local patch")
    config._poll()
    _check(Config.revision == initial and Config.text("poll", "label", "") == "café" and labels.is_empty(),
        "The first observation of a save leaves the old snapshot active")
    config._poll()
    config._poll()
    _check(Config.revision == initial + 1 and labels == ["cafè"],
        "The second matching poll applies a same-timestamp Unicode edit exactly once")

    _write(patch, '[poll]\nlabel = "')
    config._poll()
    _write(patch, first)
    config._poll()
    _check(labels == ["cafè"], "Completing a partial save starts a fresh two-poll wait")
    config._poll()
    _check(labels == ["cafè", "café"], "The completed save replaces the partial edit")
    DirAccess.remove_absolute(patch)
    config._poll()
    _write(patch, first)
    config._poll()
    config._poll()
    _check(Config.revision == initial + 2 and labels.size() == 2,
        "A one-poll disappearance and identical rewrite do not publish a snapshot")
    config.free()
    DirAccess.remove_absolute(patch)


func _check_palette_snapshots(folder: String) -> void:
    # Resolve before any island or appearance watcher exists, including during changed.
    var stock := U.color(U.PAPER)
    var path := folder.path_join(Config.STOCK_PATCH)
    _write(path, """[ui.palette]
paper = "$qa_sheet"
[ui.colors]
qa_sheet = "#19375480"
[ui.palette.light.qa]
chip = "#123456"
[ui.palette.shared.qa]
chip_text = "#234567"
chip_border = "#345678"
chip_custom = "#456789"
""")
    var config := Config.new()
    root.add_child(config)
    _check(U.color(U.PAPER) == stock, "Warm the bundled color before a profile is selected")
    var seen := []
    config.changed.connect(func(_sections: Array): seen.append(U.color(U.PAPER)))
    config.use_profile(folder)
    _check(seen == [Color("19375480")] and U.color("paper") == Color("19375480"),
        "A profile replaces pre-launch Paint colors before notifying listeners")
    _check(U.color(&"qa.chip") == Color("123456") and U.foreground("qa.chip") == Color("234567")
        and U._border(&"qa.chip") == Color("345678") and U.Palette.resolve("qa.chip", "custom") == Color("456789")
        and U.color("qa.chip") == Color("123456"), "Grouped roles keep usage-specific overrides separate")
    config.use_profile("")
    _check(U.color(U.PAPER) == stock and U.Palette.named_color("qa.chip", "surface") == null,
        "Switching away from a profile drops its colors and added roles")
    config.use_profile(folder)
    _check(U.color(U.PAPER) == Color("19375480"), "Switching back restores the profile color")

    var replacement := Config.new()
    replacement.paths = [folder.path_join("absent.toml")]
    root.add_child(replacement)
    _check(U.color(U.PAPER) == stock, "Replacing GameConfig with an empty snapshot restores bundled colors")
    replacement.use_profile(folder)
    config.free()
    _check(U.color(U.PAPER) == Color("19375480"), "Removing the older GameConfig keeps the new profile")
    replacement.free()
    _check(U.color(U.PAPER) == stock, "Removing the active GameConfig discards its colors")
    DirAccess.remove_absolute(path)


func _check_pose(actor: Actor, gesture: float, steps: float, message: String) -> void:
    var age := actor._age
    actor.pose(0., "", .05)
    _check(actor._age == age + .05 * gesture and actor._gait.cadence == .8 * steps, message)


func _check_animation_snapshots(folder: String) -> void:
    var actor := Actor.new()
    actor.setup("otter")
    _check_pose(actor, 1., 1., "A pose before GameConfig starts uses the default rates")
    var path := folder.path_join(Config.STOCK_PATCH)
    _write(path, "[world.animation]\ncharacter_gesture_speed = 1.75\nfootstep_cadence = 1.13\n")
    var config := Config.new()
    root.add_child(config)
    config.use_profile(folder)
    _check_pose(actor, 1.75, 1.13, "The next pose uses the profile's gesture speed and cadence")
    var invalid := '[world.animation]\ncharacter_gesture_speed = false\nfootstep_cadence = "fast"\n'
    _replace(path, invalid)
    await _wait_for_reload(config, path, invalid)
    _check_pose(actor, 1., 1., "Wrong types fall back to the default animation rates")
    var bounded := "[world.animation]\ncharacter_gesture_speed = 0\nfootstep_cadence = 4\n"
    _replace(path, bounded)
    await _wait_for_reload(config, path, bounded)
    _check_pose(actor, .25, 1.6, "A live edit clamps each animation rate independently")
    config.use_profile("")
    _check_pose(actor, 1., 1., "Leaving a profile restores both rates")
    config.use_profile(folder)
    _check_pose(actor, .25, 1.6, "Reopening a profile restores the edited rates")
    config.free()
    _check_pose(actor, 1., 1., "Unloading GameConfig clears the last animation rates")
    actor.free()
    DirAccess.remove_absolute(path)


func _check_fragments(app: App, folder: String, patch: String) -> void:
    var config := app.game_config
    var early := folder.path_join("20-motion.toml")
    var late := folder.path_join("90-overrides.toml")
    var first := folder.path_join("10-overrides.toml")
    var button := U.button(app.ui.overlay,"Fragment probe",Callable(),U.PAPER)
    var style: StyleBoxFlat = button.get_theme_stylebox("normal")
    var original := style.bg_color
    DirAccess.make_dir_recursive_absolute(folder)
    _write(folder.path_join("notes.txt"),"This text is outside the configuration.")
    var stock_fragment := "[world.movement]\nwalk_speed = 3.2\nrun_speed = 5.2\n"
    var upper_fragment := '[world.movement]\nwalk_speed = 3.6\n[ui.colors]\ndialog_surface = "#a6b9c8"\n[ui.palette]\npaper = "$dialog_surface"\nactive = "#2b8a78"\n[ui.palette.shared.desktop]\nwindow_border = "#394657"\n'
    _replace(late,upper_fragment)
    _replace(early,stock_fragment)
    await _wait_for_reload(config,late,upper_fragment)
    _check(is_equal_approx(app.stage.walking_speed(false),3.6)
        and is_equal_approx(app.stage.walking_speed(true),5.2),
        "Discover a new folder, merge sibling settings, and let the later filename win")
    _check(style.bg_color == Color("a6b9c8"),"A new palette fragment repaints an existing control")
    _check(Appearance.settings().border_color == Color("394657"),"The default app outline follows the live desktop border role")

    var edited := upper_fragment.replace("#a6b9c8","#a37935")
    edited += '\n[desktop.windows]\nborder_color = "accent"\n'
    _replace(late,edited)
    await _wait_for_reload(config,late,edited)
    _check(style.bg_color == Color("a37935"),"Saving an existing fragment updates its variable live")
    _check(Appearance.settings().border_color == Color("2b8a78"),"An explicit accent outline follows the active color")

    var local := "[world.movement]\nwalk_speed = 3.9\n"
    _replace(patch,local)
    await _wait_for_reload(config,patch,local)
    _check(is_equal_approx(app.stage.walking_speed(false),3.9),"The local patch applies after all fragments")
    DirAccess.remove_absolute(patch)
    await _wait_for_reload(config,patch,null)
    _check(is_equal_approx(app.stage.walking_speed(false),3.6),"Removing the local patch restores the last fragment")

    _check(DirAccess.rename_absolute(late,first) == OK,"Rename a fragment without changing its contents")
    await _wait_for_reload(config,first,edited)
    _check(is_equal_approx(app.stage.walking_speed(false),3.2),"A fragment rename updates merge precedence")

    var broken := "[world.movement\nwalk_speed = 2.0\n"
    var changed := stock_fragment.replace("3.2","3.15")
    _replace(first,broken)
    _replace(early,changed)
    await _wait_for_reload(config,first,broken)
    _check(is_equal_approx(app.stage.walking_speed(false),3.2) and style.bg_color == Color("a37935"),
        "A malformed fragment preserves the complete previous snapshot")
    _replace(first,edited)
    await _wait_for_reload(config,first,edited)
    _check(is_equal_approx(app.stage.walking_speed(false),3.15),"Fixing the fragment applies the pending edits together")

    DirAccess.remove_absolute(first)
    DirAccess.remove_absolute(early)
    await _wait_for_reload(config,early,null)
    _check(is_equal_approx(app.stage.walking_speed(false),2.94) and style.bg_color == original,
        "Deleting both TOML fragments restores the master and bundled defaults")
    button.queue_free()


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


func _wait_for_reload(config: Config, path: String, contents: Variant) -> void:
    var deadline := Time.get_ticks_msec() + 5000
    # Rejected edits do not emit the settings change signal. In that case
    # wait for the poller to attempt the file before checking the old values.
    while _attempted_contents(config,path) != contents:
        if Time.get_ticks_msec() >= deadline:
            _check(false,"Observe the config save before the reload timeout")
            return
        await create_timer(.05,true,false,true).timeout


func _attempted_contents(config: Config, path: String) -> Variant:
    for entry: Array in config._attempted:
        if entry[0] == path: return entry[1]
    return null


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
