extends "res://qa/ui_test.gd"
## Run against two private Sway outputs, either headless or hosted in Wayland windows.
var recording := "--record-outputs" in OS.get_cmdline_user_args()


func exercise() -> void:
    var runtime := OS.get_environment("NOOKEN_WORKSPACE_QA").path_join("run")
    if OS.get_environment("NOOKEN_DISPLAYS_QA") != "1" or not runtime.is_absolute_path() \
            or OS.get_environment("SWAYSOCK").get_base_dir() != runtime \
            or OS.get_environment("WAYLAND_DISPLAY").get_base_dir() != runtime \
            or OS.get_environment("XDG_RUNTIME_DIR") != runtime:
        check(false, "Display QA requires private Sway and Wayland sockets")
        quit(1)
        return
    var nested := "--nested-outputs" in OS.get_cmdline_user_args()
    var expected := ["WL-1", "WL-2"] if nested else ["HEADLESS-1", "HEADLESS-2"]
    var outputs: Variant = _sway(["-t", "get_outputs"])
    if not outputs is Array or outputs.size() != expected.size() \
            or not expected.all(func(id): return outputs.any(func(output): return output.name == id)):
        check(false, "Display QA needs a private two-output Sway session")
        quit(1)
        return

    var profile := profile_root().path_join("displays-%d" % Time.get_ticks_usec())
    root.title = "Nooked Display QA"
    await boot(profile)
    root.mode = Window.MODE_FULLSCREEN
    await create_timer(.5).timeout
    var first: Dictionary = await game.displays.read()
    if first.get("outputs", []).size() != 2:
        check(false, "Read both compositor outputs through the native job: " + str(first))
        await done()
        return
    check(first.game in expected, "The compositor identifies the fullscreen game window")
    var app_launch: Dictionary = await game.displays.open_apps(first.game)
    check(app_launch.get("error") == "Select another connected display to open its Launcher.",
        "The companion Launcher targets another connected display")
    var left: Dictionary = first.outputs[0]
    var right: Dictionary = first.outputs[1]
    if "--check-seat" in OS.get_cmdline_user_args():
        await _keyboard_focus(right if first.game == left.name else left)
    var before := _positions(first)
    var overlap := before.duplicate()
    overlap[right.name] = overlap[left.name]
    var rejected: Dictionary = await game.displays.arrange(before, overlap)
    check(rejected.get("error") == "Display positions overlap." and _positions(await game.displays.read()) == before,
        "Reject overlapping outputs without changing the compositor")
    var gap := before.duplicate()
    gap[right.name] = [left.rect.x + left.rect.width + 128, left.rect.y]
    rejected = await game.displays.arrange(before, gap)
    check(rejected.has("error"), "Reject an arrangement that strands the pointer")

    var arranged := {left.name: [0, 0], right.name: [-int(right.rect.width), 0]}
    var applied: Dictionary = await game.displays.arrange(before, arranged)
    check(_positions(applied) == arranged, "Apply a negative X coordinate to the second display: " + str(applied))
    rejected = await game.displays.arrange(before, before)
    check(rejected.has("error"), "Reject a stale arrangement after the compositor layout changes")
    var moved: Dictionary = await game.displays.move_to(right.name)
    await create_timer(.5).timeout
    check(moved.get("game") == right.name and root.mode == Window.MODE_FULLSCREEN and
        root.size == Vector2i(right.rect.width, right.rect.height), "Move the live fullscreen game to the second output: " + str(moved))
    _sway(["move container to output " + str(left.name)])
    await game.displays.restore()
    var restored: Dictionary = await game.displays.read()
    check(restored.get("game") == right.name and _positions(restored) == arranged, "Restore the saved game display and positions")

    if game.displays.has_companions():
        var fullscreen_blur: bool = game.stage.light.distance_blur_requires_fullscreen
        if fullscreen_blur:
            db.settings.quality = 2
            db.settings.render_percent = 100
            db.settings.focus = true
            game.apply_settings()
            check(game.stage.light.lens.dof_blur_far_enabled, "Distance blur is available before a display disconnects on NVK")
        _sway(["output " + str(right.name) + " power off"])
        await create_timer(1.).timeout
        var powered: Dictionary = await game.displays.read()
        check(powered.get("game") == left.name and powered.get("outputs", []).size() == 1 and
            root.size == Vector2i(left.rect.width, left.rect.height), "Powering off the game display moves it to a visible workspace")
        if fullscreen_blur:
            root.mode = Window.MODE_WINDOWED
            await create_timer(.5).timeout
            check(not game.stage.light.lens.dof_blur_far_enabled and db.settings.focus and is_equal_approx(root.scaling_3d_scale, 1.),
                "NVK desktop mode after display loss preserves the blur preference and the render scale")
            root.mode = Window.MODE_FULLSCREEN
        _sway(["output " + str(right.name) + " power on"])
        await create_timer(.75).timeout
        powered = await game.displays.read()
        check(powered.get("game") == left.name and _positions(powered) == arranged, "Waking a display restores its position")
        await game.displays.move_to(right.name)

    _sway(["output " + str(right.name) + " disable"])
    await create_timer(.5).timeout
    var unplugged: Dictionary = await game.displays.read()
    check(unplugged.get("game") == left.name and unplugged.get("outputs", []).size() == 1,
        "Disconnecting the game display keeps the game on the remaining output: " + str(unplugged))
    if "--measure-displays" in OS.get_cmdline_user_args():
        game.world_rendering.stop()
        db.settings.quality = 0
        db.settings.frame_limit = 60
        game.stage.apply_graphics()
        game.configure_battery_saver()
        await _measure("one output")
    _sway(["output " + str(right.name) + " enable"])
    await create_timer(.5).timeout
    restored = await game.displays.read()
    check(_positions(restored) == arranged and restored.get("game") == left.name,
        "Reconnected display recovers its position without moving the active game")
    if game.displays.has_companions():
        check(restored.get("default_background", {}).get("mode") == "camera", "New displays default to a live camera")
        await game.displays.set_background(right.name, "camera", "#123031")
        await create_timer(1.5).timeout
        var host: Window = game.companions._docks.get(right.name)
        check(is_instance_valid(host) and not host.is_embedded() and host._layered and
            (host.get_meta("_nooken_layer_ready", false) or host.get_meta("_nooked_layer_ready", false)) and
            host.dock.get_script() == game.monitors.workspace.dock.get_script() and
            host.dock.bar.find_child("NewWindow", true, false) is Button,
            "The second display runs the live WindowDock in its own native Godot window")
        var launcher: Control = game.ui._launcher_overlay
        check(game.companions.open_launcher(right.name) and game.mode == "quick_find" and
            launcher.get_viewport() == host and launcher.get_child_count() > 0,
            "The same game Launcher opens on the second display")
        game.close_all()
        await process_frame
        check(launcher.get_viewport() == root, "The Launcher returns to the main game window on close")
        var camera = host.camera
        var connected: Dictionary = restored.outputs.filter(func(output: Dictionary) -> bool: return output.name == right.name).front()
        check(is_instance_valid(camera) and camera.get_viewport() == host and host.dock.get_viewport() == host and
            host.world_3d == root.find_world_3d() and host.size == Vector2i(connected.rect.width, connected.rect.height) and
            not root.transparent_bg and not host.transparent_bg and not host.transparent,
            "One opaque native-size game viewport renders the island and dock on the second display")
        var look := InputEventMouseMotion.new()
        look.button_mask = MOUSE_BUTTON_MASK_RIGHT
        look.relative = Vector2(95., 30.)
        camera._handle_input(look)
        var parked: Transform3D = camera.viewpoint
        var follow: Transform3D = game.stage.camera.global_transform
        game.stage.camera.global_transform = follow.translated_local(Vector3(1., 2., 3.))
        await process_frame
        check(camera.global_transform.is_equal_approx(parked), "Gameplay camera movement leaves the parked angle fixed")
        var started := Time.get_ticks_msec()
        var handed_off: Dictionary = await game.displays.move_to(right.name)
        check(handed_off.get("game") == right.name and Time.get_ticks_msec() - started >= 500,
            "Play on the companion output waits for the live camera glide")
        await game.displays.move_to(left.name)
        await create_timer(1.25).timeout
        camera = host.camera
        check(is_instance_valid(camera) and camera.global_transform.is_equal_approx(parked),
            "The old gameplay display returns to its own saved view after a handoff")
        var solid: Dictionary = await game.displays.set_background(right.name, "solid", "#123031")
        await create_timer(.75).timeout
        check(solid.get("backgrounds", {}).get(right.name) == {"mode": "solid", "color": "#123031"} and
            not is_instance_valid(camera), "Solid mode persists the color and releases the live viewport")
        await game.displays.set_background(right.name, "camera", "#123031")
        await create_timer(1.).timeout
        camera = host.camera
        check(is_instance_valid(camera) and camera.viewpoint.is_equal_approx(parked), "The display keeps its viewpoint when the live renderer is reopened")
        if "--gallery" in OS.get_cmdline_user_args():
            await _check_hosted_window(right.name, host, "")
        else:
            for kind: String in ["terminal", "editor"]:
                if game.monitors.workspace.Apps.available(kind):
                    await _check_hosted_window(right.name, host, kind)
                    break
    if "--measure-displays" in OS.get_cmdline_user_args(): await _measure("two outputs")
    await done()


# Dwell only in evidence mode. Timing and input checks run without capture.
func _show_frame(seconds := .65) -> void:
    if recording: await create_timer(seconds).timeout


# Send events through the companion's real viewport so focus, modifier mapping
# and the continuation of a grab outside the frame are all part of the test.
func _drag_app(host: Window, start: Vector2, finish: Vector2, resize := false) -> void:
    var button := MOUSE_BUTTON_RIGHT if resize else MOUSE_BUTTON_LEFT
    var mask := MOUSE_BUTTON_MASK_RIGHT if resize else MOUSE_BUTTON_MASK_LEFT
    var press := InputEventMouseButton.new()
    press.button_index = button
    press.button_mask = mask
    press.pressed = true
    press.meta_pressed = true
    press.position = start
    press.global_position = start
    host.push_input(press, true)
    await process_frame
    var previous := start
    var begin := Time.get_ticks_usec()
    var reflowed := false
    while previous != finish:
        var progress := minf(1., (Time.get_ticks_usec() - begin) / 440000.)
        var motion := InputEventMouseMotion.new()
        motion.position = start.lerp(finish, smoothstep(0., 1., progress)) if progress < 1. else finish
        motion.global_position = motion.position
        motion.relative = motion.position - previous
        motion.meta_pressed = true
        motion.button_mask = mask
        host.push_input(motion, true)
        if resize and not reflowed and progress >= .35:
            # Reproduce the dock's deferred reservation change at a fixed point
            # in the gesture, even on a machine where the dock settled early.
            host.apps._resize_views()
            reflowed = true
            check(host.apps._grab and host.apps._grab._drag, "A changing dock keeps the client's active resize")
        previous = motion.position
        await process_frame
    var release := InputEventMouseButton.new()
    release.button_index = button
    release.position = finish
    release.global_position = finish
    host.push_input(release, true)
    await process_frame
    check(not host.apps._grab, "Releasing Super before the mouse leaves no grab behind")


# Read the compositor independently of the game. Reconnecting a nested display
# can change its size and leave a gap between the two physical rectangles.
func _home_pointer(host: Window, connector: String) -> Vector2:
    var outputs: Variant = _sway(["-t", "get_outputs"])
    if not outputs is Array or outputs.size() != 2: return Vector2.INF
    var source := Rect2()
    var destination := Rect2()
    for output: Dictionary in outputs:
        if not output.active: return Vector2.INF
        var rect: Dictionary = output.rect
        var area := Rect2(rect.x, rect.y, rect.width, rect.height)
        if output.name == connector: source = area
        else: destination = area
    if not source.has_area() or not destination.has_area(): return Vector2.INF
    var viewport := host.get_visible_rect()
    return viewport.position + (destination.get_center() - source.position) * viewport.size / source.size


func _snap_app(host: Window, view: Control, left: bool) -> bool:
    var room: Rect2 = host.apps.room()
    var start: Vector2 = view.viewport_bounds().get_center()
    var edge := Vector2(room.position.x + 2. if left else room.end.x - 2., room.get_center().y)
    await _drag_app(host, start, edge / view.density)
    var snapped := func(): return view.allocated.has_area() and not view.in_transition() and not view.resizing() \
        and (view.allocated.get_center().x < room.get_center().x) == left and view.presented_frame() == view.allocated
    return await _wait_for(snapped, "Super drag snaps to the companion's " + ("left" if left else "right") + " edge")


func _companion_key(host: Window, code: Key) -> void:
    for down in [true, false]:
        var key := InputEventKey.new()
        key.pressed = down
        key.meta_pressed = down
        key.keycode = code
        key.physical_keycode = code
        host.push_input(key, true)
        await process_frame


func _sibling(output: String, host: Window) -> int:
    var space = game.monitors.workspace
    var candidates: Array = space.Apps.entries().filter(func(item): return item[1] == "Lighthouse" and space.Apps.desktop_id(item[0]))
    if candidates.size() != 1 or not space.launch(candidates.front()[0], computer_profile("shore"), true):
        check(false, "Launch a second independent viewer")
        return -1
    var slot: int = game.monitors.selected
    var live := func(): return game.feeds.info(slot).get("state") == "live" and game.feeds.texture(slot) and space.views.has(slot)
    if not await _wait_for(live, "Receive an independent background buffer"): return -1
    await _show_frame()
    if not game.companions.move_app(slot, output, Vector2(535, 275)):
        check(false, "Move the second live viewer to the same companion")
        return -1
    if not await _wait_for(func(): return host.apps.views.has(slot) and host.apps.views[slot].visible \
            and not host.apps.views[slot].in_transition(), "The other viewer occupies the companion page"): return -1
    await _show_frame()
    return slot


func _check_hosted_window(output: String, host: Window, kind: String) -> void:
    var space = game.monitors.workspace
    var gallery := "--gallery" in OS.get_cmdline_user_args()
    if gallery:
        var candidates: Array = space.Apps.entries().filter(func(item): return item[1] == "Harbor" and space.Apps.desktop_id(item[0]))
        if candidates.size() != 1:
            check(false, "The private application catalog contains the Harbor viewer")
            return
        kind = candidates.front()[0]
        space.set_layout("floating")
    var opened: bool = space.launch(kind, computer_profile("shore"), true)
    check(opened, "Start a real app in the game desktop")
    if not opened: return
    var slot: int = game.monitors.selected
    var deadline := Time.get_ticks_msec() + 10000
    while (game.feeds.info(slot).get("state") != "live" or not game.feeds.texture(slot)) and Time.get_ticks_msec() < deadline:
        await process_frame
    var view: Control = space.views.get(slot)
    if not is_instance_valid(view) or not game.feeds.texture(slot):
        check(false, "The app has a game window and a live feed")
        return
    var token: String = game.feeds.info(slot).token
    var marker := OS.get_environment("NOOKEN_WORKSPACE_QA").path_join("capture-outputs")
    if recording:
        check(DirAccess.make_dir_absolute(marker) == OK, "Begin recording both private outputs")
        await _show_frame(1.)
    check(game.companions.move_app(slot, output, Vector2(180, 165)), "Move the app to a companion display")
    await process_frame
    check(host.apps.views.get(slot) == view and view.get_viewport() == host and game.feeds.info(slot).token == token,
        "The same FlatWindow node and opened client move to the companion viewport")
    check(not JSON.stringify(_sway(["-t", "get_tree"])).contains("Nooked app · "),
        "The window is absent from the outer compositor's toplevels")
    await _show_frame()
    if gallery:
        var initial: Rect2 = view.viewport_bounds()
        var handle := initial.position + initial.size * .8
        await _drag_app(host, handle, handle - initial.size * .25, true)
        var shrunk := func(): return not view.resizing() and not view.in_transition() \
            and view.viewport_bounds().size.x < initial.size.x and view.viewport_bounds().size.y < initial.size.y
        if not await _wait_for(shrunk, "Super and right drag resize a live client on the companion"): return
        await _show_frame()
        if not await _snap_app(host, view, true): return
        await _show_frame()
        var other := await _sibling(output, host)
        if other < 0: return
        var sibling: Control = host.apps.views[other]
        if not await _snap_app(host, sibling, false): return
        check(not view.allocated.intersects(sibling.allocated) and host.apps.room().encloses(view.allocated)
            and host.apps.room().encloses(sibling.allocated), "Both companion clients fit side by side with no overlap")
        await _show_frame()
        await _companion_key(host, KEY_LEFT)
        check(game.feeds.active == slot, "Super Left returns focus to the first client on this display")
        await _companion_key(host, KEY_RIGHT)
        check(game.feeds.active == other, "Super Right cycles in companion dock order")
        await _companion_key(host, KEY_LEFT)
        await _show_frame()
        host.apps.zoom(slot, true)
        check(view.in_transition() and not host.disable_3d and not host.camera.covered,
            "The companion camera draws behind the expanding app")
        check(sibling.visible and sibling.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_DISABLED
            and host.apps._view_at(sibling.viewport_bounds().get_center()) != sibling,
            "The background client stays visible without receiving pointer events")
        var fills_host := func(): return host.apps.fullscreen_id == slot and not view.in_transition() and not view.resizing() \
            and view.source.size == host.size and view.presented_frame() == Rect2(Vector2.ZERO, Vector2(host.size))
        if await _wait_for(fills_host, "Fullscreen uses the companion's resolution and origin"):
            check(host.disable_3d and host.camera.covered and not sibling.visible,
                "A settled fullscreen surface suspends the covered camera and sibling")
            await _show_frame()
            await _viewer_input(slot, view, host)
        host.apps.zoom(slot, true)
        await _wait_for(func(): return host.apps.fullscreen_id < 0 and not view.in_transition() and not view.resizing(),
            "Leave fullscreen on the companion")
        check(not host.disable_3d and not host.camera.covered and sibling.visible
            and sibling.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_INHERITED,
            "Restore the live camera and the other window's input")
        await _show_frame()
        check(host.apps.focus_slot(other), "Focus the second viewer before changing pages")
        host.apps.choose_page(7, true)
        await process_frame
        check(host.apps.page == 7 and sibling.visible and not view.visible, "Move only the focused client to the seventh workspace")
        await _companion_key(host, KEY_TAB)
        check(host.apps.page == 1 and game.feeds.active == slot, "Super Tab wraps past unoccupied companion pages")
        for down in [true, false]:
            var wheel := InputEventMouseButton.new()
            wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
            wheel.pressed = down
            wheel.meta_pressed = true
            wheel.position = view.viewport_bounds().get_center()
            wheel.global_position = wheel.position
            host.push_input(wheel, true)
            await process_frame
        check(host.apps.page == 7 and game.feeds.active == other, "Super wheel steps once through companion workspaces")
        host.apps.choose_page(1, true)
        await process_frame
        check(sibling.visible and view.visible, "Moving back restores both companion clients")
        game.feeds.close_app(other)
        if not await _wait_for(func(): return not host.apps.views.has(other), "Closing the sibling keeps the original window"): return
        var page: int = host.apps.page
        host.apps.choose_page(page + 1)
        check(not view.visible and slot in space.covered_slots(), "Other companion pages stop full-rate uploads")
        check(game.feeds.cursor.custom_viewport == root, "Changing the companion page returns the pointer canvas to the game")
        await _show_frame()
        host.apps.choose_page(page)
        check(view.visible and slot not in space.covered_slots(), "Returning to the app's page restores updates")
    await _show_frame()
    host.apps.minimize(slot)
    check(host.windows[slot].hidden and not view.visible, "Minimize to the companion game dock")
    await _show_frame()
    host.task_action(slot, "focus")
    check(view.visible and not host.windows[slot].hidden and game.feeds.info(slot).token == token,
        "The companion dock restores the same window")
    await _show_frame()
    await _check_companion_dock(host, slot, view)
    if gallery:
        var home := _home_pointer(host, output)
        if not home.is_finite() or host.get_visible_rect().has_point(home):
            check(false, "The game display has a reachable drop target outside the companion")
            return
        await _drag_app(host, view.viewport_bounds().get_center(), home)
    else:
        check(game.companions.bring_home(slot, true, Vector2(180, 165)), "Return the window to the island")
    if not await _wait_for(func(): return space.views.get(slot) == view and view.get_viewport() == root \
            and game.feeds.info(slot).token == token, "Returning the window reattaches the same FlatWindow in the main game"): return
    if gallery:
        await _show_frame()
        check(game.companions.move_app(slot, output), "Hand off the surviving app again before disconnect")
        await _show_frame()
        _sway(["output " + output + " disable"])
        var recovered := func(): return not game.companions.has_app(slot) and space.views.get(slot) == view \
            and view.get_viewport() == root and game.feeds.info(slot).get("token") == token
        if await _wait_for(recovered, "Disconnecting the companion recovers the same client and window"):
            check(game.feeds.cursor.custom_viewport == root, "Disconnect keeps the pointer on a live viewport")
            space.open_view(slot)
            if await _wait_for(func(): return game.feeds.active == slot and view.visible and not view.in_transition() \
                    and not view.resizing(), "Recover keyboard focus on the surviving display"):
                await _viewer_input(slot, view, root)
        await _show_frame(1.)
        _sway(["output " + output + " enable"])
        if await _wait_for(func(): return game.companions._docks.has(output), "Reconnect the companion after app recovery"):
            check(not game.companions.has_app(slot) and space.views.get(slot) == view, "Reconnect does not steal the recovered client")
    if recording:
        await _show_frame(1.4)
        check(DirAccess.remove_absolute(marker) == OK, "Complete the display recording")
    game.feeds.close_app(slot)
    await create_timer(.35).timeout


func _wait_for(condition: Callable, label: String) -> bool:
    var deadline := Time.get_ticks_msec() + 6000
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    var ready: bool = condition.call()
    check(ready, label)
    return ready


func _keyboard_focus(other: Dictionary) -> void:
    var point := Vector2i(other.rect.x + other.rect.width / 2, other.rect.y + other.rect.height / 2)
    var moved: Variant = _sway(["seat seat0 cursor set %d %d" % [point.x,point.y]])
    check(moved is Array and moved.size() == 1 and moved[0].get("success",false), "Move the pointer to the companion output")
    await process_frame
    var presses: Array[bool] = []
    var record := func(event: InputEvent):
        if event is InputEventKey and event.keycode == KEY_F13 and not event.echo:
            presses.append(event.pressed)
    root.window_input.connect(record)
    var sent := OS.execute("wtype",["-k","F13"])
    if sent == 0:
        await _wait_for(func(): return presses.size() >= 2, "The private seat delivered a key press and release")
    root.window_input.disconnect(record)
    check(sent == 0 and presses == [true,false] and root.has_focus(),
        "The keyboard stays with the game across outputs")


func _viewer_input(slot: int, view: Control, host: Window) -> void:
    var pixel: Vector2i = view.source.position + view.source.size / 3
    var point: Vector2 = view.point_for(Vector2(pixel))
    for pressed in [true, false]:
        var mouse := InputEventMouseButton.new()
        mouse.position = point
        mouse.global_position = point
        mouse.button_index = MOUSE_BUTTON_LEFT
        mouse.pressed = pressed
        host.push_input(mouse, true)
        await process_frame
    var picked := "Harbor picked %d %d" % [pixel.x, pixel.y]
    if not await _wait_for(func(): return picked in game.feeds.info(slot).get("title", ""),
            "The viewer receives the exact pixel on " + host.title): return
    await _show_frame(.48)
    for pressed in [true, false]:
        var key := InputEventKey.new()
        key.pressed = pressed
        key.keycode = KEY_F
        key.physical_keycode = KEY_F
        host.push_input(key, true)
        await process_frame
    await _wait_for(func(): return "Harbor cleared" in game.feeds.info(slot).get("title", ""),
        "The viewer receives keyboard input on " + host.title)


func _check_companion_dock(host: Window, slot: int, view: Control) -> void:
    var space = game.monitors.workspace
    await process_frame
    var normal: float = host.dock.bar.size.y
    space.set_dock_preference("density", "compact")
    space.set_dock_preference("width", "full")
    await _dock_synced(host)
    check(host.dock.bar.size.y < normal and host.dock.bar.size.x > host.dock.size.x * .9,
        "The second display adopts the same compact full-width dock")
    host.apps.choose_page(7)
    await process_frame
    var current: Button = host.dock.active_workspace_button()
    check(current and current.text == "7" and current.get_meta("current", false),
        "The dock shows the real workspace number when only pages 1 and 7 are occupied")
    host.apps.choose_page(1)
    host.apps.zoom(slot)
    await create_timer(.35).timeout
    check(view.allocated == host.apps.room(), "The maximized app clears the compact top dock")
    space.set_dock_position("bottom")
    await _dock_synced(host)
    check(host.dock.edge == "bottom" and view.allocated == host.apps.room(),
        "A maximized app follows the dock when its reserved edge changes")
    host.apps.zoom(slot, true)
    await create_timer(.5).timeout
    check(not host.dock.visible and view.allocated == Rect2(Vector2.ZERO, Vector2(host.size)),
        "Fullscreen on the companion display releases the entire dock area")
    host.apps.zoom(slot, true)
    space.set_dock_position("top")
    space.set_dock_preference("density", "standard")
    space.set_dock_preference("width", "fit")
    await _dock_synced(host)
    check(host.dock.visible and is_equal_approx(host.dock.bar.size.y,normal),
        "Leaving fullscreen restores the dock (visible %s, height %s, expected %s)" % [
            host.dock.visible, host.dock.bar.size.y, normal])


func _dock_synced(host: Window) -> void:
    # Output discovery polls independently of the game's frame rate.
    var revision: int = game.monitors.workspace.dock.config_revision
    var deadline := Time.get_ticks_msec() + 3000
    while host.dock.source_config != revision and Time.get_ticks_msec() < deadline:
        await process_frame
    await process_frame
    check(host.dock.source_config == revision, "The companion applied the current dock preferences")


func _positions(status: Dictionary) -> Dictionary:
    var positions := {}
    for output: Dictionary in status.get("outputs", []):
        positions[output.name] = [int(output.rect.x), int(output.rect.y)]
    return positions


func _sway(args: PackedStringArray) -> Variant:
    var reply := []
    if OS.execute("swaymsg", args, reply, false) != 0 or reply.is_empty(): return null
    return JSON.parse_string(reply[0])


func _measure(label: String) -> void:
    await create_timer(2.).timeout
    await RenderingServer.frame_post_draw
    var start := Time.get_ticks_usec()
    var previous := start
    var intervals: Array[int] = []
    while previous - start < 4000000:
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        intervals.append(now - previous)
        previous = now
    intervals.sort()
    print("DISPLAY_PACING ", JSON.stringify({
        "configuration": label, "size": [root.size.x, root.size.y], "intervals": intervals.size(),
        "fps": intervals.size() * 1000000. / (previous - start),
        "frame_ms_p95": intervals[ceili(intervals.size() * .95) - 1] * .001,
    }))
