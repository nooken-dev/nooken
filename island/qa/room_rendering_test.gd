extends "res://qa/ui_test.gd"

const ACTIVE_CAP := 120
const LOWER_CAP := 24


func exercise() -> void:
    if DisplayServer.get_name() == "headless":
        printerr("Run the idle rendering check with a display.")
        quit(2)
        return
    var profile := profile_root().path_join("room-rendering-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(profile)
    var patch := profile.path_join("room-rendering.toml")
    OS.set_environment("PUFFIN_GAME_CONFIG",patch)
    _write_config(patch,30,48)
    var viewport := root.get_viewport_rid()
    var normal := RenderingServer.viewport_get_update_mode(viewport)
    Engine.max_fps = ACTIVE_CAP
    await boot(profile)
    game.force_input = true
    var pacing = game.world_rendering
    var physics := Engine.physics_ticks_per_second
    if DisplayServer.get_name() == "Wayland" and OS.get_environment("PUFFIN_WAYLAND_NATIVE_FIFO") != "1":
        await _test_wayland_vsync(viewport,normal)
        game.set_vsync(false)
    var vsync := DisplayServer.window_get_vsync_mode()
    game.stage.arrive("bay",Vector2(.16,10.7),0.)
    check(await _until(func(): return not pacing.drawing) and Engine.max_fps == 96,
        "The outdoor view skips draws while polling for input at the higher outdoor rate")

    db.settings.weather = "Rain"
    game.apply_settings()
    check(await _until(func(): return not pacing.drawing) and game.stage.weather.mode == "Rain"
        and game.stage.weather._drops.visible,"Outdoor pacing keeps weather visible")
    var previous_yaw: float = game.stage.yaw
    game.stage.orbit += .48
    check(await _until(func(): return not is_equal_approx(game.stage.yaw,previous_yaw))
        and pacing.drawing and Engine.max_fps == ACTIVE_CAP,"Camera motion restores full outdoor rendering")
    check(await _until(func(): return not pacing.drawing),"Outdoor pacing resumes after the camera settles")

    db.settings.weather = "Clear"
    game.apply_settings()
    game.stage.arrive("cottage",Vector2(-1.,1.5),0.)
    check(await _until(func(): return not pacing.drawing) and Engine.max_fps == 60,
        "The still cottage resumes its own lower cadence")
    check(RenderingServer.viewport_get_update_mode(viewport) == RenderingServer.VIEWPORT_UPDATE_DISABLED,
        "Skip the main viewport while keeping the render loop available")
    check(RenderingServer.render_loop_enabled and Engine.physics_ticks_per_second == physics
        and DisplayServer.window_get_vsync_mode() == vsync,"Idle rendering keeps physics and VSync configured")
    var head: Node3D = game.stage.player._part[&"Head"]
    var pose := head.transform
    var clock: float = game.stage.clock
    await create_timer(.3).timeout
    check(not head.transform.is_equal_approx(pose) and game.stage.clock > clock,
        "The character keeps breathing and the room clock advances between draws")

    check(await _until(func(): return not pacing.drawing),"The cottage continues to skip redundant draws")
    var motion := InputEventMouseMotion.new()
    motion.position = Vector2(root.size) * .5
    motion.global_position = motion.position
    motion.relative = Vector2(1.,0.)
    root.push_input(motion,true)
    check(pacing.drawing and RenderingServer.viewport_get_update_mode(viewport) == normal
        and Engine.max_fps == ACTIVE_CAP,"Mouse movement restores full rendering in the input callback")

    check(await _until(func(): return not pacing.drawing),"Pacing resumes after moving the mouse")
    var at: Vector2 = db.player
    _walk(true)
    check(await _until(func(): return db.player.distance_to(at) > .1) and pacing.drawing
        and Engine.max_fps == ACTIVE_CAP,"Walking restores normal rendering while the player moves")
    _walk(false)
    check(await _until(func(): return not pacing.drawing),"Pacing resumes when interaction stops")
    game.open("settings",{"category":"graphics"})
    check(pacing.drawing and Engine.max_fps == ACTIVE_CAP,"Opening a panel through game navigation wakes the viewport")
    game.close_all()
    check(await _until(func(): return not pacing.drawing),"Pacing resumes after closing the panel")
    game.work_focus.enter()
    check(root.disable_3d and pacing.drawing and Engine.max_fps == ACTIVE_CAP,
        "Work Focus takes over the desktop at its usual cadence")
    game.work_focus.leave()
    check(await _until(func(): return not pacing.drawing),"Pacing resumes after leaving Work Focus")

    db.settings.frame_limit = LOWER_CAP
    game.configure_battery_saver()
    await create_timer(.5).timeout
    check(pacing.drawing and Engine.max_fps == LOWER_CAP,"Idle pacing respects a stricter FPS limit")
    db.settings.frame_limit = 0
    game.configure_battery_saver()
    check(await _until(func(): return not pacing.drawing),"Idle pacing can resume after clearing the manual limit")

    _write_config(patch,30,0)
    check(await _until(func(): return pacing._outdoor_fps == 0),"The game reloads the outdoor override")
    game.stage.arrive("bay",Vector2(.16,10.7),0.)
    await create_timer(.5).timeout
    check(pacing.drawing and Engine.max_fps == ACTIVE_CAP,"Disabling outdoor pacing restores normal outdoor rendering")
    game.stage.arrive("cottage",Vector2(-1.,1.5),0.)
    check(await _until(func(): return not pacing.drawing),"Outdoor overrides leave indoor pacing available")

    _write_config(patch,0,0)
    check(await _until(func(): return not pacing.enabled()),"The game reloads the idle FPS override")
    check(pacing.drawing and Engine.max_fps == ACTIVE_CAP,"Disabling pacing restores the viewport and launch cap")
    await done()


func _test_wayland_vsync(viewport: RID, normal: RenderingServer.ViewportUpdateMode) -> void:
    game.set_vsync(true)
    game.stage.arrive("bay",Vector2(.16,10.7),0.)
    check(await _until(func(): return Engine.max_fps == 48),
        "Callback-synchronized outdoor rendering uses the configured 48 FPS cap")
    check(RenderingServer.viewport_get_update_mode(viewport) == normal
        and DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED,
        "Outdoor idle leaves the viewport available for Wayland frame callbacks")

    _walk(true)
    check(await _until(func(): return Engine.max_fps == ACTIVE_CAP),
        "Walking lifts the synchronized idle cap")
    _walk(false)

    game.stage.arrive("cottage",Vector2(-1.,1.5),0.)
    check(await _until(func(): return Engine.max_fps == 30),
        "Callback-synchronized indoor rendering uses the configured 30 FPS cap")
    check(RenderingServer.viewport_get_update_mode(viewport) == normal
        and DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED,
        "Indoor idle leaves the viewport available for Wayland frame callbacks")


func _write_config(path: String, room_fps: int, outdoor_fps: int) -> void:
    var file := FileAccess.open(path,FileAccess.WRITE)
    file.store_string(("[world.rendering]\nroom_idle_fps = %d\nroom_idle_seconds = 0.25\n" +
        "outdoor_idle_fps = %d\noutdoor_idle_seconds = 0.25\n") % [room_fps,outdoor_fps])


func _walk(pressed: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = KEY_W
    event.physical_keycode = KEY_W
    event.pressed = pressed
    Input.parse_input_event(event)


func _until(ready: Callable) -> bool:
    var deadline := Time.get_ticks_msec() + 4000
    while not ready.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    return ready.call()
