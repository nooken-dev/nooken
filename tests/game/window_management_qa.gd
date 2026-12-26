extends "res://qa/desktop_shortcuts.gd"
## Drive the stock launcher, window controls and four native Wayland clients.
## The Python runner installs the samples and supplies an isolated workspace.

const TITLES := ["Harbor", "Lighthouse", "Village", "Twilight"]
var slots: Array[int] = []
var draws := PackedInt64Array()
var recording := false
var encoders: Array[int] = []
var instant := "--expect-instant" in OS.get_cmdline_user_args()
var reference := "--reference" in OS.get_cmdline_user_args()
var measure_value: Callable
var trajectory: Array[float] = []
var transitions := {}
var visits: Array[Dictionary] = []
var moving_display := false
var windowed_draws := 0
var movie_size := Vector2i.ZERO
var watch_client
var uncovered_px := 0.
var sample_drift_px := 0.
var close_ms: Array[int] = []


func run_desks() -> void:
    if not FileAccess.file_exists(output.path_join("gallery.py")) or OS.get_data_dir() != output.path_join("data"):
        check(false, "The gallery and app catalog belong to this test")
        return
    for component: String in [
        "LandsideAppInput", "LandsideDesktop", "LandsideDesktopCommands", "LandsideDirectDisplay", "LandsideDwindle", "LandsideGrid", "LandsideScrolling",
        "LandsideScrollMotion", "LandsideTiles", "LandsideWindowInteraction", "LandsideWindowMotion",
        "LandsideCompanionWindows", "LandsideNativeWindows", "LandsideWorkspaces", "LandsideMonitorSurface", "LandsideMonitorPicker",
        "LandsideMonitorCamera", "LandsideWindowPanel", "LandsideSpatialGesture", "LandsideSpatialLayout",
        "LandsideHostWindow", "LandsideWindowPlaces", "LandsideWindowResume", "LandsideWindowSession",
    ]:
        check(ClassDB.class_exists(component) != reference, "Expected bridge implementation for " + component)
    if failures: return
    for argument: String in OS.get_cmdline_user_args():
        if argument.begins_with("--start-screen="):
            var screen := argument.trim_prefix("--start-screen=").to_int()
            if not await _move_to_display(screen): return
    for title: String in TITLES:
        var slot := await _launch_viewer(title)
        if slot < 0: return
        slots.append(slot)
    if not await _wait_for(_all_tiled, "Four independent native windows fill the default split tree"): return
    var libraries := _loaded_libraries()
    recording = DirAccess.dir_exists_absolute(output.path_join("frames"))
    movie_size = root.size
    RenderingServer.frame_post_draw.connect(_post_draw)
    await RenderingServer.frame_post_draw
    var operations: Array[Callable] = [_splits, _swap, _fullscreen]
    if "--cycle-displays" in OS.get_cmdline_user_args(): operations.append(_cycle_displays)
    operations.append_array([_floating, _scroll, _stack, _restore, _workspaces, _close])
    for operation: Callable in operations:
        if recording: await pause(.48)
        var begin := draws.size() - 1
        await operation.call()
        samples.append({"name": str(operation.get_method()).trim_prefix("_"), "begin": begin, "end": draws.size()})
        if failures: break
    if recording: await pause(.8)
    RenderingServer.frame_post_draw.disconnect(_post_draw)
    while encoders: _join_encoder()
    var report := FileAccess.open(output.path_join("draws.json"), FileAccess.WRITE)
    if not report:
        check(false, "Create the window timing report")
        return
    report.store_string(JSON.stringify({
        "engine": Engine.get_version_info().string,
        "driver": DisplayServer.get_name(),
        "renderer": RenderingServer.get_video_adapter_name(),
        "method": RenderingServer.get_current_rendering_method(),
        "size": [root.size.x, root.size.y],
        "screen": root.current_screen, "screen_count": DisplayServer.get_screen_count(), "displays": visits,
        "fullscreen": root.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN],
        "monitor": [DisplayServer.screen_get_size(root.current_screen).x, DisplayServer.screen_get_size(root.current_screen).y],
        "quality": game.stage.light.quality,
        "vsync": DisplayServer.window_get_vsync_mode(),
        "refresh_hz": DisplayServer.screen_get_refresh_rate(root.current_screen),
        "libraries": libraries,
        "uncovered_px": uncovered_px, "close_ms": close_ms,
        "checks": checks, "operations": samples, "transitions": transitions, "draws_us": Array(draws)
    }))
    report.close()


func _loaded_libraries() -> Array[String]:
    # Confirm the active process uses the binaries that the runner fingerprints.
    var libraries: Array[String] = []
    var maps := FileAccess.open("/proc/self/maps", FileAccess.READ)
    if not maps: return libraries
    while not maps.eof_reached():
        var line := maps.get_line()
        if line.get_file() in ["libgameos_bridge.so", "libpuffin_wayland.so"]:
            var path := line.substr(line.find("/"))
            if path not in libraries: libraries.append(path)
    return libraries


func _post_draw() -> void:
    draws.append(Time.get_ticks_usec())
    if moving_display and root.mode not in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
        windowed_draws += 1
    if measure_value.is_valid(): trajectory.append(measure_value.call())
    if watch_client:
        var outer: Rect2 = watch_client.presented_frame()
        var shown: Rect2 = watch_client._presented_client
        if watch_client.in_transition():
            var motion = watch_client._frame_motion
            var now: int = feeds.frame_time_usec()
            var expected: Rect2 = motion.frame_at(now, watch_client.bounds)
            var content: Rect2 = motion.content_at(now, watch_client.display_rect)
            sample_drift_px = maxf(sample_drift_px, _edge_drift(outer, expected))
            sample_drift_px = maxf(sample_drift_px, _edge_drift(shown, content))
        var start := (shown.position - outer.position).abs()
        var end := (outer.end - shown.end).abs()
        uncovered_px = maxf(uncovered_px, maxf(maxf(start.x, start.y), maxf(end.x, end.y)))
    if not recording: return
    # Each worker owns one CPU image. Only the main thread touches the viewport.
    if encoders.size() == 4: _join_encoder()
    var filename := output.path_join("frames/%d.jpg" % (draws.size() - 1))
    var image := root.get_texture().get_image()
    encoders.append(WorkerThreadPool.add_task(_write_picture.bind(image, filename, movie_size)))


static func _edge_drift(shown: Rect2, expected: Rect2) -> float:
    return maxf(shown.position.distance_to(expected.position), shown.end.distance_to(expected.end))


static func _write_picture(image: Image, filename: String, movie: Vector2i) -> void:
    if image.get_size() != movie:
        # A screen change can briefly restore the compositor's tiled size.
        # Letterbox those actual frames to preserve aspect and playback time.
        var scale := minf(float(movie.x) / image.get_width(), float(movie.y) / image.get_height())
        var pixels := Vector2i((Vector2(image.get_size()) * scale).round()).max(Vector2i.ONE)
        image.resize(pixels.x, pixels.y, Image.INTERPOLATE_BILINEAR)
        if pixels != movie:
            var canvas := Image.create_empty(movie.x, movie.y, false, image.get_format())
            canvas.fill(Color.BLACK)
            canvas.blit_rect(image, Rect2i(Vector2i.ZERO, pixels), (movie - pixels) / 2)
            image = canvas
    if image.save_jpg(filename, .94) != OK: push_error("Could not save " + filename)


func _join_encoder() -> void:
    if WorkerThreadPool.wait_for_task_completion(encoders.pop_front()) != OK:
        check(false, "Wait for the frame encoder")


func _trace(value: Callable) -> void:
    measure_value = value
    trajectory = [value.call()]


func _check_trace(label: String, target: float, immediate := false) -> void:
    measure_value = Callable()
    var initial: float = trajectory.front()
    var previous := initial
    var steps := 0
    var ordered := true
    for position in trajectory:
        if (target - initial) * (position - previous) < -.01: ordered = false
        if not is_equal_approx(position, initial) and not is_equal_approx(position, target) and not is_equal_approx(position, previous):
            steps += 1
        previous = position
    transitions[label] = {"start": initial, "target": target, "intermediate_frames": steps,
        "begin": draws.size() - trajectory.size(), "positions": trajectory}
    check(not is_equal_approx(initial, target) and ordered and is_equal_approx(previous, target),
        label + " reaches its destination without reversing direction")
    if instant or immediate:
        check(steps == 0, label + " is immediate")
    else:
        check(steps >= 2, label + " draws distinct intermediate positions")


func _wait_for(condition: Callable, label: String, limit_ms := 4000) -> bool:
    var deadline := Time.get_ticks_msec() + limit_ms
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    var result: bool = condition.call()
    check(result, label)
    if not result:
        printerr("Layout ", space.layout_name, " workspace ", space.pages.current(), " focused ", feeds.active)
        for slot in slots:
            var view = space.views.get(slot)
            if view and view.visible:
                printerr("Window ", slot, " bounds ", view.bounds, " presented ", view.presented_frame(), " source ", view.source)
    return result


func _launch_viewer(title: String) -> int:
    await chord(KEY_SPACE)
    var finder = game.modules.quick_find
    if not await _wait_for(func(): return game.mode == "quick_find" and finder.query.has_focus(), "Launcher accepts search"): return -1
    await type_query(title.to_lower())
    var ready := func():
        return finder.results and finder.results[0].title == title and Apps.desktop_id(finder.results[0].get("kind", ""))
    if not await _wait_for(ready, "Find " + title + " in the private catalog", 8000): return -1
    var kind: String = finder.results[0].kind
    var owner: String = space.computer
    await keyboard(KEY_ENTER)
    var slot := await ready_slot(kind, owner)
    if slot < 0: return -1
    check(slot not in slots and await title_has(slot, title, 3.), "The launcher opens a new " + title + " client")
    return slot


func _settled(view, floating := false) -> bool:
    if not view.visible or not view.source.has_area() or view.resizing(): return false
    if view.presented_frame() != view.bounds or (not reference and view.in_transition()): return false
    var expected := Vector2(view.source.size)
    if floating:
        # In a narrow host tile, a free window fits the client proportionally.
        # Its native buffer still retains the player's previous floating size.
        if view.allocated.has_area() or not space.room().encloses(view.bounds): return false
        var available: Vector2 = view.content_area(space.room()).size
        var scale := minf(1., minf(available.x / expected.x, available.y / expected.y))
        expected = (expected * scale).round()
    return view.content_area(view.bounds).size == expected


func _all_tiled() -> bool:
    var occupied: Array[Rect2] = []
    for slot in slots:
        var view = space.views.get(slot)
        if not view or not _settled(view) or not space.room().encloses(view.bounds): return false
        for previous in occupied:
            if previous.intersects(view.bounds): return false
        occupied.append(view.bounds)
    return occupied.size() == TITLES.size()


func _splits() -> void:
    check(space.layout_name == "dwindle" and space.pages.current() == 1, "Default layout and workspace")
    var focused = space.views[slots.back()]
    var before: Rect2 = focused.bounds
    _trace(func(): return focused.presented_frame().size.x)
    await chord(KEY_J)
    if not await _wait_for(func(): return _all_tiled() and focused.bounds != before, "Flip the selected split"): return
    _check_trace("Flip", focused.bounds.size.x, reference)
    await chord(KEY_J)
    if not await _wait_for(func(): return _all_tiled() and focused.bounds == before, "Restore the split without pixel drift"): return
    if not await choose_layout("TileWindows"): return
    if not await _wait_for(_all_tiled, "The tiled layout has four native buffers and no overlap"): return
    var view = space.views[slots.front()]
    var pixel: Vector2i = view.source.get_center()
    await hit(view.point_for(Vector2(pixel)))
    if not await _wait_for(func(): return feeds.active == view.id, "Clicking the first tile routes focus"): return
    var expected := "Harbor picked %d %d" % [pixel.x, pixel.y]
    check(await title_has(view.id, expected, 3.), "A real Wayland client receives the clicked pixel")
    await keyboard(KEY_F)
    check(await title_has(view.id, "Harbor cleared", 3.), "The focused client receives the keyboard event")


func _gesture(start: Vector2, finish: Vector2, modified: bool) -> void:
    await move_pointer(start)
    await _button(start, MOUSE_BUTTON_LEFT, true, modified)
    var previous := start
    var started := Time.get_ticks_usec()
    while previous != finish:
        var progress := minf((Time.get_ticks_usec() - started) / 440000., 1.)
        var motion := InputEventMouseMotion.new()
        motion.position = start.lerp(finish, smoothstep(0., 1., progress)) if progress < 1. else finish
        motion.global_position = motion.position
        motion.relative = motion.position - previous
        motion.button_mask = MOUSE_BUTTON_MASK_LEFT
        motion.meta_pressed = modified
        root.push_input(motion, true)
        previous = motion.position
        await process_frame
    await _button(finish, MOUSE_BUTTON_LEFT, false)


func _swap() -> void:
    var first = space.views[slots[0]]
    var second = space.views[slots[1]]
    var origin: Rect2 = first.bounds
    var target: Rect2 = second.bounds
    var token: String = feeds.info(first.id).token
    _trace(func(): return first.presented_frame().position.x)
    await _gesture(origin.get_center() / first.density, target.get_center() / second.density, true)
    var swapped := func(): return first.bounds == target and second.bounds == origin and _all_tiled()
    if not await _wait_for(swapped, "Dropping one tile on another exchanges their positions"): return
    _check_trace("Swap", target.position.x)
    check(feeds.active == first.id and feeds.info(first.id).token == token, "Swapping preserves the active client")
    await chord(KEY_LEFT, SUPER | SHIFT)
    await _wait_for(func(): return first.bounds == origin and second.bounds == target and _all_tiled(),
        "Move the selected window back with the keyboard")


func _toggle_fullscreen() -> void:
    # Release in the same tick so we can inspect the very first intermediate frame.
    _event(KEY_META, true, SUPER, 0, KEY_LOCATION_LEFT)
    _event(KEY_F, true, SUPER)
    _event(KEY_F, false, SUPER)
    _event(KEY_META, false, 0, 0, KEY_LOCATION_LEFT)


func _tap_this_frame(at: Vector2) -> void:
    # Motion and press must refer to the same animation frame and native buffer.
    var motion := InputEventMouseMotion.new()
    motion.position = at
    motion.global_position = at
    root.push_input(motion, true)
    for pressed in [true, false]:
        var button := InputEventMouseButton.new()
        button.position = at
        button.global_position = at
        button.button_index = MOUSE_BUTTON_LEFT
        button.pressed = pressed
        root.push_input(button, true)


func _covers_island(view) -> bool:
    return root.disable_3d and slots.all(func(slot): return slot == view.id or not space.views[slot].visible)


func _fullscreen() -> void:
    var view = space.views[feeds.active]
    var original: Rect2 = view.bounds
    var pocket_button: Button = game.ui.pocket_btn
    var chrome: float = view._header + view._border
    if not reference: watch_client = view
    if not instant:
        _toggle_fullscreen()
        var moving := func(): return view.presented_frame() != original and view.presented_frame() != view.bounds
        if not await _wait_for(moving, "Fullscreen animates through intermediate frames"): return
        if not reference:
            var behind := 0
            for slot in slots:
                if slot == view.id: continue
                var sibling = space.views[slot]
                var input: Dictionary = space.hit(sibling.viewport_bounds().get_center())
                if sibling.visible and input.get("id", -1) != slot and sibling.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_DISABLED:
                    behind += 1
            check(behind == slots.size() - 1 and not root.disable_3d,
                "An expanding window keeps its page and island in view without sending clicks to covered clients")
        var pixel: Vector2i = view.source.position + view.source.size / 3
        var point: Vector2 = view.point_for(Vector2(pixel))
        check(space.hit(point).get("pixel") == pixel, "Hit testing follows the visible moving surface")
        _tap_this_frame(point)
        var current: Rect2 = view.presented_frame()
        _toggle_fullscreen()
        check(view.presented_frame().is_equal_approx(current), "Interrupting fullscreen starts at the frame on screen")
        if not await _wait_for(func(): return view.bounds == original and _all_tiled(), "Reversing a transition returns to the tile"): return
        if not reference:
            check(not root.disable_3d and slots.all(func(slot): return space.views[slot].mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_INHERITED),
                "Reversing fullscreen restores input on every tile")
        var expected := "Harbor picked %d %d" % [pixel.x, pixel.y]
        check(await title_has(view.id, expected, 3.), "The moving client receives the expected pixel")
    _trace(func(): return view.presented_frame().size.x)
    await chord(KEY_F)
    if not await _wait_for(func(): return space.fullscreen_id == view.id and _settled(view), "Fullscreen reaches native resolution"): return
    _check_trace("Fullscreen", root.size.x)
    if not reference:
        check(_covers_island(view), "Only a fully covering frame hides the other tiles and stops drawing the island")
    if not await _wait_for(func(): return view.bounds == Rect2(Vector2.ZERO, Vector2(root.size)) and not space.dock.visible,
            "Fullscreen uses every pixel after the dock hides"): return
    if recording: await pause(.45)
    await chord(KEY_F)
    if not await _wait_for(_all_tiled, "Restore from fullscreen"): return
    if not reference:
        check(is_instance_valid(pocket_button) and pocket_button == game.ui.pocket_btn,
            "Hiding the dock for fullscreen preserves the island shortcuts")
    await chord(KEY_F, SUPER | ALT)
    if not await _wait_for(func(): return _settled(view) and view.bounds == space.room() and space.dock.visible,
            "Maximize keeps the dock accessible"): return
    await chord(KEY_F, SUPER | ALT)
    await _wait_for(_all_tiled, "Restore from maximized")
    watch_client = null
    if not reference:
        check(sample_drift_px < .01,
            "Frame and client transforms share one timestamp across uploads (max drift %.3f px)" % sample_drift_px)
        check(uncovered_px <= chrome + 1.,
            "Client covers the changing frame throughout fullscreen and maximize (largest margin %.2f px)" % uncovered_px)


func _move_to_display(screen: int) -> bool:
    if not game.displays.can_move() or screen < 0 or screen >= DisplayServer.get_screen_count():
        check(false, "The Wayland display build and requested physical screen are available")
        return false
    if root.current_screen != screen:
        var response: Dictionary = await game.displays.move_to(str(screen))
        if response.has("error"):
            check(false, "Moving to display %d failed. %s" % [screen, response.error])
            return false
    var ready := func():
        return root.current_screen == screen and game.windows.is_fullscreen() and root.size == DisplayServer.screen_get_size(screen)
    return await _wait_for(ready, "Fullscreen uses the native size on monitor %d" % screen, 6000)


func _cycle_displays() -> void:
    var start := root.current_screen
    var count := DisplayServer.get_screen_count()
    if count < 2:
        check(false, "Connect two or more displays for the display cycle")
        return
    var active: int = feeds.active
    var token: String = feeds.info(active).token
    var view = space.views[active]
    for step in range(1, count + 1):
        var screen := (start + step) % count
        windowed_draws = 0
        moving_display = true
        var started := Time.get_ticks_usec()
        var arrived := await _move_to_display(screen)
        var elapsed := Time.get_ticks_usec() - started
        moving_display = false
        if not arrived: return
        if not await _wait_for(_all_tiled, "All four clients refit after the display change", 7000): return
        check(feeds.active == active and feeds.info(active).token == token, "The same client keeps keyboard focus")
        await chord(KEY_F)
        var exact := func(): return space.fullscreen_id == active and _settled(view) and view.bounds == Rect2(Vector2.ZERO, Vector2(root.size))
        if not await _wait_for(exact, "The selected client fills monitor %d without a dock offset" % screen): return
        if not reference:
            check(_covers_island(view), "The island is covered after fullscreen settles on monitor %d" % screen)
        var pixel: Vector2i = view.source.position + view.source.size / 3
        var point: Vector2 = view.point_for(Vector2(pixel))
        check(space.hit(point).get("pixel") == pixel, "Pointer mapping follows the new display size")
        _tap_this_frame(point)
        var picked := "Harbor picked %d %d" % [pixel.x, pixel.y]
        check(await title_has(active, picked, 3.), "The client receives the exact display pixel")
        await keyboard(KEY_F)
        check(await title_has(active, "Harbor cleared", 3.), "Keyboard input reaches the same client after moving")
        visits.append({"screen": screen, "size": [root.size.x, root.size.y], "move_us": elapsed, "windowed_draws": windowed_draws,
            "refresh_hz": DisplayServer.screen_get_refresh_rate(screen), "pixel": [pixel.x, pixel.y]})
        if recording: await pause(.5)
        await chord(KEY_F)
        if not await _wait_for(_all_tiled, "Desktop layout restores on the current display"): return
    check(root.current_screen == start, "The game returns to the starting display")


func _floating() -> void:
    if not await choose_layout("FloatWindows"): return
    var view = space.views[feeds.active]
    if not await _wait_for(func(): return not space.tiled and _settled(view, true), "Floating restores the native surface"): return
    var work: Rect2 = space.room()
    var area: Vector2 = view.bounds.size
    var original: Vector2i = view.source.size
    await _gesture(view.bounds.get_center() / view.density, Vector2(1., work.get_center().y / view.density.y), true)
    var snapped := func():
        return _settled(view) and view.bounds.position == work.position and view.bounds.size.y == work.size.y \
            and absf(view.bounds.size.x * 2. + space.tile_gap() - work.size.x) <= 1.
    if not await _wait_for(snapped, "Super-drag snaps to the left half"): return
    await _gesture(view.bounds.get_center() / view.density, work.get_center() / view.density, true)
    if not await _wait_for(func(): return _settled(view, true) and view.bounds.size == area and view.source.size == original,
            "Pulling off the edge restores the previous size"): return
    var corner: Vector2 = view.bounds.end - Vector2.ONE
    var delta := Vector2(76., 58.)
    var expected := Vector2i(view.content_area(view.bounds).size) - Vector2i(delta)
    await _gesture(corner / view.density, (corner - delta) / view.density, false)
    await _wait_for(func(): return _settled(view) and view.source.size == expected,
        "Live resizing delivers the exact final buffer")


func _scroll() -> void:
    if not await choose_layout("NiriWindows"): return
    var first = space.views[slots.front()]
    var last = space.views[slots.back()]
    if not await _wait_for(func(): return _settled(first) and not last.visible, "The first scrolling column is visible"): return
    var width: float = first.bounds.size.x
    _trace(func(): return space._scroll_offset)
    if not await tap_named(space.dock, "Window%d" % last.id): return
    var revealed := func():
        return not first.visible and feeds.active == last.id and _settled(last) and space.room().encloses(last.bounds)
    if not await _wait_for(revealed, "Selecting the last dock item reveals its off-screen column"): return
    _check_trace("Scroll", space.tiles.strip.offset)
    check(last.bounds.size.x == width, "Scrolling preserves column width")
    await chord(KEY_LEFT)
    await chord(KEY_LEFT)
    await chord(KEY_LEFT)
    if not await _wait_for(func(): return feeds.active == first.id and _settled(first) and space.room().encloses(first.bounds),
            "Cycling across the strip restores the first client"): return
    await chord(KEY_LEFT)
    await _wait_for(revealed, "Wrapping from the first to last window scrolls the viewport")


func _stack() -> void:
    var upper = space.views[slots[-2]]
    var lower = space.views[slots[-1]]
    await chord(KEY_J)
    var stacked := func():
        return _settled(upper) and _settled(lower) and upper.bounds.position.x == lower.bounds.position.x \
            and upper.bounds.end.y < lower.bounds.position.y
    if not await _wait_for(stacked, "Stack the two clients vertically"): return
    await chord(KEY_UP)
    check(feeds.active == upper.id, "The upper stack member receives focus")
    await chord(KEY_DOWN)
    var height: float = lower.bounds.size.y
    await chord(KEY_EQUAL, SUPER | SHIFT)
    if not await _wait_for(func(): return stacked.call() and lower.bounds.size.y > height, "Resize the lower member"): return
    await chord(KEY_J)
    if not await _wait_for(func(): return _settled(lower) and lower.bounds.position.x > upper.bounds.position.x,
            "Unstack into a new column"): return
    await chord(KEY_LEFT, SUPER | SHIFT)
    if not await _wait_for(func(): return feeds.active == lower.id and space.tiles.frames[lower.id].position.x < space.tiles.frames[upper.id].position.x,
            "Move a column while retaining keyboard focus"): return
    var width: float = lower.bounds.size.x
    var neighbor: float = space.tiles.frames[upper.id].size.x
    await chord(KEY_EQUAL)
    await _wait_for(func(): return _settled(lower) and lower.bounds.size.x == width + 100. and space.tiles.frames[upper.id].size.x == neighbor,
        "Widening a column preserves its neighbor")


func _restore() -> void:
    var slot: int = feeds.active
    var token: String = feeds.info(slot).token
    await chord(KEY_M)
    if not await _wait_for(func(): return space.hidden(slot) and not space.views[slot].visible and feeds.active != slot,
            "Minimizing transfers focus"): return
    if not await tap_named(space.dock, "Window%d" % slot): return
    await _wait_for(func(): return feeds.active == slot and feeds.info(slot).token == token and _settled(space.views[slot]),
        "The dock restores the same live client")


func _workspaces() -> void:
    var slot: int = feeds.active
    var token: String = feeds.info(slot).token
    await chord(KEY_2, SUPER | SHIFT)
    if not await _wait_for(func(): return space.pages.current() == 2 and space.pages.members() == [slot] and feeds.active == slot,
            "Move the selected client to its own workspace"): return
    await chord(KEY_1)
    check(space.pages.members().size() == slots.size() - 1 and not space.views[slot].visible, "The other windows stay on the first desk")
    await chord(KEY_2)
    check(feeds.active == slot and feeds.info(slot).token == token, "Returning to the workspace restores its focus")
    await chord(KEY_1, SUPER | SHIFT)
    if not await choose_layout("DwindleWindows"): return
    await _wait_for(func(): return space.layout_name == "dwindle" and _all_tiled(), "Retile all clients on the first desk")


func _close() -> void:
    for count in range(slots.size(), 0, -1):
        var slot: int = feeds.active
        var token: String = feeds.info(slot).token
        var requested := Time.get_ticks_msec()
        await chord(KEY_W)
        var released := func(): return space.pages.members().size() == count - 1 and not space.find_window(token)
        if not await _wait_for(released, "Close one client and remove its window"): return
        close_ms.append(Time.get_ticks_msec() - requested)
        if count > 1 and not await _wait_for(func(): return feeds.active in space.pages.members() and _settled(space.views[feeds.active]),
                "Closing a tile reflows and focuses a survivor"): return
    if not reference:
        check(close_ms.max() < 1800, "Exited viewers release without waiting for tray recovery (%s ms)" % str(close_ms))
    var hud = game.ui
    if not await _wait_for(func(): return not space.showing and feeds.active == -1 and hud.play.visible and hud._play_tween == null,
            "Closing the final window returns input to the island"): return
    if recording: await pause(.5)
    # Sample at key down. Waiting for release can outlast a short HUD exit.
    _event(KEY_META,true,SUPER,0,KEY_LOCATION_LEFT)
    _event(KEY_P,true,SUPER)
    if not reference:
        check((hud._play_tween == null) == instant, "Work Focus follows the configured HUD motion")
    await process_frame
    _event(KEY_P,false,SUPER)
    _event(KEY_META,false,0,0,KEY_LOCATION_LEFT)
    var search_ready := func(): return game.work_focus.active and game.mode == "quick_find" and game.modules.quick_find.query.has_focus()
    if not await _wait_for(search_ready, "An empty Work Focus routes keys to the Launcher"): return
    if not await _wait_for(func(): return not hud.play.visible, "The island controls clear the Launcher"): return
    if recording: await pause(.65)
    await keyboard(KEY_ESCAPE)
    await _wait_for(func(): return not game.work_focus.active and game.mode.is_empty() and hud.play.visible and hud._play_tween == null,
        "Escape restores the island and its controls")
