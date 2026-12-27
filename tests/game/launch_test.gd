extends SceneTree
## Measure first use in an isolated real player. Compare runs with disposable
## driver caches as well as a second run with the same cache.
const Metrics := preload("res://ui/metrics.gd")
var _app
var _issues := 0
var _checks := 0


func _initialize() -> void:
    _exercise.call_deferred()


func _exercise() -> void:
    var profile := OS.get_environment("NOOKEN_QA_PROFILES")
    if DisplayServer.get_name()=="headless" or not profile.is_absolute_path() \
            or OS.get_data_dir()!=profile.path_join("data"):
        printerr("Use an isolated graphical profile with XDG_DATA_HOME set to its data directory")
        quit(2)
        return
    var before := Time.get_ticks_msec()
    if change_scene_to_file("res://world.tscn") != OK:
        quit(2)
        return
    var deadline := before + 45000
    var saw_screen := false
    while Time.get_ticks_msec() < deadline:
        if not saw_screen and current_scene and current_scene.has_node("LaunchScreen"):
            saw_screen = true
            if "--baseline" not in OS.get_cmdline_user_args():
                var status := current_scene.find_child("LoadingStage",true,false) as Label
                _check(status and status.get_theme_font_size("font_size") == Metrics.px(Metrics.SMALL),
                    "The stock loading message matches compact action text")
                var logo := current_scene.find_child("LaunchLogo",true,false) as TextureRect
                _check(logo and logo.accessibility_name == "Nooked"
                    and logo.texture.resource_path == "res://assets/art/nooken-logo-white.svg",
                    "Startup shows the Nooked logo")
            if "--capture-launch" in OS.get_cmdline_user_args():
                await RenderingServer.frame_post_draw
                root.get_texture().get_image().save_png(profile.path_join("launch.png"))
        if current_scene and current_scene.get("initialized") and not is_instance_valid(current_scene.startup):
            _app = current_scene
            break
        await process_frame
    _check(_app!=null,"Launcher reaches the playable island")
    if not _app:
        quit(1)
        return
    print("Startup ms ",Time.get_ticks_msec()-before)
    if "--baseline" not in OS.get_cmdline_user_args():
        _check(saw_screen,"The loading screen is visible before the island is initialized")
    _check(_app.db.area=="bay" and not _app.stage.footpath.active and not _app.mode
        and _app.stage.weather.mode=="Clear","Loading leaves the save, route and weather ready for play")
    for sample in ["StartupSamples","StartupPath","StartupWindow"]:
        _check(not _app.find_child(sample,true,false),sample + " is removed before play")
    if "--baseline" not in OS.get_cmdline_user_args():
        var weather = _app.stage.weather
        _check(weather._drops and weather._ripples and not weather._drops.visible and not weather._ripples.visible,
            "Weather resources are ready without showing precipitation")
    _check(not _app.ui.teaching() and _app.stage.nodes.has("cottage"),
        "First-use checks start in the permanent village")
    await _sample("walk",_app.stage.footpath.go.bind(Vector2(2.,5.)))
    await _sample("pockets",_app.open.bind("bag"))
    _check(_app.mode=="bag","Pockets is usable on its first open")
    _app.close_all()
    await _sample("settings",_app.open.bind("settings"))
    _check(_app.mode=="settings" and _app.ui.menu_book()!=null,"Settings is usable on its first open")
    _app.close_all()
    await _sample("build",_app.open.bind("build"))
    _check(_app.mode=="build","The build tools are usable on their first open")
    _app.close_all()
    await _sample("rain",_app.stage.weather.set_weather.bind("Rain"))
    _check(_app.stage.weather.mode=="Rain","Weather starts on demand")
    _app.stage.weather.set_weather("Clear")
    await _sample("room",_app.enter_room.bind("cottage"))
    _check(_app.db.area=="cottage","The first room opens")
    _app.quittable = true
    if "--baseline" not in OS.get_cmdline_user_args():
        process_frame.connect(_late_cues, CONNECT_ONE_SHOT)
    await _app.shutdown()
    print("QA checks ",_checks," issues ",_issues)
    quit(1 if _issues else 0)


# Simulate a wildlife visit and a UI signal during the final mixer drain.
func _late_cues() -> void:
    _app.sound.cue("bird")
    _app.sound.cue("click")
    var silent: bool = _app.sound._voices.all(func(voice): return voice.stream == null)
    _check(silent and _app.sound._bird.stream == null and not _app.stage.ecology.can_process(),
        "Closing the island prevents late cues from restarting audio")


func _check(ok: bool, description: String) -> void:
    _checks += 1
    if ok: print("PASS ",description)
    else:
        _issues += 1
        printerr("FAIL ",description)


func _compilations() -> int:
    return int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))


func _sample(label: String, action: Callable) -> void:
    var initial := _compilations()
    var peak := 0.
    var start := Time.get_ticks_usec()
    action.call()
    var until := start + 650000
    while Time.get_ticks_usec() < until:
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        peak = maxf(peak,(now-start)*.001)
        start = now
    print("First use ",label," max ms %.2f" % peak," draw compilations ",_compilations()-initial)
