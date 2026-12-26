extends "res://qa/ui_test.gd"
## Real Island scene, with deterministic scratch saves and repeatable movement.
## Visual intervals measure Godot draw callbacks before compositor presentation or scanout.
## Repeat the Ultra routes with NOOKEN_PERF_CINEMATIC=0 and =1 to isolate the preset.
## NOOKEN_PERF_FOCUS=0 or =1 controls distance blur independently of Cinematic.
const Config := preload("res://config/game_config.gd")
const DISPLAY := "preferences.display"
const CASES := {
    "fresh_light": [0, false, 0, "Clear"],
    "fresh_balanced": [1, false, 0, "Clear"],
    "fresh_high": [2, false, 0, "Clear"],
    "fresh_ultra": [3, false, 0, "Clear"],
    "busy_high": [2, true, 0, "Clear"],
    "busy_ultra": [3, true, 0, "Clear"],
    "crowd_high": [2, true, 32, "Clear"],
    "crowd_ultra": [3, true, 32, "Clear"],
    "storm_ultra": [3, true, 32, "Rain"],
    "crew_ultra": [3, true, 0, "Clear"],
    "builder_ultra": [3, true, 0, "Clear"],
    "room_ultra": [3, true, 0, "Clear"],
    "browser_ultra": [3, true, 32, "Clear"],
    "focus_ultra": [3, true, 32, "Clear"],
    "crowd_ultra_4x": [3, true, 32, "Clear"],
    "crowd_ultra_2x": [3, true, 32, "Clear"],
    "crowd_ultra_no_shadows": [3, true, 32, "Clear"],
    "crowd_ultra_no_post": [3, true, 32, "Clear"],
    "room_idle_ultra": [3, true, 0, "Clear"],
    "outdoor_idle_ultra": [3, false, 0, "Clear"],
}
const KINDS := ["chair", "lamp", "bush", "rock", "flowers", "fence", "pear_tree", "basket"]
const ANIMALS := ["otter", "puffin", "rabbit", "fox", "red_panda", "axolotl"]
const LANE := Vector2(.16, 10.7)
var stage
var times := PackedInt64Array()
var updates := PackedInt64Array()
var gpu := PackedFloat64Array()
var render_cpu := PackedFloat64Array()
var viewport: RID
var world_rendering: RefCounted
var extra_objects := 0
var agents: Array[Dictionary] = []
var crowd: Array[Dictionary] = []
var scene_ms := {}
var browser_slot := -1
var cinematic_override := ""
var focus_override := ""
var vsync_requested := false

func exercise() -> void:
    var folder := OS.get_environment("NOOKEN_QA_PROFILES")
    if not folder.is_absolute_path() or DirAccess.dir_exists_absolute(folder.path_join("island")):
        printerr("Set NOOKEN_QA_PROFILES to a fresh absolute directory.")
        quit(2)
        return
    var requested := OS.get_environment("NOOKEN_PERF_CASES").split(",", false)
    if requested.is_empty():
        requested = PackedStringArray(CASES.keys()).slice(0, 12)
    for name in requested:
        if not CASES.has(name):
            printerr("Unknown performance case: ", name)
            quit(2)
            return
    cinematic_override = OS.get_environment("NOOKEN_PERF_CINEMATIC")
    focus_override = OS.get_environment("NOOKEN_PERF_FOCUS")
    if cinematic_override not in ["", "0", "1"] or focus_override not in ["", "0", "1"]:
        printerr("Set NOOKEN_PERF_CINEMATIC and NOOKEN_PERF_FOCUS to 0 or 1, or leave them unset.")
        quit(2)
        return
    var seconds := clampf(float(OS.get_environment("NOOKEN_PERF_SECONDS")), 2., 180.)
    if not OS.has_environment("NOOKEN_PERF_SECONDS"): seconds = 12.
    var boot_start := Time.get_ticks_usec()
    await boot(folder.path_join("island"))
    stage = game.stage
    world_rendering = game.get("world_rendering")
    if not world_rendering: world_rendering = game.get("room_rendering")
    game.force_input = true
    vsync_requested = OS.get_environment("NOOKEN_PERF_VSYNC") == "1"
    game.set_vsync(vsync_requested)
    viewport = root.get_viewport_rid()
    var visual := DisplayServer.get_name() != "headless"
    var dimensions := OS.get_environment("NOOKEN_PERF_EXPECT_SIZE").split("x")
    if visual and dimensions.size() == 2:
        var expected := Vector2i(int(dimensions[0]), int(dimensions[1]))
        check(root.size == expected, "Mapped benchmark window is %s" % expected)
        if failures:
            await done()
            return
    if visual: RenderingServer.viewport_set_measure_render_time(viewport, true)
    var refresh_hz := _refresh_hz(visual)
    print("PERF_ENV ", JSON.stringify({
        "adapter": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(),
        "size": [root.size.x, root.size.y], "vsync": DisplayServer.window_get_vsync_mode(),
        "refresh_hz": refresh_hz if refresh_hz > 0. else null, "max_fps": Engine.max_fps,
        "frame_source": "post_draw" if visual else "process_frame",
        "display": DisplayServer.get_name(), "boot_ms": (Time.get_ticks_usec() - boot_start) * .001,
    }))
    var gate := OS.get_environment("NOOKEN_PERF_GATE")
    if not gate.is_empty():
        check(gate.is_absolute_path(), "Benchmark start gate is an absolute path")
        print("PERF_WAITING")
        var deadline := Time.get_ticks_msec() + 120000
        while not failures and not FileAccess.file_exists(gate) and Time.get_ticks_msec() < deadline:
            await create_timer(.1).timeout
        check(FileAccess.file_exists(gate), "External workload released the start gate")
    for name in requested:
        if failures: break
        print("PERF_BEGIN ", name)
        await _case(name, CASES[name], seconds, visual)
    if visual: RenderingServer.viewport_set_measure_render_time(viewport, false)
    await done()

func _furnish() -> void:
    # Keep the walking route clear. Validate every fixture object using the
    # same native preflight and transaction as the build tools.
    var items: Array[Dictionary] = []
    for row in 19:
        for column in 21:
            var at := Vector2((column - 10) * 1.66, (row - 9.) * 1.49)
            if absf(at.x) < 1.5 or (absf(at.x) < 5.5 and at.y > 8.4) or not stage.bay.can_walk(at):
                continue
            var i := row * 21 + column
            var kind: String = KINDS[(row + column * 3) % KINDS.size()]
            var item: Dictionary = db.create(kind, "perf_object_%d" % i, at, (i % 7 - 3) * .13, i % 4, "bay")
            if not db.change({"put": [item]}, false, true): items.append(item)
    var started_at := Time.get_ticks_usec()
    var error: String = db.change({"put": items})
    if error:
        # Some neighbours may both fit individually but overlap each other.
        for item in items:
            if not db.change({"put": [item]}): extra_objects += 1
    else:
        extra_objects = items.size()
    scene_ms.furnish = (Time.get_ticks_usec() - started_at) * .001
    check(extra_objects >= 150, "Build %d fixture objects through native placement" % extra_objects)

func _populate(count: int) -> void:
    var index := 0
    for i in count:
        var name := "perf_resident_%d" % i
        var centered := float(i % 8) - 3.5
        var start := Vector2(centered * 1.27, 9.2 + (i / 8) * 1.28)
        # Position on terrain using the exact walk projection used by the stage.
        if not stage.bay.can_walk(start): continue
        var guest: Dictionary = stage.add_visitor(name, ANIMALS[index % ANIMALS.size()], start, index % 4)
        guest.passing.place(stage, guest, start)
        guest.timer = 240.
        crowd.append({"guest": guest, "start": start, "id": name, "distance": 0.})
        index += 1
    check(crowd.size() == count, "Spawn %d walking residents" % crowd.size())

func _add_crew() -> void:
    for i in 16:
        var kind: String = ["codex", "opencode", "t3", "claude"][i % 4]
        agents.append({
            "token": "perf_agent_%d" % i, "kind": kind, "state": "live",
            "computer": "", "owner": "", "instance": i + 1,
            "agent_activity": {"activity": "think", "serial": 1},
        })
    game.modules.crew._native_events([], agents)
    check(game.modules.crew.workers.size() == agents.size(), "Bind %d structured agent sessions" % agents.size())

func _browser() -> bool:
    var url := OS.get_environment("NOOKEN_PERF_BROWSER_URL")
    if not url.begins_with("http://127.0.0.1:"):
        check(false, "Hosted benchmark requires a loopback browser fixture")
        return false
    var space = game.monitors.workspace
    if not space:
        check(false, "Hosted benchmark requires the native Wayland desktop")
        return false
    if browser_slot < 0:
        var owner: String = space.launch_owner()
        var origin := url.get_base_dir()
        var tabs := [origin + "/docs?id=0", origin + "/docs?id=1", origin + "/docs?id=2"]
        if not space.launch("chrome", owner, true, -1, {"url": url, "extra_tabs": tabs}):
            check(false, "Launch disposable hosted Chrome")
            return false
        var deadline := Time.get_ticks_msec() + 20000
        while Time.get_ticks_msec() < deadline:
            for slot in game.feeds.clients:
                var candidate: Dictionary = game.feeds.info(slot)
                if candidate.get("kind") == "chrome" and candidate.get("state") == "live" and game.feeds.texture(slot):
                    browser_slot = slot
                    break
            if browser_slot >= 0: break
            await process_frame
    if browser_slot >= 0: game.monitors.focus_screen(browser_slot)
    check(browser_slot >= 0, "Hosted Chrome has a live compositor texture")
    return browser_slot >= 0

func _case(name: String, spec: Array, seconds: float, visual: bool) -> void:
    var hosted := name in ["browser_ultra", "focus_ultra"]
    if game.work_focus.active: game.work_focus.leave()
    if not hosted and browser_slot >= 0:
        game.monitors.leave()
        game.feeds.close_app(browser_slot)
        var deadline := Time.get_ticks_msec() + 5000
        while _browser_live() and Time.get_ticks_msec() < deadline:
            await process_frame
        check(not _browser_live(), "The hosted browser has closed before measuring the island alone")
        if failures: return
        browser_slot = -1
    game.close_all()
    seed(40821)
    if db.area != "bay": stage.arrive("bay", LANE, 0.)
    if spec[1] and extra_objects == 0: _furnish()
    if not spec[1] and extra_objects:
        var removals: Array = []
        for id: String in db.objects:
            if id.begins_with("perf_object_"): removals.append(id)
        check(not db.change({"remove": removals}), "Restore starting neighbourhood")
        extra_objects = 0
    var removing_visitors := not crowd.is_empty() or not agents.is_empty()
    for resident: Dictionary in crowd: stage.remove_visitor(resident.id)
    crowd.clear()
    if not agents.is_empty():
        game.modules.crew._native_events([], [])
        for identity: String in game.modules.crew.workers.keys():
            game.modules.crew._release(identity)
        agents.clear()
    if removing_visitors: await process_frame
    if spec[2]: _populate(spec[2])
    if name == "crew_ultra": _add_crew()
    db.settings.quality = spec[0]
    db.settings.weather = spec[3]
    db.settings.lighting = "Day"
    if spec[0] == 3 and not cinematic_override.is_empty():
        db.settings.cinematic = cinematic_override == "1"
    if not focus_override.is_empty():
        db.settings.focus = focus_override == "1"
    game.apply_settings()
    if visual and spec[0] == 3 and not cinematic_override.is_empty():
        check((stage.light.get("cinematic") == true) == (cinematic_override == "1"),
            "Apply the requested Ultra Cinematic setting in " + name)
        if failures: return
    var shadow: bool = stage.light.daylight.shadow_enabled
    stage.light.daylight.shadow_enabled = shadow and name != "crowd_ultra_no_shadows"
    stage.orbit = 0.
    stage.arrive("bay", LANE, 0.)
    if name == "builder_ultra":
        game.open("build")
        game.builder.choose("chair")
    elif name in ["room_ultra", "room_idle_ultra"]:
        var started_at := Time.get_ticks_usec()
        stage.arrive("cottage", Vector2(-1., 1.5), PI)
        scene_ms.enter_room = (Time.get_ticks_usec() - started_at) * .001
    elif name in ["browser_ultra", "focus_ultra"]:
        if not await _browser(): return
        if name == "focus_ultra": game.work_focus.enter()
    var idle_view := name in ["room_idle_ultra", "outdoor_idle_ultra"]
    var walking := name not in ["browser_ultra", "focus_ultra", "builder_ultra"] and not idle_view
    var msaa := root.msaa_3d
    var ssao: bool = stage.light.env.ssao_enabled
    var glow: bool = stage.light.env.glow_enabled
    _ablate(name)
    var start_at: Vector2 = db.player
    var started_ms := Time.get_ticks_msec()
    while Time.get_ticks_msec() - started_ms < (3500 if visual else 500):
        _move(float(Time.get_ticks_msec() - started_ms) * .001, walking, name)
        await process_frame
    if walking: stage.arrive(db.area, start_at, 0.)
    for resident: Dictionary in crowd:
        resident.guest.passing.place(stage, resident.guest, resident.start)
        resident.guest.erase("perf_previous")
        resident.distance = 0.
    if name == "builder_ultra" and not stage.editing: game.open("build")
    _ablate(name)
    times.clear()
    updates.clear()
    gpu.clear()
    render_cpu.clear()
    var profile := OS.get_environment("NOOKEN_PERF_SCRIPTS") == "1"
    if profile: EngineDebugger.profiler_enable("scripts", true)
    if visual:
        if idle_view: RenderingServer.frame_pre_draw.connect(_draw_viewport)
        else: RenderingServer.frame_post_draw.connect(_draw)
    if hosted:
        game.feeds.stats.start(game.feeds.clients)
        game.feeds.stats.hide()
        game.feeds.refresh()
    game.feeds.stats.begin_measurement(game.feeds.clients)
    var refresh_hz := _refresh_hz(visual)
    var vsync := DisplayServer.window_get_vsync_mode()
    var max_fps := Engine.max_fps
    var start := Time.get_ticks_usec()
    var last: Vector2 = db.player
    var metres := 0.
    var frames := 0
    var primitives := 0.
    var calls := 0.
    var process_ms := PackedFloat64Array()
    var physics_ms := PackedFloat64Array()
    var sampled_at := 0
    while Time.get_ticks_usec() - start < seconds * 1000000.:
        var t := Time.get_ticks_usec()
        _move((t - start) * .000001, walking, name)
        updates.append(t)
        if t >= sampled_at:
            sampled_at = t + 250000
            primitives += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
            calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
            process_ms.append(1000. * Performance.get_monitor(Performance.TIME_PROCESS))
            physics_ms.append(1000. * Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
            frames += 1
        await process_frame
        metres += last.distance_to(db.player)
        last = db.player
    if profile: EngineDebugger.profiler_enable("scripts", false)
    if visual:
        if idle_view: RenderingServer.frame_pre_draw.disconnect(_draw_viewport)
        else: RenderingServer.frame_post_draw.disconnect(_draw)
    _key(KEY_W, false)
    _key(KEY_S, false)
    if hosted: game.feeds.refresh()
    var app_stats: Dictionary = game.feeds.stats.finish_measurement(game.feeds.clients)
    if hosted:
        game.feeds.stats.stop()
        check(app_stats.presented > 10, "Hosted Chrome delivered visible frames in " + name)
    var deltas := _intervals(times if visual else updates)
    var elapsed := (Time.get_ticks_usec() - start) * .000001
    var late_threshold := 1500. / refresh_hz if refresh_hz > 0. else 0.
    var late_intervals := _at_least(deltas, late_threshold) if late_threshold > 0. else 0
    var has_display_sample := late_threshold > 0. and not deltas.is_empty()
    var moved := 0
    for resident: Dictionary in crowd:
        if resident.distance >= .55: moved += 1
    var visible := 0
    var crew_visible := 0
    for visitor: Dictionary in stage.visitors.values():
        var actor: Node3D = visitor.actor
        if actor.visible and stage.camera.is_position_in_frustum(actor.global_position + Vector3.UP):
            visible += 1
            if visitor.has("work"): crew_visible += 1
    print("PERF_CASE ", JSON.stringify({
        "end_unix_s": Time.get_unix_time_from_system(),
        "case": name, "seconds": elapsed, "frames": deltas.size(),
        "frame_source": ("viewport_draw_start" if idle_view else "post_draw") if visual else "process_frame",
        "refresh_hz": refresh_hz if refresh_hz > 0. else null,
        "late_frame_threshold_ms": late_threshold if late_threshold > 0. else null,
        "late_frame_intervals": late_intervals if has_display_sample else null,
        "late_frame_pct": 100. * late_intervals / deltas.size() if has_display_sample else null,
        "fps": 1000. * deltas.size() / maxf(1., _total(deltas)),
        "updates_per_second": updates.size() / elapsed,
        "frame_ms": _distribution(deltas), "update_ms": _distribution(_intervals(updates)),
        "over_16_7_ms": _above(deltas, 16.7), "over_33_3_ms": _above(deltas, 33.3),
        "gpu_ms": _distribution(gpu), "render_cpu_ms": _distribution(render_cpu),
        "process_ms": _distribution(process_ms), "physics_ms": _distribution(physics_ms),
        "draw_calls": calls / maxi(frames, 1), "primitives": primitives / maxi(frames, 1),
        "size": [root.size.x, root.size.y], "scale": root.scaling_3d_scale, "msaa": root.msaa_3d,
        "quality": stage.light.quality, "cinematic": stage.light.get("cinematic") == true,
        "cinematic_preference": Config.preferred(db.settings, DISPLAY, "cinematic", true),
        "focus": Config.preferred(db.settings, DISPLAY, "focus", true),
        "depth_of_field": not root.disable_3d and stage.light.lens.dof_blur_far_enabled,
        "vsync": vsync, "vsync_requested": vsync_requested, "max_fps": max_fps,
        "objects": stage.boxes.size(), "occluders": stage.blocks.size(),
        "visitors": stage.visitors.size(), "visible_visitors_at_end": visible, "visible_agents_at_end": crew_visible,
        "walking_residents": moved, "walked_m": metres, "operation_ms": scene_ms,
        "app_updates": app_stats.presented, "app_received": app_stats.received,
        "app_dropped": app_stats.dropped, "app_mib_per_s": app_stats.client_mib_s,
        "app_transfer_ms": app_stats.transfer_ms,
        "app_processing_ms": app_stats.processing_ms,
    }))
    if walking: check(metres > 1., "Walked the route in " + name)
    if idle_view: check(is_zero_approx(metres), "Player stayed in place in " + name)
    if spec[2] and walking: check(moved >= spec[2] * .65, "Most residents walked in " + name)
    root.msaa_3d = msaa
    stage.light.daylight.shadow_enabled = shadow
    stage.light.env.ssao_enabled = ssao
    stage.light.env.glow_enabled = glow

func _browser_live() -> bool:
    return game.feeds.info(browser_slot).get("state", "") in ["live", "starting"]

func _refresh_hz(visual: bool) -> float:
    if not visual: return 0.
    var hz := DisplayServer.screen_get_refresh_rate(root.current_screen)
    return hz if is_finite(hz) and hz > 0. else 0.

func _ablate(name: String) -> void:
    match name:
        "crowd_ultra_4x": root.msaa_3d = Viewport.MSAA_4X
        "crowd_ultra_2x": root.msaa_3d = Viewport.MSAA_2X
        "crowd_ultra_no_post":
            stage.light.env.ssao_enabled = false
            stage.light.env.glow_enabled = false

func _move(t: float, walking: bool, name: String) -> void:
    if walking:
        var forward := int(t / 1.25) % 2 == 0
        _key(KEY_W, forward)
        _key(KEY_S, not forward)
        stage.orbit = sin(t * 1.45) * (.13 if name == "room_ultra" else .46)
    elif name == "builder_ultra":
        stage.orbit = sin(t * 1.45) * .7
        var event := InputEventMouseMotion.new()
        event.position = Vector2(root.size) * Vector2(.50 + sin(t * 2.1) * .11, .56 + cos(t * 1.7) * .10)
        event.global_position = event.position
        root.push_input(event, true)
    for i in crowd.size():
        var resident: Dictionary = crowd[i]
        var guest: Dictionary = resident.guest
        var current := Vector2(guest.actor.position.x, guest.actor.position.z)
        resident.distance += current.distance_to(guest.get("perf_previous", current))
        guest.perf_previous = current
        var at: Vector2 = resident.start
        var phase := t * 1.4 + float(i % 8) * .45
        guest.target = at + Vector2(sin(phase) * .55, cos(phase) * .34)

func _key(code: Key, pressed: bool) -> void:
    if Input.is_physical_key_pressed(code) == pressed: return
    var event := InputEventKey.new()
    event.physical_keycode = code
    event.keycode = code
    event.pressed = pressed
    Input.parse_input_event(event)

func _draw() -> void:
    times.append(Time.get_ticks_usec())
    var value := RenderingServer.viewport_get_measured_render_time_gpu(viewport)
    if is_finite(value) and value > 0.: gpu.append(value)
    value = RenderingServer.viewport_get_measured_render_time_cpu(viewport)
    if is_finite(value) and value > 0.: render_cpu.append(value)

func _draw_viewport() -> void:
    if world_rendering == null or world_rendering.get("drawing") == true:
        _draw()

func _intervals(values: PackedInt64Array) -> PackedFloat64Array:
    var result := PackedFloat64Array()
    for i in range(1, values.size()): result.append((values[i] - values[i - 1]) * .001)
    return result

func _distribution(values: PackedFloat64Array) -> Dictionary:
    if values.is_empty(): return {}
    values.sort()
    var count := values.size()
    return {"n": count, "median": values[ceili(count * .5) - 1], "p95": values[ceili(count * .95) - 1],
        "p99": values[ceili(count * .99) - 1], "worst": values[-1]}

func _above(values: PackedFloat64Array, threshold: float) -> int:
    var count := 0
    for value in values:
        if value > threshold: count += 1
    return count

func _at_least(values: PackedFloat64Array, threshold: float) -> int:
    var count := 0
    for value in values:
        if value >= threshold: count += 1
    return count

func _total(values: PackedFloat64Array) -> float:
    var sum := 0.
    for value in values: sum += value
    return sum
