extends "res://qa/typing_test.gd"
## Validate latency in the game's private Wayland desktop. The key metric
## begins at viewport dispatch and ends when the native ink reaches the feed.
const INPUTS := 20
const MOVES := 24
const STEP := .012
const BROWSER_SIZE := Vector2i(840, 574)


func run_desks() -> void:
    db.settings.quality = 3
    db.settings.cinematic = true
    db.settings.focus = true
    game.apply_settings()
    game.set_vsync(true)
    var island_scale := root.scaling_3d_scale
    print("DESKTOP_DISPLAY ", root.size, " ", DisplayServer.screen_get_refresh_rate(),
        " ", RenderingServer.get_video_adapter_name())
    space.set_layout("floating")
    var owner: String = space.computer
    if not check_launch("chrome", owner): return
    var web := await ready_slot("chrome", owner)
    if web < 0: return
    _token = feeds.info(web).token
    check(await title_has(web, "Nooken Browser Typing", 5.), "Load the private input fixture")
    if not await place_test_view(web, Vector2(62, 68), BROWSER_SIZE): return
    await type_sample(web, "single")
    var url := OS.get_environment("NOOKEN_PERF_BROWSER_URL")
    if not url.begins_with("http://127.0.0.1:"):
        check(false, "Mixed desktop requires a loopback workload")
        return
    var origin := url.get_base_dir()
    var tabs := [origin + "/docs?id=0", origin + "/docs?id=1", origin + "/docs?id=2"]
    if not check_launch("chrome", owner, true, {"url": url, "extra_tabs": tabs}): return
    var media := await new_browser(web)
    if media < 0: return
    if not await place_test_view(media, Vector2(987, 54), Vector2i(850, 606)): return
    await chord(KEY_1, CTRL)
    if not check_launch("editor", owner): return
    var editor := await ready_slot("editor", owner)
    if editor < 0 or not await place_test_view(editor, Vector2(59, 700), Vector2i(766, 214)): return
    space.open_view(web)
    await pause(.9)
    check(space.views[editor].visible and space.views[media].visible and space.views[web].visible,
        "Three native app windows are visible")
    await focus_sample(web, editor)
    await type_sample(web, "mixed")
    await editor_sample(editor, web)
    space.open_view(web)
    await pause(.45)
    await window_gesture(web, false, "mixed")
    await window_gesture(web, true, "mixed")
    await spatial_sample(web)
    if not await place_test_view(web, Vector2(62, 68), BROWSER_SIZE): return
    space.set_focus(true)
    await pause(.5)
    await type_sample(web, "mixed-focus")
    space.set_focus(false)
    desk.leave()
    check(is_equal_approx(root.scaling_3d_scale, island_scale), "Leaving the desktop restores the island render scale")
    if db.native.has_method("write_preferences"): check_resume_snapshot()


func check_launch(kind: String, owner: String, extra := false, target := {}) -> bool:
    var ok: bool = space.launch(kind, owner, extra, -1, target)
    check(ok, "Launch private " + kind)
    return ok


func new_browser(existing: int) -> int:
    var deadline := Time.get_ticks_msec() + 16000
    while Time.get_ticks_msec() < deadline:
        var slot: int = feeds.active
        if slot >= 0 and slot != existing and feeds.info(slot).get("kind") == "chrome" and feeds.texture(slot):
            await pause(.35)
            check(true, "Media and typing use separate native Chrome windows")
            return slot
        await pause(.025)
    check(false, "Media Chrome opens its own window")
    return -1


func focus_sample(web: int, editor: int) -> void:
    var samples := []
    for i in 12:
        var target := editor if i % 2 == 0 else web
        var started := Time.get_ticks_usec()
        desk.focus_screen(target)
        if feeds.active == target: samples.append((Time.get_ticks_usec() - started) * .001)
        await pause(.09)
    report("mixed", {"metric": "focus_dispatch", "samples": samples, "attempts": 12})
    check(samples.size() == 12, "Repeated browser and editor switches retain native focus")


func place_test_view(id: int, at: Vector2, size: Vector2i) -> bool:
    var view = space.views[id]
    var placed: bool = view.place_floating(at, size)
    var until := Time.get_ticks_msec() + 2500
    while placed and view.source.size != size and Time.get_ticks_msec() < until:
        await process_frame
    if not placed or view.source.size != size:
        var info: Dictionary = feeds.info(id)
        print("DESKTOP_SIZE ", {"slot": id, "accepted": placed, "buffer": view.source.size,
            "reported": Vector2i(info.get("width", 0), info.get("height", 0)),
            "allocation": view.allocated, "resizable": view._resize_ok, "state": info.get("state")})
    check(placed and view.source.size == size, "App receives the requested " + str(size) + " buffer")
    return placed and view.source.size == size


func type_sample(web: int, label: String) -> void:
    await hit(space.views[web].point_for(Vector2(space.views[web].source.size) * .5))
    await pause(.22)
    if _letters(web) != 0:
        check(false, "Empty native browser input for " + label)
        return
    feeds.stats.start(feeds.clients)
    feeds.stats.hide()
    feeds.stats.begin_measurement(feeds.clients)
    var samples := []
    for i in INPUTS:
        await pause(.037 + .006 * (i % 5))
        var sequence := int(feeds.info(web).frames)
        var start := Time.get_ticks_usec()
        _press_x()
        while Time.get_ticks_usec() - start < DEADLINE_US:
            await create_timer(0.).timeout
            var now := Time.get_ticks_usec()
            var current := int(feeds.info(web).frames)
            if current == sequence: continue
            sequence = current
            if _letters(web) == i + 1:
                samples.append((now - start) * .001)
                break
        if samples.size() != i + 1: break
    var stats: Dictionary = feeds.stats.finish_measurement(feeds.clients)
    feeds.stats.stop()
    report(label, {"metric": "typing", "samples": samples, "attempts": INPUTS, "stats": stats,
        "game_rss_mib": float(_usage()[1]) / 1048576., "world_scale": root.scaling_3d_scale})
    check(samples.size() == INPUTS and feeds.active == web, "Every browser key reaches the focused native window in " + label)
    if samples.size() == INPUTS: _check_texture(web, label, INPUTS)
    await chord(KEY_A, CTRL)
    await keyboard(KEY_BACKSPACE)
    await pause(.18)


func editor_sample(editor: int, web: int) -> void:
    space.open_view(editor)
    await pause(.4)
    var view = space.views[editor]
    await hit(view.point_for(Vector2(view.source.size) * .5))
    var timings := []
    for i in 8:
        await pause(.10)
        var start := Time.get_ticks_usec()
        var serial := int(feeds.info(editor).frames)
        _press_x()
        while int(feeds.info(editor).frames) == serial and Time.get_ticks_usec() - start < DEADLINE_US:
            await create_timer(0.).timeout
        if int(feeds.info(editor).frames) > serial: timings.append((Time.get_ticks_usec() - start) * .001)
    report("mixed", {"metric": "editor_first_update", "samples": timings, "attempts": 8})
    check(timings.size() == 8 and feeds.active == editor, "Native editor updates after all keys")
    await chord(KEY_A, CTRL)
    await chord(KEY_C, CTRL)
    space.open_view(web)
    await pause(.24)
    await hit(space.views[web].point_for(Vector2(space.views[web].source.size) * .5))
    await chord(KEY_V, CTRL)
    var until := Time.get_ticks_msec() + 1000
    while _letters(web) != 8 and Time.get_ticks_msec() < until:
        await process_frame
    check(_letters(web) == 8, "The editor typed all eight letters and the browser received them through the private clipboard")
    await chord(KEY_A, CTRL)
    await keyboard(KEY_BACKSPACE)


func motion(at: Vector2, down: bool, previous := Vector2.ZERO, with_super := false) -> void:
    var e := InputEventMouseMotion.new()
    e.position = at
    e.global_position = at
    e.relative = at - previous
    e.meta_pressed = with_super
    if down: e.button_mask = MOUSE_BUTTON_MASK_LEFT
    root.push_input(e, true)


func window_gesture(web: int, resize: bool, label: String) -> void:
    var view = space.views[web]
    # Super-drag works with either title bar setting. A client-drawn title can
    # request an asynchronous Wayland move after the press has returned.
    var point: Vector2 = view.bounds.end - Vector2.ONE if resize else view.bounds.get_center()
    var start: Vector2 = point / view.density
    var offset := Vector2(-188, -120) if resize else Vector2(214, 62)
    var original: Vector2i = view.source.size
    var frame: Rect2 = view.bounds
    motion(start, false)
    await _button(start, MOUSE_BUTTON_LEFT, true, not resize)
    var edge := Vector2.ONE if resize else Vector2.ZERO
    var started: bool = view._drag and view._edge == edge
    check(started, "Pointer grabs the lower right corner" if resize else "Super-drag grabs the window")
    if not started:
        await _button(start, MOUSE_BUTTON_LEFT, false)
        return
    var response := []
    var drawn := []
    var changed := 0
    var first_buffer := -1.
    var begin := Time.get_ticks_usec()
    var previous := start
    for i in range(1, MOVES + 1):
        var at := start + offset * float(i) / MOVES
        var before: Rect2 = view._preview if resize else view.bounds
        var sent := Time.get_ticks_usec()
        motion(at, true, previous, not resize)
        await RenderingServer.frame_post_draw
        var after: Rect2 = view._preview if resize else view.bounds
        drawn.append((Time.get_ticks_usec() - sent) * .001)
        if after != before: response.append(drawn[-1])
        if view.source.size != original:
            changed += 1
            if first_buffer < 0.: first_buffer = (Time.get_ticks_usec() - begin) * .001
        previous = at
        await pause(STEP)
    var before_drop: Vector2i = view.source.size
    var expected: Vector2i = view._client_size(view._preview) if resize else original
    var up := InputEventMouseButton.new()
    up.button_index = MOUSE_BUTTON_LEFT
    up.position = start + offset
    up.global_position = up.position
    var released := Time.get_ticks_usec()
    root.push_input(up, true)
    var release_dispatch := (Time.get_ticks_usec() - released) * .001
    await process_frame
    while resize and view.source.size != expected and Time.get_ticks_usec() - released < DEADLINE_US:
        await process_frame
    var actual: Vector2i = view.source.size
    var result := {"metric": "resize" if resize else "drag", "motion_draw_samples": drawn,
        "changed_visual_steps": response.size(), "visual_ms_p50_p95_p99": _timings(response),
        "gesture_ms": (released - begin) * .001, "first_live_buffer_ms": first_buffer,
        "live_steps": changed, "original": [original.x, original.y], "before_release": [before_drop.x, before_drop.y],
        "expected": [expected.x, expected.y], "result": [actual.x, actual.y],
        "release_dispatch_ms": release_dispatch,
        "release_to_final_buffer_ms": (Time.get_ticks_usec() - released) * .001 if resize and actual == expected else -1.}
    report(label, result)
    check(response.size() == MOVES, "Each pointer step changes the visible window geometry")
    if resize:
        check(actual == expected and expected != original, "Final native resize arrives at the previewed size")
    else:
        check(view.bounds.position != frame.position and actual == original, "Moving preserves the native buffer size")


func spatial_sample(web: int) -> void:
    check(desk.show_in_world(web), "Show the same browser in the headset view")
    await pause(.64)
    var screen = desk.screens[web]
    check(screen.visible and desk.wearing_visor(), "Spatial browser is visible")
    for i in 3:
        var local := Vector3(screen.content.x * .2, screen.content.y * .1, 0.)
        var point := root.get_camera_3d().unproject_position(screen.panel.to_global(local))
        var started := Time.get_ticks_usec()
        desk.open_panel(web)
        var opened := Time.get_ticks_usec()
        var active: bool = desk.panel_transition.visible
        var pointer_start := Time.get_ticks_usec()
        spatial_click(point, true)
        var forwarded: bool = (desk._held & MOUSE_BUTTON_MASK_LEFT) != 0
        var dispatch := (Time.get_ticks_usec() - pointer_start) * .001
        spatial_click(point, false)
        var serial := int(feeds.info(web).frames)
        var key_started := Time.get_ticks_usec()
        _press_x()
        var glyph := false
        while Time.get_ticks_usec() - key_started < DEADLINE_US:
            await create_timer(0.).timeout
            var next := int(feeds.info(web).frames)
            if serial == next: continue
            serial = next
            if _letters(web) > 0:
                glyph = true
                break
        var frame_ms := (Time.get_ticks_usec() - key_started) * .001 if glyph else -1.
        while desk.panel_transition.visible and Time.get_ticks_usec() - opened < DEADLINE_US:
            await process_frame
        report("mixed", {"metric": "spatial_to_flat", "started_transition": active,
            "dispatch_ms": (opened - started) * .001, "key_to_glyph_ms": frame_ms,
            "pointer_forwarded": forwarded, "pointer_dispatch_ms": dispatch,
            "settle_ms": (Time.get_ticks_usec() - started) * .001,
            "focused": feeds.active == web, "same_client": feeds.info(web).token == _token})
        check(feeds.active == web and feeds.info(web).token == _token,
            "Spatial-to-flat keeps the same live browser focused")
        await chord(KEY_A, CTRL)
        await keyboard(KEY_BACKSPACE)
        if i < 2:
            desk.back_from_app()
            await pause(.35)


func spatial_click(at: Vector2, down: bool) -> void:
    var e := InputEventMouseButton.new()
    e.position = at
    e.global_position = at
    e.button_index = MOUSE_BUTTON_LEFT
    e.pressed = down
    if down: e.button_mask = MOUSE_BUTTON_MASK_LEFT
    root.push_input(e, true)


func check_resume_snapshot() -> void:
    var project: Dictionary = db.project()
    var resume: Dictionary = project.get("resume", {})
    var next := resume.duplicate()
    next.instance = int(next.get("instance", 0)) + 1
    project.resume = next
    db.persist("projects", db.projects, true)
    project.resume = resume
    db.persist("projects", db.projects, true)
    var written: Dictionary = db.prefs("projects").get(db.active, {}).get("resume", {})
    check(int(written.get("instance", -1)) == int(resume.get("instance", -1))
        and written.get("kind") == resume.get("kind"), "An explicit read sees the newest queued app resume")


func report(label: String, values: Dictionary) -> void:
    values.label = label
    values.unix_s = Time.get_unix_time_from_system()
    print("DESKTOP_LOAD ", JSON.stringify(values))
