extends SceneTree
## Compare staged island and sandbox projects without starting external apps.
## Post-draw intervals time the renderer, before compositor presentation.

const SANDBOX := "res://sandbox/sandbox.tscn"
const CASES := ["idle", "orbit", "projector"]
const ORBIT_PERIOD := 8.
const ORBIT_RADIANS := .55
const FEED_SIZE := Vector2i(960, 540)
const FEED_HZ := 30.
const FEED_SLOT := 0
const SOFTWARE_ADAPTERS := ["llvmpipe", "lavapipe", "swiftshader", "softpipe", "basic render"]

var _game: Node
var _sandbox := false
var _world_rendering: Object
var _camera: Camera3D
var _bearing := 0.
var _viewport: RID
var _measure_viewport := true
var _drawing := false
var _resized := false
var _draws := PackedInt64Array()
var _gpu_ms := PackedFloat64Array()
var _cpu_ms := PackedFloat64Array()
var _feed: ImageTexture
var _feed_frames: Array[Image] = []
var _feed_frame := -1
var _playback_sample := -1
var _feed_uploads := 0
var _result_dir := ""


func _initialize() -> void:
    _run.call_deferred()


func _run() -> void:
    _result_dir = OS.get_environment("NOOKEN_SANDBOX_PERF_RESULT")
    var data_dir := _result_dir.path_join("data").simplify_path()
    var profile_dir := OS.get_environment("NOOKEN_QA_PROFILES").simplify_path()
    if not _result_dir.is_absolute_path() or not OS.get_user_data_dir().simplify_path().begins_with(data_dir + "/"):
        _fail("Use the Linux performance runner with a disposable user data directory.")
        return
    if not profile_dir.begins_with(_result_dir.simplify_path() + "/"):
        _fail("Use a disposable browser profile under the result directory.")
        return
    if DisplayServer.get_name() != "Wayland":
        _fail("The fixture requires a rendered Wayland window.")
        return
    var adapter := RenderingServer.get_video_adapter_name().to_lower()
    var software := RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_CPU
    software = software or SOFTWARE_ADAPTERS.any(func(name: String) -> bool: return adapter.contains(name))
    if software and OS.get_environment("NOOKEN_SANDBOX_PERF_ALLOW_SOFTWARE") != "1":
        _fail("Expected a hardware adapter. Found " + adapter)
        return

    var seconds := _seconds("NOOKEN_SANDBOX_PERF_SECONDS", 30., 1800.)
    var warmup := _seconds("NOOKEN_SANDBOX_PERF_WARMUP", 8., 120.)
    if seconds <= 0. or warmup <= 0.:
        _fail("Use positive sample and warm-up durations up to 1800 and 120 seconds.")
        return

    _sandbox = OS.get_environment("NOOKEN_SANDBOX_PERF_SCENE") == "sandbox"
    if _sandbox and not ResourceLoader.exists(SANDBOX):
        _fail("The staged project does not contain the sandbox scene.")
        return
    var launch := load("res://world.tscn") as PackedScene
    if not launch:
        _fail("The staged project does not contain the normal launcher.")
        return

    seed(40821)
    var entry := launch.instantiate()
    root.add_child(entry)
    current_scene = entry
    var deadline := Time.get_ticks_msec() + 90000
    var ready := OS.get_environment("NOOKEN_PLAYER_READY")
    while Time.get_ticks_msec() < deadline:
        await process_frame
        if current_scene == null or current_scene == entry: continue
        if FileAccess.file_exists(ready) or (not _sandbox and current_scene.get("initialized") == true): break
        if _sandbox and current_scene.scene_file_path == SANDBOX and current_scene.is_node_ready(): break
    _game = current_scene
    if not _game or _game == entry or (_game.scene_file_path == SANDBOX) != _sandbox:
        _fail("The normal launcher did not open the requested scene.")
        return
    if not _sandbox and _game.get("initialized") != true:
        _fail("The island did not finish starting.")
        return

    var mode := OS.get_environment("NOOKEN_SANDBOX_PERF_MODE")
    var cases := OS.get_environment("NOOKEN_SANDBOX_PERF_CASES").split(",", false)
    if cases.is_empty():
        cases = PackedStringArray(["orbit"] if mode == "uncapped" else ["idle", "orbit"])
        if _sandbox and mode != "uncapped" and _game.get("band_stage"):
            cases.append("projector")
    var seen := {}
    for name: String in cases:
        if name not in CASES or (name == "projector" and (not _sandbox or not _game.get("band_stage"))):
            _fail("Unsupported case in the staged scene: " + name)
            return
        if seen.has(name):
            _fail("Select each benchmark case once.")
            return
        seen[name] = true

    _world_rendering = _game.get("world_rendering")
    if not _world_rendering: _world_rendering = _game.get("room_rendering")
    _camera = _game.camera if _sandbox else _game.stage.camera
    if not is_instance_valid(_camera):
        _fail("The staged scene has no active test camera.")
        return
    _bearing = _game.navigation.yaw if _sandbox else _game.stage.orbit
    if OS.get_environment("NOOKEN_SANDBOX_PERF_WINDOW") == "fullscreen":
        root.mode = Window.MODE_FULLSCREEN
    _viewport = root.get_viewport_rid()
    _measure_viewport = OS.get_environment("NOOKEN_SANDBOX_PERF_TIMINGS") != "0"
    RenderingServer.viewport_set_measure_render_time(_viewport, _measure_viewport)
    var saver = _game.get("battery_saver")
    print("SANDBOX_PERF_ENV ", JSON.stringify({
        "scene": "sandbox" if _sandbox else "island",
        "revision": OS.get_environment("NOOKEN_BUILD_REVISION"),
        "engine": Engine.get_version_info().string,
        "project_version": ProjectSettings.get_setting("application/config/version"),
        "adapter": RenderingServer.get_video_adapter_name(),
        "adapter_vendor": RenderingServer.get_video_adapter_vendor(),
        "adapter_type": RenderingServer.get_video_adapter_type(),
        "adapter_api": RenderingServer.get_video_adapter_api_version(),
        "software_adapter": software,
        "renderer": RenderingServer.get_current_rendering_method(),
        "driver": RenderingServer.get_current_rendering_driver_name(),
        "display": DisplayServer.get_name(),
        "wslg": OS.get_environment("NOOKEN_WSLG") == "1",
        "ssh_environment": OS.has_environment("SSH_CONNECTION"),
        "mode": mode,
        "viewport_timings": _measure_viewport,
        "battery_source_available": saver != null and saver.supported(),
        "ground_style": _game.ground_style if _sandbox else null,
        "island_quality": _game.stage.light.quality if not _sandbox else null,
        "frame_source": "viewport_post_draw",
    }))
    for name: String in cases:
        if not await _case(name, seconds, warmup): return
    RenderingServer.viewport_set_measure_render_time(_viewport, false)
    if not _sandbox and _game.has_method("shutdown"): await _game.shutdown()
    print("SANDBOX_PERF_DONE ", cases.size())
    quit()


func _seconds(key: String, fallback: float, limit: float) -> float:
    var value := OS.get_environment(key)
    if value.is_empty(): return fallback
    var number := value.to_float()
    return number if value.is_valid_float() and is_finite(number) and number > 0. and number <= limit else -1.


func _case(name: String, duration: float, warmup: float) -> bool:
    if _sandbox: _game.navigation.center()
    _orbit(0.)
    if name == "projector" and not _open_projector():
        return _fail("Could not attach the synthetic projector and band.")

    var epoch := Time.get_ticks_usec()
    var warm_until := epoch + roundi(warmup * 1000000.)
    while Time.get_ticks_usec() < warm_until:
        _drive(name, (Time.get_ticks_usec() - epoch) * .000001)
        await process_frame

    var size := root.size
    var expected := OS.get_environment("NOOKEN_SANDBOX_PERF_EXPECT_SIZE")
    if not expected.is_empty() and expected != "%dx%d" % [size.x, size.y]:
        return _fail("Mapped viewport is %dx%d. Expected %s." % [size.x, size.y, expected])
    if OS.get_environment("NOOKEN_SANDBOX_PERF_WINDOW") == "fullscreen":
        if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
            return _fail("The compositor did not grant the requested fullscreen window.")
    if name == "projector" and not _projector_visible():
        return _fail("The projector, video surface, or playing band is not visible after warm-up.")

    _resized = false
    _draws.clear()
    _gpu_ms.clear()
    _cpu_ms.clear()
    _feed_uploads = 0
    var hz := DisplayServer.screen_get_refresh_rate(root.current_screen)
    var vsync := DisplayServer.window_get_vsync_mode()
    var fps_cap := Engine.max_fps
    var focused := root.has_focus()
    var start_unix := Time.get_unix_time_from_system()
    var start_us := Time.get_ticks_usec()
    var stop_us := start_us + roundi(duration * 1000000.)
    var basis := _camera.global_basis
    var camera_range := 0.
    print("SANDBOX_PERF_BEGIN ", JSON.stringify({
        "case": name, "start_unix_s": start_unix, "start_ticks_us": start_us,
        "warmup_s": (start_us - epoch) * .000001, "requested_s": duration,
    }))
    root.size_changed.connect(_mark_resize)
    RenderingServer.frame_pre_draw.connect(_pre_draw)
    RenderingServer.frame_post_draw.connect(_post_draw)
    while Time.get_ticks_usec() < stop_us:
        _drive(name, (Time.get_ticks_usec() - epoch) * .000001)
        if name == "orbit":
            camera_range = maxf(camera_range, basis.z.angle_to(_camera.global_basis.z))
        await process_frame
    root.size_changed.disconnect(_mark_resize)
    RenderingServer.frame_pre_draw.disconnect(_pre_draw)
    RenderingServer.frame_post_draw.disconnect(_post_draw)
    var end_us := Time.get_ticks_usec()
    var end_unix := Time.get_unix_time_from_system()
    var elapsed := (end_us - start_us) * .000001
    if _resized or root.size != size:
        return _fail("The viewport was resized during the " + name + " case.")
    if name == "orbit" and camera_range < .01:
        return _fail("The camera did not orbit during the measured window.")
    if name == "projector" and (not _projector_visible() or _feed_uploads < 2):
        return _fail("The synthetic video or band stopped during the measured window.")
    if name != "idle" and _draws.size() < 2:
        return _fail("No usable viewport intervals in the " + name + " case.")

    var intervals := PackedFloat64Array()
    for index in range(1, _draws.size()):
        intervals.append((_draws[index] - _draws[index - 1]) * .001)
    var target_hz := float(fps_cap)
    if is_finite(hz) and hz > 0. and vsync != DisplayServer.VSYNC_DISABLED:
        target_hz = minf(target_hz, hz) if target_hz > 0. else hz
    var late_threshold := 1500. / target_hz if target_hz > 0. and fps_cap == Engine.max_fps else 0.
    var uncapped_requested := OS.get_environment("NOOKEN_SANDBOX_PERF_MODE") == "uncapped"
    var uncapped_settings := fps_cap == 0 and Engine.max_fps == 0 and vsync == DisplayServer.VSYNC_DISABLED
    var late_count := 0
    for interval in intervals:
        if late_threshold > 0. and interval >= late_threshold: late_count += 1

    print("SANDBOX_PERF_CASE ", JSON.stringify({
        "case": name, "start_unix_s": start_unix, "end_unix_s": end_unix,
        "start_ticks_us": start_us, "end_ticks_us": end_us, "seconds": elapsed,
        "draws": _draws.size(), "fps": _draws.size() / elapsed,
        "frame_ms": _distribution(intervals), "gpu_ms": _distribution(_gpu_ms),
        "render_cpu_ms": _distribution(_cpu_ms), "late_intervals": late_count if late_threshold > 0. else null,
        "late_threshold_ms": late_threshold if late_threshold > 0. else null,
        "late_pct": 100. * late_count / intervals.size() if late_threshold > 0. and not intervals.is_empty() else null,
        "size": [size.x, size.y], "scale": root.scaling_3d_scale, "msaa": root.msaa_3d,
        "window_mode": DisplayServer.window_get_mode(), "vsync": vsync,
        "refresh_hz": hz if is_finite(hz) and hz > 0. else null,
        "max_fps_start": fps_cap, "max_fps_end": Engine.max_fps,
        "uncapped_settings": uncapped_settings if uncapped_requested else null,
        "focused_start": focused, "focused_end": root.has_focus(),
        "camera_travel_rad": camera_range, "synthetic_uploads": _feed_uploads,
    }))

    if OS.get_environment("NOOKEN_SANDBOX_PERF_CAPTURE") == "1" and not await _capture(name, size):
        return false
    if name == "projector": _close_projector()
    return true


func _capture(name: String, size: Vector2i) -> bool:
    if name == "orbit":
        _orbit(ORBIT_RADIANS)
    elif name == "projector":
        _feed.update(_feed_frames[5])
        _game.devices.playback_sampled.emit(FEED_SLOT, {"state": "paused", "position": 12.})
    await create_timer(.65).timeout
    var image := root.get_texture().get_image()
    var path := _result_dir.path_join(name + ".png")
    if not image or image.is_empty() or image.get_size() != size or image.save_png(path) != OK:
        return _fail("Could not save the full viewport at " + path)
    return true


func _drive(name: String, elapsed: float) -> void:
    if name == "orbit":
        _orbit(ORBIT_RADIANS * sin(elapsed * TAU / ORBIT_PERIOD))
    elif name == "projector":
        var frame := floori(elapsed * FEED_HZ)
        if frame != _feed_frame:
            _feed.update(_feed_frames[frame % _feed_frames.size()])
            _feed_frame = frame
            _feed_uploads += 1
        var playback := floori(elapsed * 2.)
        if playback != _playback_sample:
            _game.devices.playback_sampled.emit(FEED_SLOT, {"state": "playing", "position": 8. + elapsed})
            _playback_sample = playback


func _orbit(offset: float) -> void:
    if _sandbox: _game.navigation.yaw = _bearing + offset
    else: _game.stage.orbit = _bearing + offset


func _open_projector() -> bool:
    var desktop = _game.desktop
    var feeds = desktop.host.feeds
    var surface_script := load("res://sandbox/desktop/surface.gd") as GDScript
    if not feeds or feeds.clients.has(FEED_SLOT) or not surface_script:
        return false

    var surface: Control = surface_script.new()
    surface.setup(desktop.host, FEED_SLOT)
    for index in 12:
        var frame := Image.create_empty(FEED_SIZE.x, FEED_SIZE.y, false, Image.FORMAT_RGBA8)
        frame.fill(Color("#193b51"))
        frame.fill_rect(Rect2i(0, 276, FEED_SIZE.x, 264), Color("#355d67"))
        frame.fill_rect(Rect2i(42, 42, 876, 10), Color("#edd184"))
        frame.fill_rect(Rect2i(78 + 57 * index, 114, 172, 278), Color("#eea684"))
        frame.fill_rect(Rect2i(50, 462, 860, 6), Color("#9bd8c5"))
        frame.fill_rect(Rect2i(50, 462, 74 + 71 * index, 6), Color("#edd184"))
        _feed_frames.append(frame)
    _feed = ImageTexture.create_from_image(_feed_frames[0])
    feeds.clients[FEED_SLOT] = {"width": FEED_SIZE.x, "height": FEED_SIZE.y, "state": "live"}
    feeds.images[FEED_SLOT] = _feed
    desktop.attach(FEED_SLOT, "firefox", "Synthetic playback", surface, desktop.workspace, false)
    surface.update_client(feeds.info(FEED_SLOT), _feed, false)
    _game.devices.present_site(FEED_SLOT, "youtube")
    var view = desktop.frame("app%d" % FEED_SLOT)
    return view != null and view.in_world


func _projector_visible() -> bool:
    var screen: Node3D = _game.devices.get_node_or_null("YouTubeDevice0/Screen/LiveBrowser")
    if not screen or not screen.is_visible_in_tree() or not _game.band_stage.is_visible_in_tree():
        return false
    return _camera.is_position_in_frustum(screen.global_position)


func _close_projector() -> void:
    _game.devices.playback_sampled.emit(FEED_SLOT, {"state": "stopped"})
    _game.devices.present_site(FEED_SLOT, "")
    _game.desktop.detach("app%d" % FEED_SLOT)
    _game.desktop.host.feeds.clients.erase(FEED_SLOT)
    _game.desktop.host.feeds.images.erase(FEED_SLOT)
    _feed = null
    _feed_frames.clear()


func _mark_resize() -> void:
    _resized = true


func _pre_draw() -> void:
    # Skipping the root viewport need not suppress the engine's draw signals.
    _drawing = RenderingServer.viewport_get_update_mode(_viewport) != RenderingServer.VIEWPORT_UPDATE_DISABLED
    if _world_rendering:
        var drawing: Variant = _world_rendering.get("drawing")
        if drawing is bool and not drawing: _drawing = false


func _post_draw() -> void:
    if not _drawing: return
    _draws.append(Time.get_ticks_usec())
    if not _measure_viewport: return
    var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_viewport)
    var cpu := RenderingServer.viewport_get_measured_render_time_cpu(_viewport)
    if is_finite(gpu) and gpu > 0.: _gpu_ms.append(gpu)
    if is_finite(cpu) and cpu > 0.: _cpu_ms.append(cpu)


func _distribution(values: PackedFloat64Array) -> Dictionary:
    if values.is_empty(): return {}
    values.sort()
    var count := values.size()
    return {
        "n": count,
        "p50": values[ceili(count * .5) - 1],
        "p95": values[ceili(count * .95) - 1],
        "p99": values[ceili(count * .99) - 1],
        "max": values[-1],
    }


func _fail(reason: String) -> bool:
    printerr("SANDBOX_PERF_ERROR ", reason)
    quit(1)
    return false
