extends "res://qa/ui_test.gd"
## Run against a private Sway instance with exactly two headless outputs.


func exercise() -> void:
    var expected := ["HEADLESS-1", "HEADLESS-2"]
    var outputs: Variant = _sway(["-t", "get_outputs"])
    if not outputs is Array or outputs.map(func(output): return output.name).any(func(id): return id not in expected) \
            or outputs.size() != expected.size() or OS.get_environment("PUFFIN_DISPLAYS_QA") != "1":
        check(false, "Display QA needs a private two-output headless Sway session")
        quit(1)
        return

    var profile := profile_root().path_join("displays-%d" % Time.get_ticks_usec())
    root.title = "Landside Display QA"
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
        check(is_instance_valid(host) and not host.is_embedded() and host.get_meta("_puffin_layer_ready", false) and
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
        for kind: String in ["terminal", "editor"]:
            if game.monitors.workspace.Apps.available(kind):
                await _check_hosted_window(right.name, host, kind)
                break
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
    if "--measure-displays" in OS.get_cmdline_user_args(): await _measure("two outputs")
    await done()


func _check_hosted_window(output: String, host: Window, kind: String) -> void:
    var space = game.monitors.workspace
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
    check(game.companions.move_app(slot, output, Vector2(180, 165)), "Move the app to a companion display")
    await process_frame
    check(host.apps.views.get(slot) == view and view.get_viewport() == host and game.feeds.info(slot).token == token,
        "The same FlatWindow node and opened client move to the companion viewport")
    check(not JSON.stringify(_sway(["-t", "get_tree"])).contains("Landside app · "),
        "The window is absent from the outer compositor's toplevels")
    host.apps.minimize(slot)
    check(host.windows[slot].hidden and not view.visible, "Minimize to the companion game dock")
    host.task_action(slot, "focus")
    check(view.visible and not host.windows[slot].hidden and game.feeds.info(slot).token == token,
        "The companion dock restores the same window")
    await _check_companion_dock(host, slot, view)
    check(game.companions.bring_home(slot, true, Vector2(180, 165)) and space.views.get(slot) == view and view.get_viewport() == root,
        "Returning the window reattaches the same FlatWindow in the main game")
    game.feeds.close_app(slot)
    await create_timer(.35).timeout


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
    print("Display pacing %s %s: %.1f FPS, %.1f ms p95" % [label, root.size,
        intervals.size() * 1000000. / (previous - start), intervals[floori((intervals.size() - 1) * .95)] * .001])
