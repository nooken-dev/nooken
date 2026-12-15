extends "res://qa/linux_desktop.gd"
## Walk the same lane twice using only this Godot process's input queue.
## Post-draw cadence measures the engine, not physical scanout or input lag.
const LEG_USEC := 1000000
const SHORT_LEGS := 6
var legs := SHORT_LEGS
# Start south of the desk and the residents' roaming paths. Each leg is ~3 m.
const START := Vector2(.16, 10.6)
var _draw_times := PackedInt64Array()
var _gpu := PackedFloat64Array()
var _viewport: RID

func _key(code: Key, down: bool):
    var event := InputEventKey.new()
    event.keycode = code
    event.physical_keycode = code
    event.pressed = down
    Input.parse_input_event(event)

func _draw_finished():
    _draw_times.append(Time.get_ticks_usec())
    var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_viewport)
    if is_finite(gpu) and gpu > 0.:
        _gpu.append(gpu)

func _distribution(values: PackedFloat64Array) -> Dictionary:
    if values.is_empty(): return {}
    values.sort()
    var n := values.size()
    return {"median": values[ceili(n * .5) - 1], "p95": values[ceili(n * .95) - 1],
        "p99": values[ceili(n * .99) - 1], "worst": values[-1]}

func _on_screen() -> bool:
    for screen in desk.screens.values():
        if not screen.is_visible_in_tree() or not game.stage.camera.is_position_in_frustum(screen.global_position):
            return false
    return true

func _walk(label: String):
    game.stage.arrive("bay", START, 0.)
    _key(KEY_W, true)
    await pause(.45)
    _key(KEY_W, false)
    _key(KEY_S, true)
    await pause(.45)
    _key(KEY_S, false)
    game.stage.arrive("bay", START, 0.)
    await pause(.65)
    feeds.refresh()
    _draw_times.clear()
    _gpu.clear()
    var previous: Vector2 = db.player
    var distance := 0.
    var visible := true
    var held: Key = KEY_NONE
    var start := Time.get_ticks_usec()
    feeds.stats.begin_measurement(feeds.clients)
    RenderingServer.frame_post_draw.connect(_draw_finished)
    while Time.get_ticks_usec() - start < LEG_USEC * legs:
        var leg := (Time.get_ticks_usec() - start) / LEG_USEC
        var key := KEY_W if leg % 2 == 0 else KEY_S
        if held != key:
            visible = visible and _on_screen()
            if held != KEY_NONE: _key(held, false)
            _key(key, true)
            held = key
        await process_frame
        distance += previous.distance_to(db.player)
        previous = db.player
    RenderingServer.frame_post_draw.disconnect(_draw_finished)
    _key(held, false)
    feeds.refresh()
    var detail: Dictionary = feeds.stats.finish_measurement(feeds.clients)
    check(distance > 8., label + " keyboard movement")
    check(_draw_times.size() > 1, label + " draw samples")
    if _draw_times.size() < 2: return
    var intervals := PackedFloat64Array()
    var over_10 := 0
    var over_16_7 := 0
    var over_33 := 0
    for i in range(1, _draw_times.size()):
        var dt := (_draw_times[i] - _draw_times[i-1]) * .001
        intervals.append(dt)
        if dt > 10.: over_10 += 1
        if dt > 16.7: over_16_7 += 1
        if dt > 33.: over_33 += 1
    var seconds := (_draw_times[-1] - _draw_times[0]) * .000001
    var results := {
        "case_name": label, "seconds": seconds, "walked_m": distance,
        "frames": intervals.size(), "fps": intervals.size() / seconds,
        "frame_ms": _distribution(intervals), "gpu_ms": _distribution(_gpu),
        "over_10_ms": over_10, "over_16_7_ms": over_16_7, "over_33_ms": over_33,
        "client_updates": detail.presented, "monitors": detail.monitors,
        "processing_ms": detail.processing_ms, "transfer_ms": detail.transfer_ms,
        "vsync": DisplayServer.window_get_vsync_mode()
    }
    samples.append(results)
    print("WALK ", JSON.stringify(results))
    if label == "three_apps":
        check(visible and _on_screen() and desk.screens.size() == 3, "All three screens stay in view at the turnarounds")
        var animated := false
        for monitor: Dictionary in detail.monitors:
            if monitor.monitor == 2 and monitor.state == "live" and monitor.presented > 5:
                animated = true
        check(detail.monitors.size() == 3 and detail.monitors.all(func(m): return m.state == "live"), "All three clients remain connected")
        check(animated, "GTK animation updates on the second 3D monitor during the walk")

func exercise():
    output = OS.get_environment("PUFFIN_WAYLAND_QA")
    if not output.is_absolute_path() or not OS.is_debug_build() or DisplayServer.get_name() == "headless":
        quit(2)
        return
    var profile := output.path_join("island")
    if DirAccess.dir_exists_absolute(profile):
        printerr("Use a fresh benchmark directory.")
        quit(2)
        return
    root.unfocusable = true
    await boot(profile)
    desk = game.monitors
    feeds = game.feeds
    if not feeds.nested:
        check(false, "Private Linux app displays required")
        await done()
        return
    game.force_input = true
    var args := OS.get_cmdline_user_args()
    if "--walk-long" in args: legs = 30
    if "--walk-ultra" in args:
        db.settings.quality = 3
        game.apply_settings()
        check(root.msaa_3d == Viewport.MSAA_8X, "Ultra uses 8x MSAA")
    if "--walk-exclusive" in args:
        root.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
        await pause(.6)
        check(root.size == DisplayServer.screen_get_size(root.current_screen), "Native resolution")
    if "--walk-unlocked" in args: game.set_vsync(false)
    _viewport = root.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(_viewport, true)
    feeds.toggle_stats()
    feeds.stats.hide()
    await _walk("island")
    game.stage.arrive("bay", START, 0.)
    desk.prepare_screens()
    var kinds := ["calculator", "animation", "editor"]
    for slot in kinds.size():
        var ok := await open_app(slot, kinds[slot])
        check(ok, "Launch " + kinds[slot])
        if not ok: break
        await keyboard(KEY_ESCAPE)
    if not desk.is_focused() and feeds.clients.size() == 3:
        await _walk("three_apps")
    check(samples.size() == 2, "Both walks completed in world view")
    RenderingServer.viewport_set_measure_render_time(_viewport, false)
    feeds.toggle_stats()
    game.force_input = false
    var report := FileAccess.open(output.path_join("high-refresh.json"), FileAccess.WRITE)
    check(report != null, "Write benchmark report")
    if report:
        report.store_string(JSON.stringify({
            "driver": DisplayServer.get_name(), "renderer": RenderingServer.get_video_adapter_name(),
            "method": RenderingServer.get_current_rendering_method(),
            "render_driver": RenderingServer.get_current_rendering_driver_name(),
            "refresh_hz": DisplayServer.screen_get_refresh_rate(root.current_screen),
            "quality": game.stage.light.quality, "msaa": root.msaa_3d,
            "size": [root.size.x, root.size.y], "samples": samples, "failures": failures
        }, "  "))
        report.close()
    for id in feeds.clients: feeds.close_app(id)
    await pause(.5)
    await done()
