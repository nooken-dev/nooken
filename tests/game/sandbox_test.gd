extends "res://qa/ui_test.gd"
## Exercise the standalone scene without launching external apps. Pass
## -- --white-sandbox to reach that scene through the normal player launcher.
const Sandbox := preload("res://sandbox/sandbox.gd")
const SCENE := "res://sandbox/sandbox.tscn"
const U := preload("res://ui/paint.gd")
const Platform := preload("res://desktop/platform.gd")
const Surface := preload("res://sandbox/desktop/surface.gd")
const Navigation := preload("res://sandbox/navigation.gd")
const Projector := preload("res://sandbox/devices/projector.gd")
const ACTIONS := ["Apps", "Windows", "Next", "Tile", "Hide", "Left", "Right", "Center"]
const STATUS := ["StatusWorkspace1", "StatusWorkspace2", "StatusWorkspace3", "StatusWorkspace4",
    "System", "Clock", "Help"]


# Exercise the real shortcut, toggle and status updates without switching
# the host display or relying on a particular compositor's fullscreen API.
class WindowModes extends "res://runtime/window_layout.gd":
    var active := false

    func is_fullscreen() -> bool:
        return active

    func fullscreen(value: bool) -> void:
        active = value
        fullscreen_settled.emit()


# Exercise the live Surface and input routing without starting a process.
class ClientHost extends "res://sandbox/desktop/host.gd":
    var buttons: Array[MouseButton] = []
    var releases: Array[MouseButton] = []
    var motion := 0

    func _init() -> void:
        feeds = Feeds.new()
        add_child(feeds)
        feeds.add_child(feeds.stats)
        feeds.add_child(feeds.cursor)
        feeds.nested = true
        feeds.clients[0] = {"width":480, "height":270, "state":"live"}
        feeds.set_process(false)

    func refresh_apps() -> void:
        pass

    func focus_target(view: Frame) -> Frame:
        return view

    func suspend(slot: int, value: bool) -> bool:
        feeds.clients[slot].suspended = value
        return true

    func select(slot: int) -> void:
        feeds.active = slot

    func blur() -> void:
        feeds.active = -1

    func pointer(_slot: int, event: InputEventMouse, _at: Vector2i, _point: Vector2) -> void:
        if event is InputEventMouseButton:
            (buttons if event.pressed else releases).append(event.button_index)
        elif event is InputEventMouseMotion:
            motion += 1


func exercise() -> void:
    # Godot otherwise reports a 64 x 64 window to the headless compositor.
    if DisplayServer.get_name() == "headless": root.size = Vector2i(1000, 654)
    var profile := profile_root().path_join("sandbox-%d-%d" % [Time.get_ticks_usec(), randi()])
    var saved := _saves(profile)
    var launcher := "--white-sandbox" in OS.get_cmdline_user_args()
    var entry = load("res://world.tscn" if launcher else SCENE).instantiate()
    entry.qa_path = profile
    root.add_child(entry)
    current_scene = entry
    if launcher:
        var deadline := Time.get_ticks_msec() + 10000
        while not current_scene is Sandbox and Time.get_ticks_msec() < deadline:
            await process_frame
    else:
        await entry.started
    await process_frame
    check(current_scene is Sandbox and current_scene.scene_file_path == SCENE and current_scene.qa_path == profile,
        "Launch the standalone sandbox scene in a disposable profile")
    if current_scene is Sandbox:
        game = current_scene
        _render_pacing()
        await _interface()
        await _keyboard_focus()
        await _status_bar()
        await _camera()
        await _builder()
        await _client_pointer()
        await _dock_and_launcher()
        await _dock_pins()
        await _youtube_device()
        await _pointer_only_field()
        await _windows()
        game.queue_free()
        await process_frame
    check(saved == _saves(profile), "Opening, using and leaving the sandbox preserves island saves")
    print("QA checks ", checks, " issues ", failures)
    quit(1 if failures else 0)


func _render_pacing() -> void:
    var saver = game.battery_saver
    var pacing = game.world_rendering
    var previous := Engine.max_fps
    Engine.max_fps = 120
    if DisplayServer.get_name() != "headless":
        pacing._last_activity = Time.get_ticks_usec() - 11000000
        game._pace_rendering()
        check(Engine.max_fps < 120 and (pacing.is_idling() or Engine.max_fps == 30),
            "A settled sandbox uses the room's idle pacing")
        game._input(InputEventMouseMotion.new())
        check(pacing.drawing and not pacing.is_idling() and Engine.max_fps == 120,
            "Pointer input restores active rendering before handling the event")
    var source := ["battery"]
    saver.setup(func(_job: String, args: Dictionary, reply: Callable):
        if args.get("action") == "power_source": reply.call({"source":source[0]}))
    game._pace_rendering()
    check(Engine.max_fps == 60, "The sandbox frame loop applies the battery cap")
    source[0] = "external"
    saver._next_poll = 0
    game._pace_rendering()
    check(Engine.max_fps == 120, "External power restores the sandbox's active cap")
    saver.setup(Callable())
    Engine.max_fps = previous


func _saves(profile: String) -> Dictionary:
    var files := {}
    var user := OS.get_user_data_dir()
    for folder: String in [profile, profile.path_join("Sandbox"), user, user.path_join("Sandbox")]:
        for name: String in ["island.json", "island.last.json", "Tutorial/island.json", "settings.json",
                "projects.json", "devices.json", "journal.json", "stock-settings.toml"]:
            var path := folder.path_join(name)
            if FileAccess.file_exists(path): files[path] = FileAccess.get_sha256(path)
    return files


func _interface() -> void:
    check(game.camera == root.get_camera_3d() and game.camera.projection == Camera3D.PROJECTION_ORTHOGONAL,
        "The sandbox owns the active orthographic camera")
    var targets: Array[Rect2] = []
    for action: String in ACTIONS + STATUS:
        var button := game.hud.get_node_or_null(action) as Button
        if not button:
            check(false, "Missing HUD action " + action)
            continue
        var bounds := button.get_global_rect()
        var context := &"sandbox" if action in ["Apps", "Next"] else &""
        var label := L10n.text(action, context)
        if action.begins_with("StatusWorkspace"):
            label = L10n.text("Workspace %d") % int(action.right(1))
        var positioned: bool = bounds.end.y <= game.hud.top_inset() if action in STATUS \
            else bounds.position.y >= root.get_visible_rect().end.y - game.hud.bottom_inset()
        check(_target(button) and button.accessibility_name == label and positioned
            and not targets.any(func(other: Rect2): return other.intersects(bounds)),
            action + " has a distinct, accessible on-screen target")
        targets.append(bounds)
    check(game.hud.get_node("Next").disabled and game.hud.get_node("Hide").disabled,
        "A fresh workspace disables Next and Hide")
    await keyboard(KEY_I)
    var buttons: Array = game.hud.find_children("*", "Button", true, false)
    check(not game.panel and not game.builder.active and game.desktop.windows().is_empty() and not game.get("db")
        and buttons.filter(func(b): return b.is_visible_in_tree()).size() == ACTIONS.size() + STATUS.size(),
        "The Pockets shortcut leaves the sandbox without an island session")


func _target(button: Button) -> bool:
    var bounds := button.get_global_rect()
    return button.is_visible_in_tree() and root.get_visible_rect().encloses(bounds) \
        and minf(bounds.size.x, bounds.size.y) >= 24.


func _keyboard_focus() -> void:
    var apps := game.hud.get_node("Apps") as Button
    await keyboard(KEY_TAB)
    check(apps.has_focus(), "Tab enters the HUD on Apps")
    if not apps.has_focus(): return
    var remaining: Array = game.hud.find_children("*", "Button", true, false).filter(
        func(b): return b.is_visible_in_tree() and not b.disabled)
    for i in remaining.size():
        var focused := root.gui_get_focus_owner()
        if focused not in remaining: break
        remaining.erase(focused)
        await keyboard(KEY_TAB)
    check(remaining.is_empty() and apps.has_focus(), "Tab cycles through all enabled HUD buttons and skips disabled actions")
    if not apps.has_focus(): return
    await keyboard(KEY_ENTER)
    if OS.get_name() == "Windows" and not Platform.hosted():
        check(not game.desktop.host.feeds and game.desktop.apps().map(func(app): return app.kind) == ["navigation", "controls", "settings", "band_cues"]
            and L10n.text("Apps need the Linux edition") in _labels(game),
            "Without WSL, Apps shows built-in tools and a Linux hint instead of enumerating Windows windows")
    var search := game.find_child("SearchApps", true, false) as LineEdit
    check(search and search.has_focus(), "Enter opens Apps with search focused")
    if not search: return
    var panel := search.find_parent("Apps") as Control
    var inside := true
    for reverse in [true, true, false, false]:
        await keyboard(KEY_TAB, false, reverse)
        var focused := root.gui_get_focus_owner()
        if not focused or not panel or not panel.is_ancestor_of(focused) \
                or not panel.get_global_rect().encloses(focused.get_global_rect()) \
                or not root.get_visible_rect().encloses(focused.get_global_rect()):
            inside = false
    check(inside and search.has_focus(), "Tab and Shift+Tab keep focus visible inside Apps")
    await keyboard(KEY_ESCAPE)
    check(not game.panel and apps.has_focus(), "Escape returns focus to the menu opener")
    await keyboard(KEY_ESCAPE)
    check(not root.gui_get_focus_owner(), "Escape releases the HUD back to the field")


func _status_bar() -> void:
    var desk = game.desktop
    var at: Vector3 = game.navigation.focus_point
    var bar: Rect2 = game.hud.get_node("StatusBar").get_global_rect()
    await hit(bar.get_center())
    await hit(bar.get_center(), MOUSE_BUTTON_WHEEL_UP)
    check(bar.position == Vector2.ZERO and bar.size.x == root.get_visible_rect().size.x
        and game.navigation.focus_point.is_equal_approx(at) and is_equal_approx(game.navigation.zoom, 1.),
        "The status bar spans the screen and shields the field from clicks and scrolling")
    await click(game.hud.get_node("StatusWorkspace3"))
    check(desk.workspace == 3 and game.hud.get_node("StatusWorkspace3").button_pressed
        and not game.hud.get_node("StatusWorkspace1").button_pressed, "The bar selects the active workspace")
    await click(game.hud.get_node("StatusWorkspace1"))
    await _system()
    await _calendar()
    await click(game.hud.get_node("Help"))
    var controls = desk.frame("controls")
    check(controls and controls.visible and desk.workspace == 1 and game.navigation.focus_point.is_equal_approx(at),
        "Help opens Controls without shifting the camera focus")
    if controls: await _tool_layout(controls)


func _setting(title: String) -> Button:
    for button: Button in game.find_children("*", "Button", true, false):
        if button.is_visible_in_tree() and button.get_meta(&"setting_title", "") == title:
            return button
    return null


func _system() -> void:
    var layout = game.tray._windows
    var modes := WindowModes.new()
    game.tray._windows = modes
    await click(game.hud.get_node("System"))
    await process_frame
    check(game.panel == "system", "System opens the status and settings menu")
    if not await _tap(game, "Settings"): return
    var settings = game.desktop.frame("settings")
    var motion := settings.find_child("ReduceMotion", true, false) as Button
    var full := settings.find_child("Fullscreen", true, false) as Button
    check(not game.panel and settings.visible and motion and full, "System opens a dedicated Settings window")
    if motion: await _reveal(motion)
    if motion:
        var before: bool = game.reduced_motion
        await click(motion)
        check(game.reduced_motion != before and U.reduced_motion == game.reduced_motion
            and motion.text == (L10n.text("Off") if before else L10n.text("On")),
            "Reduce motion updates the scene, Paint and switch immediately")
        await click(motion)
        check(game.reduced_motion == before and U.reduced_motion == before, "Restore the original motion setting")
    if full:
        await keyboard(KEY_F11)
        check(modes.active and full.text == L10n.text("On"), "F11 updates the Full screen switch")
        await click(full)
        check(not modes.active and full.text == L10n.text("Off"), "The switch exits the requested fullscreen mode")
    await _ground_options()
    await _camera_settings()
    await _window_layout_options()
    game.desktop.close_window("settings")
    game.tray._windows = layout
    check(not game.panel, "Closing Settings returns to the desktop")


func _ground_options() -> void:
    var picker := game.find_child("GroundStyle", true, false) as OptionButton
    check(picker and picker.accessibility_name == L10n.text("Ground") and picker.item_count == 5,
        "Settings offers an accessible picker with all five ground styles")
    if not picker: return
    await _reveal(picker)
    check(game.ground_style == "panels" and game._field.ground_style == "panels" and picker.selected == 0,
        "Panel tiles are the starting floor")
    await click(picker)
    await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    check(game.ground_style == "grid" and game._field.ground_style == "grid",
        "The studio grid applies immediately from the Ground picker")
    var preferences := ConfigFile.new()
    check(preferences.load(game._interface_path) == OK and preferences.get_value("ground", "style", "") == "grid",
        "The chosen ground style is written to the sandbox profile")
    await click(picker)
    await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    check(game.ground_style == "grass" and game._field.ground_style == "grass",
        "The original white meadow remains selectable")
    for floor_id in ["plaza", "dusk"]:
        await click(picker)
        await keyboard(KEY_DOWN)
        await keyboard(KEY_ENTER)
        check(game.ground_style == floor_id and game._field.ground_style == floor_id,
            "The picker activates " + floor_id + " on the live floor")
    var effects := game.find_child("CameraEffects", true, false) as Button
    check(effects and game.camera_effects, "The camera effects switch starts on")
    if effects:
        await _reveal(effects)
        await click(effects)
        check(not game.camera_effects and not game.camera.environment.fog_enabled
            and preferences.load(game._interface_path) == OK and not preferences.get_value("camera", "effects", true),
            "The effects switch updates the camera and saves the preference")
        await click(effects)
    await _reveal(picker)
    await click(picker)
    await keyboard(KEY_HOME)
    await keyboard(KEY_ENTER)
    check(game.ground_style == "panels" and game._field.ground_style == "panels",
        "Switching back restores the floor panels")


func _camera_settings() -> void:
    var settings = game.desktop.frame("settings")
    var blur := settings.find_child("CameraBlur", true, false) as HSlider
    var focus := settings.find_child("CameraFocus", true, false) as HSlider
    var fog := settings.find_child("CameraFog", true, false) as HSlider
    check(blur and focus and fog and is_equal_approx(game.camera_blur, .35),
        "Settings starts with gentler tilt-shift and separate focus and haze controls")
    if not blur or not focus or not fog: return
    for control: HSlider in [blur, focus, fog]:
        await _reveal(control)
        control.grab_focus()
        await keyboard(KEY_LEFT)
        await process_frame
    check(is_equal_approx(game.camera_blur, .34) and is_equal_approx(game.camera_focus, .64) \
        and is_equal_approx(game.camera_fog, .99), "The keyboard adjusts each camera control independently")
    await create_timer(.40).timeout
    var saved := ConfigFile.new()
    check(saved.load(game._interface_path) == OK and is_equal_approx(saved.get_value("camera", "blur", 0.), .34),
        "Camera adjustments are saved to the sandbox profile")
    check(is_equal_approx(game.camera.environment.fog_density, .99), "Haze density updates the live environment")
    game.set_camera_adjustment("fog", 0.)
    check(not game.camera.environment.fog_enabled, "Zero haze removes depth fog")
    game.set_camera_adjustment("fog", 1.)
    var title := settings.find_child("WorldTitle", true, false) as LineEdit
    if title:
        await _reveal(title)
        title.grab_focus()
        title.text = "Studio"
        title.caret_column = title.text.length()
        _key(KEY_2, true)
        _key(KEY_2, false)
        await keyboard(KEY_ENTER)
        check(game.world_title == "Studio2" and root.title == "Studio2" and not game.panel,
            "The world title accepts digits without launching a shortcut and updates the window")
        game.set_world_title("")


func _reveal(control: Control) -> void:
    var scroll := control.find_parent("SandboxSettings") as ScrollContainer
    if scroll: scroll.ensure_control_visible(control)
    await process_frame


func _window_layout_options() -> void:
    var picker := game.find_child("WindowLayout", true, false) as OptionButton
    var desk = game.desktop
    check(picker and picker.item_count == 4 and picker.accessibility_name == L10n.text("Window layout"),
        "Settings offers all four window layouts")
    if not picker: return
    await _reveal(picker)
    await click(picker)
    await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    var preferences := ConfigFile.new()
    var code := preferences.load(game._interface_path)
    var layouts: Dictionary = preferences.get_value("windows", "layouts", {})
    check(desk.layout_mode == "dwindle" and code == OK and layouts.get(1) == "dwindle",
        "Selecting Hyprland applies and saves the layout for this workspace")
    desk.go(2)
    check(desk.layout_mode == "floating" and picker.selected == 0, "Another workspace keeps its own window layout")
    desk.go(1)
    check(desk.layout_mode == "dwindle" and picker.selected == 1, "Returning restores the workspace's selected layout")
    desk.set_layout_mode("floating")


func _labels(parent: Node) -> Array:
    var result := []
    for label: Label in parent.find_children("*", "Label", true, false):
        if label.is_visible_in_tree(): result.append(label.text)
    return result


func _calendar() -> void:
    # Drive the HUD's own time source. The machine clock is never changed.
    var last := Time.get_unix_time_from_datetime_string("2028-02-29T23:59:00")
    var now := Time.get_datetime_dict_from_unix_time(last)
    game.hud.clock_source = func(): return now
    game.hud.refresh_clock()
    var clock := game.hud.get_node("Clock") as Button
    await click(clock)
    var labels := _labels(game)
    check(game.panel == "clock" and clock.text == "23:59" and clock.text in labels
        and "29" in labels and "30" not in labels,
        "Clock shows the leap day and current time")
    now.merge(Time.get_datetime_dict_from_unix_time(last + 60), true)
    game.hud.refresh_clock()
    await process_frame
    await process_frame
    labels = _labels(game)
    check(game.panel == "clock" and clock.text == "00:00" and clock.text in labels and "31" in labels,
        "The open calendar advances to March at midnight")
    var april := Time.get_unix_time_from_datetime_string("2028-04-01T00:00:00")
    now.merge(Time.get_datetime_dict_from_unix_time(april), true)
    game.hud.refresh_clock()
    await process_frame
    labels = _labels(game)
    check(game.panel == "clock" and L10n.date_label(now) in labels and "30" in labels and "31" not in labels,
        "The calendar refreshes from March 1 to April 1 even when the clock text stays unchanged")
    await keyboard(KEY_ESCAPE)
    check(not game.panel, "Escape dismisses Clock")
    game.hud.clock_source = Callable()
    game.hud.refresh_clock()


func _tool_layout(controls: Control) -> void:
    var desk = game.desktop
    await keyboard(KEY_1)
    if not await _tap(game, "Navigation"): return
    var navigation = desk.frame("navigation")
    check(navigation and navigation.visible and controls.visible, "Both tools open in floating windows")
    if not navigation: return
    _check_placement(navigation, controls)
    await _resize_virtual_output(_check_placement.bind(navigation, controls))
    await click(game.hud.get_node("Windows"))
    await process_frame
    await _window_rows()
    if game.panel: await keyboard(KEY_ESCAPE)


func _resize_virtual_output(verify: Callable) -> void:
    # Only resize the virtual output. Rendered runs use their requested size.
    if DisplayServer.get_name() != "headless": return
    for size in [Vector2i(1920, 1080), root.size]:
        root.size = size
        await process_frame
        await process_frame
        verify.call()


func _check_placement(navigation: Control, controls: Control) -> void:
    var room: Rect2 = game.desktop.room()
    var left := navigation.get_global_rect()
    var right := controls.get_global_rect()
    var focus: Vector2 = game.camera.unproject_position(game.navigation.focus_point)
    check(room.encloses(left) and room.encloses(right) and room.has_point(focus)
        and left.end.x < focus.x and right.position.x > focus.x,
        "Navigation and Controls keep the center of the field clear at " + str(root.size))


func _row_action(tool: String, title: String) -> Button:
    for entry: Button in game.find_children(tool, "Button", true, false):
        if not entry.is_visible_in_tree(): continue
        for child in entry.get_parent().get_children():
            if child is Button and child.accessibility_name == title: return child
    return null


func _window_rows() -> void:
    var desk = game.desktop
    var minimize := _row_action("Navigation", L10n.text("Minimize"))
    var other := _row_action("Controls", L10n.text("Minimize"))
    check(game.panel == "windows" and minimize and other
        and is_equal_approx(minimize.global_position.x, other.global_position.x),
        "Minimize buttons align in the Windows list")
    if not minimize: return
    await click(minimize)
    await process_frame
    check(desk.frame("navigation").minimized and desk.frame("controls").visible
        and not _row_action("Navigation", L10n.text("Minimize")),
        "Minimize hides only the requested window and replaces its row")
    var close := _row_action("Navigation", L10n.text("Close"))
    var second := _row_action("Controls", L10n.text("Close"))
    check(close and second and is_equal_approx(close.global_position.x, second.global_position.x),
        "The close column stays aligned across minimized and visible windows")
    if not close: return
    await click(close)
    await process_frame
    second = _row_action("Controls", L10n.text("Close"))
    check(not desk.frame("navigation") and second and desk.windows().size() == 1,
        "The Windows list closes the minimized tool")
    if second: await click(second)
    check(desk.windows().is_empty(), "The same list closes the remaining visible tool")


func _tab(id: String) -> Button:
    for child in game.hud.get_children():
        if child is Button and child.is_visible_in_tree() and child.get_meta("window_id", "") == id:
            return child
    return null


func _camera() -> void:
    var nav = game.navigation
    var yaw: float = nav.yaw
    await keyboard(KEY_Q)
    var left: float = nav.yaw
    check(is_equal_approx(absf(angle_difference(yaw, left)), PI / 4.), "Q rotates the view by 45 degrees")
    await keyboard(KEY_R)
    check(is_zero_approx(angle_difference(nav.yaw, yaw)), "R reverses the turn")
    await keyboard(KEY_HOME)
    var pointer := root.get_visible_rect().size * Vector2(.15, .43)
    var ground: Variant = nav.ground_at(pointer)
    await hit(pointer, MOUSE_BUTTON_WHEEL_UP)
    check(nav.zoom > 1. and ground is Vector3 and game.camera.unproject_position(ground).distance_to(pointer) < 2.,
        "Scrolling immediately anchors the ground under the pointer")
    var focus: Vector3 = nav.focus_point
    for i in 12: await keyboard(KEY_PLUS)
    check(nav.zoom > 2., "Keyboard zoom can move closer than 200 percent")
    for i in 27: await keyboard(KEY_MINUS)
    check(nav.zoom < .5, "Keyboard zoom can move farther away than 50 percent")
    check(nav.focus_point.is_equal_approx(focus), "The zoom keys preserve the centered ground point")
    await keyboard(KEY_Q)
    await keyboard(KEY_HOME)
    check(nav.focus_point.is_zero_approx() and is_equal_approx(nav.zoom, 1.)
        and is_zero_approx(angle_difference(nav.yaw, yaw)), "Home centers the camera on the origin")
    await _camera_gestures()
    await _camera_modes()


func _camera_gestures() -> void:
    var nav = game.navigation
    var viewport := root.get_visible_rect()
    var start := viewport.size * Vector2(.15, .43)
    var height := viewport.size.y
    var pitch: float = nav.pitch
    var focus: Vector3 = nav.focus_point
    await _drag(start, start + Vector2(.12, .1) * height, 0., MOUSE_BUTTON_RIGHT)
    var heading := absf(angle_difference(Navigation.TURN, nav.yaw))
    check(heading > .2 and not is_equal_approx(heading, PI / 4.) and nav.pitch < pitch
        and nav.focus_point.is_equal_approx(focus), "Right drag orbits the current camera focus")
    await keyboard(KEY_HOME)
    await _motion(start)
    await _mouse(start, MOUSE_BUTTON_RIGHT, true)
    var turn := 0.
    var point := start
    for i in range(1, 7):
        var next := start + Vector2.RIGHT * height * (float(i) / 6.)
        var before: float = nav.yaw
        await _motion(next, next - point, MOUSE_BUTTON_MASK_RIGHT)
        turn += angle_difference(before, nav.yaw)
        point = next
    await _mouse(point, MOUSE_BUTTON_RIGHT, false)
    check(absf(turn) > TAU * .95 and is_equal_approx(nav.yaw, Navigation.TURN),
        "A single right drag goes all the way around with no stop at the heading boundary")
    var first: Vector3 = nav.focus_point
    var grab: Variant = nav.ground_at(start)
    var end := start + Vector2(.18, .08) * height
    await _drag(start, end, 0., MOUSE_BUTTON_MIDDLE)
    check(nav.focus_point.distance_to(first) > .2 and grab is Vector3
        and game.camera.unproject_position(grab).distance_to(end) < 2.,
        "Middle drag pans independently and keeps the grabbed ground under the pointer")
    await hit(end, MOUSE_BUTTON_WHEEL_UP)
    check(nav.zoom > 1. and grab is Vector3 and game.camera.unproject_position(grab).distance_to(end) < 2.,
        "The wheel keeps the ground under the pointer fixed")
    var zoom: float = nav.zoom
    var pinch := InputEventMagnifyGesture.new()
    pinch.position = end
    pinch.factor = 1.1
    root.push_input(pinch, true)
    await process_frame
    check(nav.zoom > zoom and grab is Vector3 and game.camera.unproject_position(grab).distance_to(end) < 2.,
        "A trackpad pinch keeps the ground anchor at the pointer")
    var panned: Vector3 = nav.focus_point
    await keyboard(KEY_Q)
    check(nav.focus_point.is_equal_approx(panned), "The orbit shortcut uses the panned focus")
    await keyboard(KEY_HOME)
    check(nav.focus_point.is_zero_approx() and is_equal_approx(nav.yaw, Navigation.TURN) and is_equal_approx(nav.pitch, pitch)
        and is_equal_approx(nav.zoom, 1.), "Home resets the origin, heading, tilt and zoom")
    await _drag(start, end, 0., MOUSE_BUTTON_RIGHT, true)
    check(nav.focus_point.length() > .2 and is_equal_approx(nav.yaw, Navigation.TURN), "Shift plus right drag pans the view")
    await keyboard(KEY_HOME)
    check(nav.focus_point.is_zero_approx(), "Home returns a panned view to the origin")
    await keyboard(KEY_1)
    check(game.panel == "apps", "Open Apps before testing modal input ownership")
    await _drag(start, end, 0., MOUSE_BUTTON_RIGHT)
    await hit(end, MOUSE_BUTTON_WHEEL_UP)
    check(is_equal_approx(nav.yaw, Navigation.TURN) and is_equal_approx(nav.zoom, 1.) and nav.focus_point.is_zero_approx(),
        "An open menu shields the camera from drags and scrolling")
    await keyboard(KEY_ESCAPE)


func _camera_modes() -> void:
    var nav = game.navigation
    var camera: Camera3D = game.camera
    var viewport := root.get_visible_rect().size
    var center := viewport * .5
    var start := viewport * Vector2(.15, .43)
    var end := start + Vector2(.18, .08) * viewport.y
    await keyboard(KEY_P)
    check(nav.mode == Navigation.Mode.PERSPECTIVE and camera.projection == Camera3D.PROJECTION_PERSPECTIVE,
        "P switches the sandbox camera to Perspective")
    var anchor: Variant = nav.ground_at(start)
    await hit(start, MOUSE_BUTTON_WHEEL_UP)
    check(anchor is Vector3 and camera.unproject_position(anchor).distance_to(start) < 2.,
        "Perspective zoom anchors the pointer before the first pan")
    await _drag(start, end, 0., MOUSE_BUTTON_MIDDLE)
    await hit(end, MOUSE_BUTTON_WHEEL_UP)
    check(anchor is Vector3 and camera.unproject_position(anchor).distance_to(end) < 2.,
        "Perspective pan and pointer zoom retain the grabbed ground")
    await keyboard(KEY_HOME)
    check(nav.mode == Navigation.Mode.PERSPECTIVE and nav.focus_point.is_zero_approx()
        and is_equal_approx(nav.zoom, 1.) and camera.unproject_position(Vector3.ZERO).distance_to(center) < 2.,
        "Home centers the origin and retains Perspective")

    await _motion(start)
    await _mouse(start, MOUSE_BUTTON_RIGHT, true)
    var point := start
    for i in range(1, 9):
        var next := start + Vector2.DOWN * viewport.y * (float(i) / 4.)
        await _motion(next, next - point, MOUSE_BUTTON_MASK_RIGHT)
        point = next
    await _mouse(point, MOUSE_BUTTON_RIGHT, false)
    check(is_equal_approx(nav.pitch, Navigation.STEEPEST_PITCH) and camera.global_position.y > 0.,
        "Orbit stops at the top-down view")
    nav.drag_view(Vector2.UP * viewport.y * 5.)
    check(is_equal_approx(nav.pitch, Navigation.SHALLOWEST_PITCH) and camera.global_position.y > 0.
        and nav.ground_at(center) is Vector3, "A shallow orbit stays above the floor")
    nav.pan(Vector2.ONE * 1000000., center)
    check(nav.focus_point.is_equal_approx(Navigation.clamp_ground(nav.focus_point))
        and nav.focus_point.length() >= Navigation.FLOOR_LIMIT.y, "Camera panning stops at the world perimeter")
    await keyboard(KEY_HOME)
    nav.pinch(.001, center)
    await process_frame
    var grass: MultiMesh = game._field._grass
    check(nav.zoom == Navigation.MIN_ZOOM and (not grass or grass.visible_instance_count <= 256)
        and camera.global_transform.is_finite(), "Wide zoom keeps the camera finite and grass workload bounded")
    nav.pinch(10000., center)
    check(nav.zoom == Navigation.MAX_ZOOM and camera.near > 0. and camera.far > camera.near,
        "Close zoom keeps valid clipping distances")

    await keyboard(KEY_P)
    check(nav.mode == Navigation.Mode.ISOMETRIC and camera.projection == Camera3D.PROJECTION_ORTHOGONAL,
        "P switches back to orthographic projection")
    await keyboard(KEY_HOME)
    await _camera_picker()


func _camera_picker() -> void:
    game.desktop.launch("settings")
    await process_frame
    var window = game.desktop.frame("settings")
    var picker := window.find_child("CameraProjection", true, false) as OptionButton if window else null
    check(picker and _target(picker) and picker.accessibility_name == L10n.text("Camera projection"),
        "Settings exposes an accessible projection picker")
    if not picker: return
    await _reveal(picker)
    var menu := picker.get_popup()
    await click(picker)
    check(menu.visible and menu.item_count == 2, "The projection picker opens both camera choices")
    if menu.visible:
        await keyboard(KEY_DOWN)
        await keyboard(KEY_ENTER)
        check(not menu.visible and game.navigation.mode == Navigation.Mode.PERSPECTIVE,
            "The keyboard can select Perspective in Settings")
        if menu.visible: menu.hide()
        await click(picker)
        await keyboard(KEY_UP)
        await keyboard(KEY_ENTER)
        check(not menu.visible and game.navigation.mode == Navigation.Mode.ISOMETRIC
            and is_equal_approx(game.navigation.yaw, PI / 4.)
            and is_equal_approx(game.navigation.pitch, Navigation.ISOMETRIC_PITCH),
            "Choosing Isometric restores its 45-degree heading and equal axes")
        if menu.visible: menu.hide()
    await _tap(window, "Close")
    await keyboard(KEY_HOME)


func _builder() -> void:
    var tray := game.find_child("BuilderTray", true, false) as Control
    var pick := game.find_child("BuilderPick_desk", true, false) as Button
    var rotate := game.find_child("BuilderRotate", true, false) as Button
    var done := game.find_child("BuilderDone", true, false) as Button
    var objects := game.get_node_or_null("BuilderObjects") as Node3D
    check(tray and pick and rotate and done and objects, "The native scene contains the Builder palette and its world")
    if not (tray and pick and rotate and done and objects): return
    var original_style: String = game.ground_style
    var dock_inset: float = game.hud.bottom_inset()
    game.select_ground("grass")
    var field = game._field
    var grass: ShaderMaterial = field.ground_material
    await click(game.hud.target("apps"))
    if await _tap(game, "Builder"):
        await create_timer(.25).timeout
        var bounds := tray.get_global_rect()
        check(game.builder.active and not game.panel and field.ground_material != grass
            and field.ground_material.shader.resource_path.ends_with("/builder_floor.gdshader")
            and game.ground_style == "grass" and not field._blades.visible,
            "Apps opens Builder's wireframe floor and hides the grass")
        check(root.get_visible_rect().encloses(bounds) and _target(pick) and _target(game.hud.target("system"))
            and game.desktop.room().end.y <= bounds.position.y and not game.hud.target("apps").visible,
            "The Builder palette replaces the dock, reserves space and leaves the status bar reachable")
        await click(done)
    await keyboard(KEY_B)
    check(game.builder.active and tray.is_visible_in_tree(), "B opens Builder from the field")
    if game.builder.active:
        await _builder_place(objects, tray, pick, rotate)
        await click(done)
    await create_timer(.25).timeout
    var preferences := ConfigFile.new()
    check(not game.builder.active and not tray.is_visible_in_tree() and game.hud.target("apps").visible
        and is_equal_approx(game.hud.bottom_inset(), dock_inset) and field.ground_material == grass
        and field._blades.visible and preferences.load(game._interface_path) == OK
        and preferences.get_value("ground", "style", "") == "grass",
        "Done restores the dock and the selected grass material and keeps the ground preference")
    game.set_builder_active(false)
    game.select_ground(original_style)
    await keyboard(KEY_HOME)


func _builder_place(objects: Node3D, tray: Control, pick: Button, rotate: Button) -> void:
    var controller = game.builder
    var camera: Camera3D = game.camera
    var nav: Navigation = game.navigation
    var path: String = game._interface_path.get_base_dir().path_join("builder.cfg")
    await keyboard(KEY_TAB)
    check(pick.has_focus(), "Tab focuses the first Builder item")
    await keyboard(KEY_ENTER)
    var point := camera.unproject_position(Vector3(-1.12, 0., -.38))
    await _motion(point)
    await process_frame
    var ghost := objects.get_node_or_null("BuilderPreview") as Node3D
    check(controller.placing and pick.button_pressed and ghost and ghost.visible
        and ghost.position.is_equal_approx(Vector3(-1., 0., -.5)) and not FileAccess.file_exists(path),
        "Keyboard selection previews a snapped workbench without saving")
    if not ghost: return
    await _motion(tray.get_global_rect().get_center())
    await process_frame
    check(not ghost.visible and controller.placing, "The ghost hides over the palette without placing a piece")
    await keyboard(KEY_R)
    check(is_equal_approx(ghost.rotation.y, PI / 2.), "R rotates the ghost a quarter turn")
    await keyboard(KEY_R, false, true)
    check(is_equal_approx(ghost.rotation.y, deg_to_rad(105.))
        and is_equal_approx(nav.yaw, Navigation.TURN), "Shift+R applies a fine turn without orbiting the camera")
    var pose := ghost.transform
    await hit(point)
    var piece := objects.get_child(0) as Node3D if objects.get_child_count() == 1 else null
    check(piece and piece != ghost and not controller.placing and piece.transform.is_equal_approx(pose),
        "Clicking the field replaces the ghost with one committed piece at its preview pose")
    if not piece: return
    await _builder_move(piece, rotate, path)
    var saved_hash := FileAccess.get_sha256(path)
    await click(pick)
    nav.pinch(.1, root.get_visible_rect().get_center())
    await _motion(camera.unproject_position(Vector3(Navigation.FLOOR_LIMIT.x + 1., 0., 0.)))
    await process_frame
    ghost = objects.get_node_or_null("BuilderPreview") as Node3D
    check(ghost and ghost.visible and is_equal_approx(ghost.position.x + 1.26, Navigation.FLOOR_LIMIT.x),
        "The placement preview keeps the whole workbench inside the world perimeter")
    await keyboard(KEY_ESCAPE)
    check(controller.active and not controller.placing and objects.get_child_count() == 1
        and FileAccess.get_sha256(path) == saved_hash, "Escape discards the ghost and leaves the saved piece intact")


func _builder_move(piece: Node3D, rotate: Button, path: String) -> void:
    var camera: Camera3D = game.camera
    await keyboard(KEY_ESCAPE)
    var from := camera.unproject_position(piece.position + Vector3.UP * .6)
    await hit(from)
    check(game.builder.selected_id == "desk", "A field click selects the placed workbench")
    var ground: Variant = game.navigation.ground_at(from, false)
    if not ground is Vector3: return
    var offset := Vector3(1., 0., -.75)
    var target := camera.unproject_position(ground + offset)
    var initial := piece.position
    await _drag(from, target)
    check(piece.position.is_equal_approx(initial + offset) and not game.builder.dragging,
        "A field drag moves and commits the selected workbench")
    var yaw := piece.rotation.y
    await click(rotate)
    var saved := ConfigFile.new()
    var records: Array = saved.get_value("builder", "objects", []) if saved.load(path) == OK else []
    var record: Dictionary = records[0] if records.size() == 1 else {}
    check(is_equal_approx(angle_difference(yaw, piece.rotation.y), PI / 2.)
        and record.get("kind") == "desk" and record.get("position") == piece.position
        and is_equal_approx(record.get("yaw", INF), piece.rotation.y),
        "Rotate saves the workbench kind, dragged position and new orientation")
    var committed := piece.transform
    var saved_hash := FileAccess.get_sha256(path)
    from = camera.unproject_position(piece.position + Vector3.UP * .6)
    await _motion(from)
    await _mouse(from, MOUSE_BUTTON_LEFT, true)
    await _motion(from + Vector2(60., 0.), Vector2(60., 0.), MOUSE_BUTTON_MASK_LEFT)
    check(game.builder.dragging and not piece.transform.is_equal_approx(committed),
        "The in-progress drag previews a new pose")
    await keyboard(KEY_ESCAPE)
    await _mouse(from + Vector2(60., 0.), MOUSE_BUTTON_LEFT, false)
    check(not game.builder.dragging and piece.transform.is_equal_approx(committed)
        and FileAccess.get_sha256(path) == saved_hash, "Escape rolls back a drag without touching the save")


func _client_pointer() -> void:
    var desk = game.desktop
    var original = desk.host
    var host := ClientHost.new()
    desk.host = host
    var surface := Surface.new()
    surface.setup(host, 0)
    desk.attach(0, "sample", "Mousepad", surface, desk.workspace, true)
    var texture := GradientTexture2D.new()
    texture.gradient = Gradient.new()
    texture.width = 480
    texture.height = 270
    surface.update_client(host.feeds.info(0), texture)
    await process_frame
    var point := surface.global_position + surface.display.get_center()
    var nav = game.navigation
    await _drag(point, point + Vector2(55., 12.), 0., MOUSE_BUTTON_RIGHT)
    await _drag(point, point + Vector2(55., -12.), 0., MOUSE_BUTTON_MIDDLE)
    await hit(point, MOUSE_BUTTON_WHEEL_UP)
    check(host.buttons == [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_WHEEL_UP] and host.motion > 0
        and nav.focus_point.is_zero_approx() and is_equal_approx(nav.yaw, Navigation.TURN) and is_equal_approx(nav.zoom, 1.),
        "The hosted Wayland surface receives camera buttons and scroll instead of moving the sandbox camera")
    var before := host.releases.size()
    var start := Vector2(desk.room().position.x + 6., point.y)
    await _drag(start, point, 0., MOUSE_BUTTON_RIGHT)
    check(host.buttons.size() == 3 and host.releases.size() == before and not is_equal_approx(nav.yaw, Navigation.TURN),
        "A camera drag that ends over an app does not send the app a stray release")
    desk.detach("app0")
    desk.host = original
    host.free()
    await keyboard(KEY_HOME)
    await process_frame


func _dock_and_launcher() -> void:
    var desk = game.desktop
    var original = desk.host
    var motion: bool = game.reduced_motion
    var host := ClientHost.new()
    desk.host = host
    game.reduced_motion = false
    var body := Surface.new()
    body.setup(host, 0)
    desk.attach(0, "firefox", "Sandbox app", body, desk.workspace, true)
    var dock: Button = game.hud.target("apps")
    var previous_y: float = roundf(game.hud._dock_top)
    check(game.auto_hide_dock and game.hud.bottom_inset() == 0 and dock.visible,
        "Native application focus frees the work area before the dock finishes sliding out")
    await create_timer(.3).timeout
    check(not dock.visible and dock.position.y > previous_y and game.hud.target("clock").visible,
        "The dock slides below the viewport while the status bar stays visible")
    for down in [true, false]:
        var event := InputEventKey.new()
        event.pressed = down
        event.ctrl_pressed = down
        event.alt_pressed = down
        event.keycode = KEY_A
        event.physical_keycode = KEY_A
        root.push_input(event, true)
        await process_frame
    check(game.panel == "apps" and not desk.focused(), "Ctrl + Alt + A opens Apps while the native client has focus")
    await create_timer(.3).timeout
    check(dock.visible and is_equal_approx(dock.position.y, previous_y) and game.hud.bottom_inset() > 0,
        "Returning to the field animates the dock back from below")
    await keyboard(KEY_ESCAPE)
    game.reduced_motion = true
    desk.focus("app0")
    check(not dock.visible, "Reduce motion hides the dock immediately")
    await keyboard(KEY_SPACE, false, false, true)
    check(game.panel == "apps" and dock.visible, "Super + Space opens Apps without forwarding the chord")
    await keyboard(KEY_ESCAPE)
    await click(game.hud.target("system"))
    await _tap(game, "Settings")
    var toggle := game.find_child("AutoHideDock", true, false) as Button
    if toggle:
        await _reveal(toggle)
        await click(toggle)
        check(not game.auto_hide_dock, "Settings can disable dock auto-hide")
        var preferences := ConfigFile.new()
        check(preferences.load(game._interface_path) == OK and not preferences.get_value("dock", "auto_hide", true),
            "The dock preference is stored in this sandbox profile")
        game.close_panel()
        desk.focus("app0")
        check(dock.visible and game.hud.bottom_inset() > 0, "The always-visible dock stays when Firefox resumes")
        game.toggle_dock()
    else: check(false, "Settings exposes Auto-hide dock")
    desk.close_window("settings")
    desk.detach("app0")
    desk.host = original
    host.free()
    game.reduced_motion = motion
    await process_frame


func _dock_pins() -> void:
    var desk = game.desktop
    var original = desk.host
    var host := ClientHost.new()
    host.choices = [{"kind":"firefox", "title":"Firefox"}]
    desk.host = host
    desk.changed.emit()
    await click(game.hud.get_node("System"))
    await _tap(game, "Settings")
    if await _tap(game, "DockSettings"):
        check(game.panel == "dock_settings", "Settings opens the dedicated Dock settings menu")
        if await _tap(game, "Pin-firefox"):
            var pins := ConfigFile.new()
            var loaded := pins.load(game._interface_path.get_base_dir().path_join("dock-pins.cfg"))
            check(loaded == OK and pins.get_value("dock", "apps", PackedStringArray()) == PackedStringArray(["firefox"]),
                "Pinning an available Linux app saves its catalog ID separately from System preferences")
        game.close_panel()
        desk.close_window("settings")
        var pin := game.find_child("DockApp_firefox", true, false) as Button
        check(pin and _target(pin) and pin.accessibility_name == "Firefox", "A newly pinned app is reachable from the dock")
        if pin:
            var surface := Surface.new()
            surface.setup(host, 0)
            desk.attach(0, "firefox", "Firefox", surface, desk.workspace, false)
            desk.minimize("app0")
            await click(pin)
            var window = desk.frame("app0")
            check(window and window.visible and desk.active == "app0",
                "The pinned icon brings the existing Linux app back into focus")
            desk.detach("app0")
        game.dock_pins.set_pinned("firefox", false)
    game.close_panel()
    desk.close_window("settings")
    desk.host = original
    desk.changed.emit()
    host.free()
    await process_frame


func _youtube_device() -> void:
    var desk = game.desktop
    var original = desk.host
    var motion: bool = game.reduced_motion
    var host := ClientHost.new()
    desk.host = host
    var surface := Surface.new()
    surface.setup(host, 0)
    desk.attach(0, "firefox", "Sample browser", surface, desk.workspace, true)
    var texture := GradientTexture2D.new()
    texture.gradient = Gradient.new()
    texture.width = 480
    texture.height = 270
    host.feeds.images[0] = texture
    surface.update_client(host.feeds.info(0), texture)
    var controller = game.devices
    var drum := controller.get_node("Hologram") as Node3D
    var original_stage: Transform3D = drum.transform
    check(drum.visible and not game.band_stage.visible and not (drum.get_node("LightVolume") as Node3D).visible,
        "The physical stage stands in the world before playback with the hologram dark")
    host.feeds.clients[0].merge({"frames":1, "mapped":true, "title":"Sample browser"})
    controller.present_site(0, "youtube")
    await process_frame
    var prop = controller.get_node_or_null("YouTubeDevice0")
    var window = desk.frame("app0")
    check(prop and window and window.in_world and not window.visible and not desk.focused(),
        "YouTube stows the browser frame and places its projector without suspending the client")
    if prop and window:
        var screen := prop.get_node("Screen/LiveBrowser") as MeshInstance3D
        var return_button := window.get_node("TitleBar/ShowOnDevice") as Button
        var start: Vector3 = prop.position
        game.reduced_motion = false
        await _device_expansion(window, surface, screen, host)
        check(prop.position.is_equal_approx(start), "A click with five pixels of motion keeps the device in place")
        await click(return_button)
        check(not window.visible and window.in_world, "Show on device returns the client to the meadow")

        game.reduced_motion = true
        var handle: Vector2 = game.camera.unproject_position(prop.to_global(Projector.EMITTER_CENTER))
        await _motion(handle)
        await _mouse(handle, MOUSE_BUTTON_LEFT, true)
        _send_mouse(handle, MOUSE_BUTTON_LEFT, false)
        check(window.visible and not window.in_world and not window.is_expanding()
            and window.scale.is_equal_approx(Vector2.ONE) and host.buttons.is_empty() and host.releases.is_empty(),
            "A click on the casing opens the browser immediately with Reduce motion enabled")
        await click(return_button)

        var center: Vector2 = game.camera.unproject_position(screen.global_position)
        await _motion(center)
        await _mouse(center, MOUSE_BUTTON_LEFT, true)
        await _motion(center + Vector2(7., 0.), Vector2(7., 0.), MOUSE_BUTTON_MASK_LEFT)
        await _motion(center, Vector2(-7., 0.), MOUSE_BUTTON_MASK_LEFT)
        await _mouse(center, MOUSE_BUTTON_LEFT, false)
        check(window.in_world and not window.visible and prop.position.is_equal_approx(start),
            "Dragging seven pixels and returning to the press point keeps the browser on the device")
        await _drag(center, center + Vector2(-65., -32.))
        check(prop.position.distance_to(start) > .45 and window.in_world,
            "Dragging the projection repositions the device without opening the browser")
        var turn: float = prop.rotation.y
        var placed: Vector3 = prop.position
        handle = game.camera.unproject_position(prop.to_global(Projector.EMITTER_CENTER))
        await _drag(handle, handle + Vector2(80., 0.), 0., MOUSE_BUTTON_LEFT, true)
        check(prop.position.is_equal_approx(placed) and absf(angle_difference(turn, prop.rotation.y)) > .3
            and window.in_world and host.buttons.is_empty() and host.releases.is_empty(),
            "Shift-drag rotates the casing in place without delivering a browser click")
        var toolbar := game.hud.get_node("BrowserDeviceControls") as Control
        var move := toolbar.find_child("MoveDevice", true, false) as Button
        var rotate := toolbar.find_child("RotateDevice", true, false) as Button
        var browser := toolbar.find_child("OpenBrowser", true, false) as Button
        check(toolbar.visible and [move, rotate, browser].all(_target), "Device actions are visible and reachable")
        await click(move)
        await keyboard(KEY_RIGHT)
        check(prop.position.distance_to(placed) > .25, "Arrow keys move the device during keyboard placement")
        await keyboard(KEY_ESCAPE)
        check(prop.position.is_equal_approx(placed), "Escape restores the original pose")
        await click(browser)
        check(window.visible and not window.in_world, "Browser opens the original live client in its floating frame")
        await click(return_button)
        controller.present_site(0, "")
        await process_frame
        check(window.visible and not controller.has_node("YouTubeDevice0"), "Leaving YouTube restores the browser")
        controller.present_site(0, "youtube")
        await process_frame
        var restored = controller.get_node_or_null("YouTubeDevice0")
        check(restored and restored.position.is_equal_approx(placed), "Returning to YouTube reuses its position")
        var band = game.band_stage
        var crop := Rect2(.125, .25, .75, .5)
        band.observe(0, {"state":"playing", "position":9.}, crop)
        await process_frame
        var band_position: Vector3 = band.global_position
        var video := band.video_plane() as MeshInstance3D
        check(video and video.is_visible_in_tree() and host.projected_video_slot == 0
            and (video.material_override as ShaderMaterial).get_shader_parameter("frame") == texture
            and (video.material_override as ShaderMaterial).get_shader_parameter("crop") == Vector4(.125, .25, .75, .5),
            "The holographic video takes its crop directly from the same live browser texture")
        check(band._band._singer.mouth.scale.y > .2 and drum.transform.is_equal_approx(original_stage),
            "The singer performs without a cue sheet and the base does not lift")
        var mount := drum.get_node("BandMount") as Marker3D
        check(band.visible and mount and band_position.is_equal_approx(mount.global_position)
            and drum != restored and not drum.has_node("Screen") and not restored.has_node("BandMount"),
            "Playback projects the band on an independent circular stage")
        band.observe(0, {"state":"paused", "position":9.}, crop)
        check(game.band_cues.set_cue("vocals", 8., true) == OK
            and game.band_cues.set_cue("vocals", 10., false) == OK
            and game.band_cues.activity_at(band.cue_position()).get("vocals", false),
            "A singer cue follows the Firefox playhead")
        await process_frame
        check(band.visible and band.global_position.is_equal_approx(band_position) and band.video_plane()
            and is_equal_approx(band._band._singer.mouth.scale.y, .1),
            "Pausing holds the projection and leaves the band waiting in place")
        host.feeds.clients[0].title = "Another tab"
        await process_frame
        check(not band.video_plane() and host.projected_video_slot == -1 and band.visible,
            "Changing the tab hides its video crop while the band remains on stage")
        host.feeds.clients[0].title = "Sample browser"
        var pad_point: Vector2 = game.camera.unproject_position(mount.global_position)
        await _drag(pad_point, pad_point + Vector2(40., -14.))
        await process_frame
        check(band.global_position.distance_to(band_position) > .1 and restored.position.is_equal_approx(placed)
            and band.global_position.is_equal_approx(mount.global_position),
            "Dragging a paused stage moves the band and leaves the live screen in place")
        var stage_bearing := drum.rotation.y
        pad_point = game.camera.unproject_position(mount.global_position)
        await _drag(pad_point, pad_point + Vector2(80., 0.), 0., MOUSE_BUTTON_LEFT, true)
        await process_frame
        check(absf(angle_difference(stage_bearing, drum.rotation.y)) > .3
            and band.global_basis.orthonormalized().is_equal_approx(mount.global_basis.orthonormalized()),
            "The four projected rigs rotate with the stage")
        desk.minimize("app0")
        await process_frame
        check(band.visible and drum.visible and not restored.visible,
            "The stage remains visible when the browser is minimized")
        desk.focus("app0")
        desk.show_in_world("app0")
        band.observe(0, {"state":"playing", "position":12.})
        await process_frame
        check(not game.band_cues.activity_at(band.cue_position()).get("vocals", true)
            and is_equal_approx(band._band._singer.mouth.scale.y, .1),
            "Seeking to a vocal rest closes the singer's mouth")
        band.observe(0, {"state":"playing", "position":10.4})
        band.observe(0, {"state":"playing", "position":9.7})
        check(game.band_cues.activity_at(band.cue_position()).get("vocals", false),
            "A short seek across a cue boundary updates the live animation immediately")
        band.observe(0, {"state":"stopped"})
        await process_frame
        var saved := ConfigFile.new()
        check(not band.visible and drum.visible and not band.video_plane()
            and not (drum.get_node("LightVolume") as Node3D).visible
            and saved.load(game._interface_path) == OK and saved.get_value("stage", "pose", Transform3D()) == drum.transform,
            "Playback ends with the hologram off and the physical stage saved at its edited pose")
        var dragged_pose: Transform3D = drum.transform
        var stage_device = controller._devices[controller.STAGE]
        drum.position = Vector3(100., 0., 100.)
        controller._clamp_device(stage_device)
        check(drum.position.x + 2. * controller.STAGE_SCALE <= Navigation.FLOOR_LIMIT.x
            and drum.position.z + 2. * controller.STAGE_SCALE <= Navigation.FLOOR_LIMIT.y,
            "Device placement keeps the whole stage footprint inside the perimeter")
        drum.transform = dragged_pose

        controller.present_site(0, "gmail")
        await process_frame
        var mail = controller.get_node_or_null("GmailDevice0")
        check(mail and window.in_world and not window.visible and not controller.has_node("YouTubeDevice0"),
            "Gmail swaps the projector for its mailbox and keeps the same Firefox window")
        if mail: mail.position += Vector3(1.6, 0., .4)
        var mailbox_position: Vector3 = mail.position if mail else Vector3.INF
        controller.present_site(0, "youtube")
        await process_frame
        restored = controller.get_node_or_null("YouTubeDevice0")
        check(restored and restored.position.is_equal_approx(placed), "YouTube keeps its own pose after visiting Gmail")
        controller.present_site(0, "gmail")
        await process_frame
        mail = controller.get_node_or_null("GmailDevice0")
        check(mail and mail.position.is_equal_approx(mailbox_position), "Gmail keeps a separate pose for the same browser")
        controller.present_site(0, "")
    game.reduced_motion = motion
    desk.detach("app0")
    desk.host = original
    host.free()
    await process_frame


func _device_expansion(window, surface: Surface, screen: MeshInstance3D, host: ClientHost) -> void:
    var camera: Camera3D = game.camera
    var center := camera.unproject_position(screen.global_position)
    var half := (screen.mesh as QuadMesh).size * .5
    var projected := Rect2(center, Vector2.ZERO)
    for x: float in [-half.x, half.x]:
        for y: float in [-half.y, half.y]:
            projected = projected.expand(camera.unproject_position(screen.to_global(Vector3(x, y, 0.))))
    projected = projected.intersection(game.desktop.room())
    var resting: Rect2 = window.get_rect()
    var client_size := surface.size
    var layouts: Array[Vector2] = []
    var resized := func(): layouts.append(window.size)
    window.resized.connect(resized)
    surface.resized.connect(resized)

    await _motion(center)
    await _mouse(center, MOUSE_BUTTON_LEFT, true)
    var shift := Vector2(5., 0.)
    await _motion(center + shift, shift, MOUSE_BUTTON_MASK_LEFT)
    check(window.in_world and not window.visible and not window.is_expanding()
        and host.buttons.is_empty() and host.releases.is_empty(),
        "Pressing the screen with slight motion leaves the browser on the device until release")
    _send_mouse(center + shift, MOUSE_BUTTON_LEFT, false)
    check(window.visible and not window.in_world and game.desktop.frame("app0") == window
        and surface.get_parent() == window.client and game.desktop.focused() and host.feeds.active == 0
        and host.buttons.is_empty() and host.releases.is_empty(),
        "Releasing opens the same focused Firefox window without sending the client a click")
    check(window.is_expanding() and window.position.is_equal_approx(projected.position.round())
        and (window.size * window.scale).distance_to(projected.size) < .5,
        "The floating window starts expanding from the projected screen bounds")

    var remaining: float = window.scale.distance_to(Vector2.ONE)
    var grows := remaining > 0.
    var deadline := Time.get_ticks_msec() + 2000
    while window.is_expanding() and Time.get_ticks_msec() < deadline:
        await process_frame
        var next: float = window.scale.distance_to(Vector2.ONE)
        grows = grows and next <= remaining + .001
        remaining = next
    window.resized.disconnect(resized)
    surface.resized.disconnect(resized)
    check(layouts.is_empty() and window.size.is_equal_approx(resting.size) and surface.size.is_equal_approx(client_size),
        "Expansion keeps the logical frame and browser client dimensions fixed")
    check(grows and not window.is_expanding() and window.scale.is_equal_approx(Vector2.ONE)
        and window.get_rect().is_equal_approx(resting),
        "The floating window expands to its normal placement and scale")


func _key(key: Key, down: bool, shift := false, echo := false) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.physical_keycode = key
    event.pressed = down
    event.echo = echo
    event.shift_pressed = shift
    if down and key < 128: event.unicode = key
    root.push_input(event, true)


func _button_mask(button: MouseButton) -> MouseButtonMask:
    match button:
        MOUSE_BUTTON_RIGHT: return MOUSE_BUTTON_MASK_RIGHT
        MOUSE_BUTTON_MIDDLE: return MOUSE_BUTTON_MASK_MIDDLE
        _: return MOUSE_BUTTON_MASK_LEFT


func _motion(at: Vector2, relative := Vector2.ZERO, buttons: MouseButtonMask = 0, shift := false) -> void:
    var event := InputEventMouseMotion.new()
    event.position = at
    event.global_position = at
    event.relative = relative
    event.screen_relative = relative
    event.button_mask = buttons
    event.shift_pressed = shift
    root.push_input(event, true)
    await process_frame


func _mouse(at: Vector2, button: MouseButton, down: bool, shift := false) -> void:
    _send_mouse(at, button, down, shift)
    await process_frame


func _send_mouse(at: Vector2, button: MouseButton, down: bool, shift := false) -> void:
    var event := InputEventMouseButton.new()
    event.position = at
    event.global_position = at
    event.button_index = button
    event.pressed = down
    event.button_mask = _button_mask(button) if down else 0
    event.shift_pressed = shift
    root.push_input(event, true)


func _drag(from: Vector2, to: Vector2, hold := .0, button := MOUSE_BUTTON_LEFT, shift := false) -> void:
    await _motion(from)
    await _mouse(from, button, true, shift)
    if hold: await create_timer(hold).timeout
    await _motion(to, to - from, _button_mask(button), shift)
    await _mouse(to, button, false, shift)


func _pointer_only_field() -> void:
    var nav = game.navigation
    var at: Vector3 = nav.focus_point
    var zoom: float = nav.zoom
    var point := root.get_visible_rect().size * Vector2(.45, .44)
    await hit(point)
    await _drag(point, point + Vector2(82., 25.))
    await keyboard(KEY_W)
    await keyboard(KEY_LEFT)
    check(nav.focus_point.is_equal_approx(at) and is_equal_approx(nav.zoom, zoom)
        and not game.find_child("Pilot", true, false),
        "An empty field click or drag leaves the camera alone and the scene has no pilot")


func _tap(parent: Node, action: String) -> bool:
    await process_frame
    for button: Button in parent.find_children("*", "Button", true, false):
        if button.name != action and (parent == game or action not in [button.text, button.accessibility_name]):
            continue
        if button.is_visible_in_tree() and not button.disabled:
            var ancestor := button.get_parent()
            while ancestor:
                if ancestor is ScrollContainer:
                    ancestor.ensure_control_visible(button)
                    await process_frame
                ancestor = ancestor.get_parent()
            await click(button)
            return true
    check(false, "Missing available button " + action)
    return false


func _windows() -> void:
    var desk = game.desktop
    var at: Vector3 = game.navigation.focus_point
    await click(game.hud.get_node("Apps"))
    _key(KEY_D, true)
    _key(KEY_D, false)
    _key(KEY_2, true)
    _key(KEY_2, false)
    await process_frame
    var search := game.find_child("SearchApps", true, false) as LineEdit
    check(search and search.text.to_lower() == "d2" and game.panel == "apps",
        "The search field receives letters and digits without switching panels")
    await keyboard(KEY_ESCAPE)
    check(not game.panel and game.navigation.focus_point.is_equal_approx(at),
        "Escape dismisses the launcher without moving the camera")
    await keyboard(KEY_1)
    if not await _tap(game, "Navigation"): return
    var window = desk.frame("navigation")
    check(window and window.visible and not game.panel and desk.active == "navigation",
        "1 opens Apps and Navigation launches in a focused window")
    if not window: return
    var point := root.get_visible_rect().size * Vector2(.78, .65)
    await hit(point)
    check(not desk.focused() and window.minimized and game.navigation.focus_point.is_equal_approx(at),
        "Clicking empty ground minimizes the focused window without moving the camera")
    game.set_minimize_on_background(false)
    desk.focus("navigation")
    await hit(point)
    check(not desk.focused() and window.visible and game.navigation.focus_point.is_equal_approx(at),
        "Keep windows open restores world focus while leaving the window visible")
    game.set_minimize_on_background(true)
    desk.focus("navigation")
    await keyboard(KEY_ESCAPE)
    check(not desk.focused() and window.visible, "Escape releases focus while keeping the tool visible")
    await _floating(window, at)
    await _window_actions(window)


func _floating(window, at: Vector3) -> void:
    var desk = game.desktop
    var bar: Rect2 = window.get_node("TitleBar").get_global_rect()
    var rect: Rect2 = window.get_global_rect()
    var zoom: float = game.navigation.zoom
    await hit(bar.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
    await _drag(bar.get_center(), bar.get_center() + Vector2(24, 14))
    check(rect.position != window.global_position and desk.room().encloses(window.get_global_rect()),
        "A title drag moves a floating window inside the workspace")
    var edge: Vector2 = window.get_global_rect().end - Vector2.ONE
    await _drag(edge, edge + Vector2(32, 20))
    check(window.size != rect.size, "The bottom right grip resizes the window")
    var placed: Rect2 = window.get_global_rect()
    await _resize_virtual_output(func():
        check(placed == window.get_global_rect(), "Manual tool placement survives resizing to " + str(root.size)))
    if not await _tap(window, "Maximize"): return
    check(window.maximized and window.get_global_rect().is_equal_approx(desk.room()),
        "Maximize fills the workspace while preserving access to the HUD")
    await _tap(window, "Maximize")
    check(not window.maximized and window.get_global_rect() == placed and is_equal_approx(game.navigation.zoom, zoom)
        and game.navigation.focus_point.is_equal_approx(at),
        "Restoring, scrolling and dragging windows never steer or zoom the world")
    await _tap(window, L10n.text("Zoom in"))
    check(game.navigation.zoom > zoom, "A Navigation button controls the world camera")
    game.navigation.pan(Vector2(62., 32.))
    await _tap(window, L10n.text("Center"))
    check(game.navigation.focus_point.is_zero_approx() and is_equal_approx(game.navigation.zoom, 1.),
        "Center resets the camera focus and zoom")


func _window_actions(window) -> void:
    var desk = game.desktop
    await _tap(window, "Minimize")
    var tab := _tab("navigation")
    check(not window.visible and game.hud.get_node("Hide").disabled and not game.hud.get_node("Next").disabled
        and tab and not tab.disabled, "A minimized window stays available in the status bar")
    if tab: await click(tab)
    check(window.visible and desk.active == "navigation", "A minimized window reopens from its tab")
    await keyboard(KEY_5)
    await click(game.hud.get_node("Next"))
    check(window.visible and desk.active == "navigation", "The Next button restores the window")
    await keyboard(KEY_F1)
    var controls = desk.frame("controls")
    check(controls and desk.active == "controls" and desk.windows().size() == 2,
        "F1 opens Controls alongside Navigation")
    if not controls: return
    tab = _tab("navigation")
    var active := _tab("controls")
    check(active and tab and _target(active) and _target(tab) and active.button_pressed and not tab.button_pressed
        and active.get_global_rect().end.y <= game.hud.top_inset()
        and not active.get_global_rect().intersects(tab.get_global_rect()),
        "The bar shows both apps and selects Controls")
    var keys := _labels(controls)
    check(L10n.text("Right drag") in keys and "Q / R" in keys and "F1" in keys,
        "Controls documents pointer, camera and help shortcuts")
    await _controls_scroll(controls)
    await keyboard(KEY_3)
    check(desk.active == "navigation", "Next cycles to another visible window")
    await keyboard(KEY_4)
    check(desk.tiled and window.visible and controls.visible
        and not window.get_global_rect().intersects(controls.get_global_rect()),
        "Tile lays out both tools without overlap")
    await keyboard(KEY_5)
    check(window.minimized and not window.visible and controls.visible,
        "Hide minimizes only the selected tool")
    await keyboard(KEY_2)
    check(game.panel == "windows", "2 opens the Windows list")
    if not await _tap(game, "Navigation"): return
    check(not window.minimized and window.visible and desk.active == "navigation",
        "The Windows list restores and focuses a hidden tool")
    await keyboard(KEY_2, true, true)
    check(window.workspace == 2 and desk.workspace == 2 and window.visible and not controls.visible
        and _tab("navigation") and not _tab("controls"),
        "Ctrl+Shift+2 moves just the selected window and its tab to another workspace")
    await keyboard(KEY_1, true)
    check(desk.workspace == 1 and controls.visible and not window.visible
        and _tab("controls") and not _tab("navigation"), "Ctrl+1 returns to the other tool and its tab")
    await _tap(controls, "Close")
    await keyboard(KEY_2, true)
    await _tap(window, "Close")
    check(desk.windows().is_empty() and game.hud.get_node("Next").disabled
        and game.hud.get_node("Hide").disabled and not _tab("controls") and not _tab("navigation"),
        "Closing the last window clears app tabs and resets the window actions")


func _controls_scroll(controls: Control) -> void:
    var page := controls.find_child("Controls", true, false) as ScrollContainer
    if not page:
        check(false, "Controls has a scrollable list of shortcuts")
        return
    var bar := page.get_v_scroll_bar()
    var zoom: float = game.navigation.zoom
    var yaw: float = game.navigation.yaw
    var at: Vector3 = game.navigation.focus_point
    await keyboard(KEY_END)
    var end := page.scroll_vertical
    check(end > 0 and absf(end - (bar.max_value - bar.page)) < 1., "End reaches the last Controls shortcut")
    await keyboard(KEY_PAGEUP)
    var previous := page.scroll_vertical
    await keyboard(KEY_DOWN)
    check(previous < end and page.scroll_vertical > previous, "Page Up and the Down arrow scroll the focused Controls list")
    await keyboard(KEY_HOME)
    check(page.scroll_vertical == 0 and game.navigation.focus_point.is_equal_approx(at)
        and game.navigation.zoom == zoom and game.navigation.yaw == yaw,
        "Home returns to the top of Controls without moving the camera")
