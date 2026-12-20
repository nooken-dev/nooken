extends "res://qa/ui_test.gd"

const ACTIVE_CAP := 120
const LOWER_CAP := 24


func exercise() -> void:
    if DisplayServer.get_name() == "headless":
        printerr("Run the room rendering check with a display.")
        quit(2)
        return
    var profile := profile_root().path_join("room-rendering-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(profile)
    var patch := profile.path_join("room-rendering.toml")
    OS.set_environment("PUFFIN_GAME_CONFIG",patch)
    _write_config(patch,30)
    await boot(profile)
    game.force_input = true
    Engine.max_fps = ACTIVE_CAP
    var pacing = game.room_rendering
    var viewport := root.get_viewport_rid()
    var normal := RenderingServer.viewport_get_update_mode(viewport)
    var physics := Engine.physics_ticks_per_second
    var vsync := DisplayServer.window_get_vsync_mode()
    check(pacing.drawing and Engine.max_fps == ACTIVE_CAP,"Outdoors uses normal rendering")

    game.stage.arrive("cottage",Vector2(-1.,1.5),0.)
    check(await _until(func(): return not pacing.drawing),"The still cottage skips a viewport draw")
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

    _write_config(patch,0)
    check(await _until(func(): return not pacing.enabled()),"The game reloads the idle FPS override")
    check(pacing.drawing and Engine.max_fps == ACTIVE_CAP,"Disabling pacing restores the viewport and launch cap")
    await done()


func _write_config(path: String, fps: int) -> void:
    var file := FileAccess.open(path,FileAccess.WRITE)
    file.store_string("[world.rendering]\nroom_idle_fps = %d\nroom_idle_seconds = 0.25\n" % fps)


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
