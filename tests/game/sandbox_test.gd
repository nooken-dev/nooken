extends "res://qa/ui_test.gd"
## Exercise the standalone scene without launching external apps. Pass
## -- --white-sandbox to reach that scene through the normal player launcher.
const Sandbox := preload("res://sandbox/sandbox.gd")
const SCENE := "res://sandbox/sandbox.tscn"
const U := preload("res://ui/paint.gd")
const Platform := preload("res://desktop/platform.gd")
const Surface := preload("res://sandbox/desktop/surface.gd")
const Navigation := preload("res://sandbox/navigation.gd")
const Config := preload("res://config/game_config.gd")
const StockData := preload("res://ui/settings/stock_data.gd")
const DockPins := preload("res://sandbox/hud/dock_pins.gd")
const Projector := preload("res://sandbox/devices/projector.gd")
const SUPER := KEY_MASK_META
const ALT := KEY_MASK_ALT
const CTRL := KEY_MASK_CTRL
const SHIFT := KEY_MASK_SHIFT
const ACTIONS := ["Apps", "Windows", "Next", "Tile", "Hide", "Left", "Right", "Center"]
const STATUS := ["StatusWorkspace1", "StatusWorkspace2", "StatusWorkspace3", "StatusWorkspace4", "StatusWorkspace5",
    "StatusWorkspace6", "StatusWorkspace7", "StatusWorkspace8", "StatusWorkspace9", "StatusWorkspace10",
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

class WindowClientHost extends ClientHost:
    var received_keys: Array[InputEventKey] = []
    var pointer_pixels: Array[Vector2i] = []
    var configures: Array[Dictionary] = []
    var lifecycle: Array[Array] = []
    var reject_resize := false

    func _init() -> void:
        super()
        feeds.running = true
        feeds.desktop_command_override = _configure_client
        native_windows = ClassDB.instantiate(&"NookenNativeWindows")

    func _configure_client(action: String, slot: int, argument: String) -> Dictionary:
        if action in ["suspend", "resume", "close", "release"]: lifecycle.append([action, slot])
        if action != "resize": return {}
        var dimensions := argument.split("x")
        var size := Vector2i(dimensions[0].to_int(), dimensions[1].to_int())
        configures.append({"slot":slot, "size":size, "at":Time.get_ticks_msec(),
            "during_work_motion":desk != null and desk.moving_work_area()})
        return {"requested":not reject_resize}

    func suspend(slot: int, value: bool) -> bool:
        return not feeds.suspend(slot, value).has("error")

    func poll_windows() -> void:
        _next_check = 0
        _process(0.)

    func track(slot: int, surface: Surface) -> void:
        _surfaces[slot] = surface

    func sample(slot: int) -> void:
        var view := _view(slot)
        if view: _update_surface(slot, view, feeds.info(slot))

    func publish(slot: int, texture: Texture2D) -> void:
        # Use the production publication path. A resize reply alone has no
        # texture, and only a matching publication clears the pending size.
        var info := feeds.info(slot)
        var frames: int = info.get("frames", 0) + 1
        info.mapped = true
        var packet := [Vector2i(texture.get_size()), texture, frames, 0, 0]
        feeds._publish_frame(slot, texture, packet, Time.get_ticks_usec(), 0)
        sample(slot)

    func pointer(slot: int, event: InputEventMouse, at: Vector2i, point: Vector2) -> void:
        super(slot, event, at, point)
        if event is InputEventMouseButton: pointer_pixels.append(at)

    func key(event: InputEventKey) -> bool:
        if feeds.active < 0: return false
        received_keys.append(event)
        return true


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
        var motion: bool = game.reduced_motion
        game.reduced_motion = true
        await _windows()
        game.reduced_motion = motion
        await _window_manager()
        game.queue_free()
        await process_frame
        await _legacy_dock_profile()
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
    var sandbox := profile.path_join("Sandbox")
    for folder: String in [profile, sandbox, user, user.path_join("Sandbox")]:
        for name: String in ["island.json", "island.last.json", "Tutorial/island.json", "settings.json",
                "projects.json", "devices.json", "journal.json", "stock-settings.toml"]:
            if folder == sandbox and name == Config.STOCK_PATCH: continue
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
            label = L10n.text("Workspace %d") % action.trim_prefix("StatusWorkspace").to_int()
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
    var previous_motion: bool = game.reduced_motion
    var previous_layout: String = desk.layout_mode
    var host := WindowClientHost.new()
    host.desk = desk
    desk.host = host
    game.reduced_motion = true
    desk.set_layout_mode("tiled")
    var windows := [_sample_client(host, 0, "Harbor"), _sample_client(host, 1, "Lighthouse"),
        _sample_client(host, 2, "Village")]
    desk.release_focus()
    for window in windows:
        var surface := window.client.get_child(0) as Surface
        host.feeds.clients[window.slot].resizable = true
        host.publish(window.slot, _sample_buffer(_client_pixels(surface)))

    var duration := 360
    game.set_dock_preference("duration_ms", duration)
    game.reduced_motion = false
    await _reserve_dock(host, windows, duration)
    await _overlay_dock(host, windows)
    await _instant_dock(host, windows)

    game.reduced_motion = true
    for window in windows: desk.detach(window.id)
    desk.host = original
    desk.set_layout_mode(previous_layout)
    desk.changed.emit()
    host.free()
    _reset_dock_preferences()
    game.reduced_motion = previous_motion
    await process_frame


func _dock_frames(windows: Array) -> Array:
    return windows.map(func(window): return window.presented_frame())


func _dock_edge(windows: Array) -> float:
    var edge := 0.
    for window in windows: edge = maxf(edge, window.presented_frame().end.y)
    return edge


func _dock_motion_sample(host: WindowClientHost, windows: Array, intermediate := false) -> bool:
    return await _wait_until(func():
        for window in windows: host.sample(window.slot)
        if intermediate: return game.hud.dock_moving() and game.hud._dock_offset > .12 and game.hud._dock_offset < .88
        return not game.hud.dock_moving() and not game.desktop.animating())


func _commit_dock_buffers(host: WindowClientHost, windows: Array) -> bool:
    # Match each request against the destination independently of the reply.
    var expected := {}
    for window in windows:
        var surface := window.client.get_child(0) as Surface
        var pixels := _client_pixels(surface)
        if surface.source.size != pixels: expected[window.slot] = pixels
    var requests := host.configures.duplicate()
    var correct := requests.size() == expected.size()
    for request in requests:
        var slot: int = request.slot
        correct = correct and not request.during_work_motion \
            and expected.get(slot) == request.get("size") \
            and host.feeds.pending_resizes.get(slot, {}).get("pixels") == expected.get(slot)
        expected.erase(slot)
    if correct:
        for request in requests: host.publish(request.slot, _sample_buffer(request.get("size")))
    var repeated := host.configures.size() != requests.size()
    host.configures.clear()
    return correct and expected.is_empty() and not repeated


func _tiles_follow_dock(windows: Array, reserved: Array, expanded: Array, top: float) -> bool:
    var position: float = game.hud.target("apps").position.y
    var progress := clampf((position - top) / game.hud._dock_depth, 0., 1.)
    for index in windows.size():
        var current: Rect2 = windows[index].presented_frame()
        var before: Rect2 = reserved[index]
        var after: Rect2 = expanded[index]
        if absf(current.position.y - lerpf(before.position.y, after.position.y, progress)) > 1.5 \
                or absf(current.end.y - lerpf(before.end.y, after.end.y, progress)) > 1.5:
            return false
    return true


func _reserve_dock(host: WindowClientHost, windows: Array, duration: int) -> void:
    var desk = game.desktop
    var dock: Button = game.hud.target("apps")
    var original := _dock_frames(windows)
    var original_y := dock.position.y
    var reserved: Rect2 = desk.room()
    var gap := original_y - _dock_edge(windows)
    check(game.dock_preference("visibility") == "auto" and game.dock_preference("placement") == "reserve"
        and dock.visible and game.bottom_inset() > 0 and windows.size() == 3,
        "Auto starts with dock space reserved for all three tiled clients")

    desk.focus(windows[0].id)
    check(desk.room().end.y > reserved.end.y and desk.moving_work_area() and game.hud.dock_moving()
        and _dock_frames(windows) == original and dock.position.y == original_y,
        "Native focus starts the dock and tiled motion at their currently drawn geometry")
    var expanded := windows.map(func(window): return window.target_frame())
    var saw_hide := await _dock_motion_sample(host, windows, true)
    check(saw_hide and _dock_frames(windows) != original and _tiles_follow_dock(windows, original, expanded, original_y)
        and absf(dock.position.y - _dock_edge(windows) - gap) <= 1.1
        and absf(desk._dividers[0].get_rect().end.y - _dock_edge(windows)) <= 1.1 and host.configures.is_empty(),
        "Sliding dock, divider, and tiles move together without an in-flight native configure")

    var mid_frames := _dock_frames(windows)
    var mid_y := dock.position.y
    desk.release_focus()
    check(_dock_frames(windows) == mid_frames and dock.position.y == mid_y and game.hud.dock_moving()
        and desk.moving_work_area(), "Reversal starts at the drawn dock and tile positions")
    var reversed := await _dock_motion_sample(host, windows)
    check(reversed and desk.room() == reserved and _dock_frames(windows) == original and dock.position.y == original_y
        and host.configures.is_empty(), "Reversing back to the original work area sends no native configure")

    var started := Time.get_ticks_msec()
    desk.focus(windows[0].id)
    var hidden := await _dock_motion_sample(host, windows)
    var elapsed := Time.get_ticks_msec() - started
    check(hidden and not dock.visible and game.hud.target("clock").visible and game.bottom_inset() == 0.
        and elapsed >= roundi(U.seconds(duration * .001) * 1000.) - 5,
        "Auto hides the dock for the configured duration and keeps the status bar visible")
    check(host.configures.size() == windows.size() and _commit_dock_buffers(host, windows),
        "Each native tile gets exactly one configure at the settled enlarged size")

    var hidden_frames := _dock_frames(windows)
    desk.focus(windows[1].id)
    check(_dock_frames(windows) == hidden_frames and not desk.moving_work_area(),
        "Changing native focus while the dock is hidden leaves the tiles in place")
    await _chord(KEY_A, CTRL | ALT)
    check(game.panel == "apps" and not desk.focused(), "Ctrl+Alt+A opens Apps from a focused native tile")
    var saw_show := await _dock_motion_sample(host, windows, true)
    check(saw_show and _tiles_follow_dock(windows, original, hidden_frames, original_y) and host.configures.is_empty(),
        "Showing the dock keeps the tiles clear at the same rate")
    var shown := await _dock_motion_sample(host, windows)
    check(shown and dock.visible and desk.room() == reserved and _dock_frames(windows) == original
        and host.configures.size() == windows.size() and _commit_dock_buffers(host, windows),
        "Returning to the field reserves space and configures each tile once at its original size")
    await keyboard(KEY_ESCAPE)


func _overlay_dock(host: WindowClientHost, windows: Array) -> void:
    var desk = game.desktop
    var first: Button = game.hud.target("apps")
    var last: Button = game.hud.target("center")
    game.set_dock_preference("placement", "overlay")
    var settled := await _dock_motion_sample(host, windows)
    check(settled and game.bottom_inset() == 0. and first.visible and _commit_dock_buffers(host, windows),
        "Overlay lets the tiles use the full work area even while the dock is visible")
    var baseline := _dock_frames(windows)
    for style: String in ["slide", "stagger", "fade"]:
        game.set_dock_preference("animation", style)
        var top := first.position.y
        desk.focus(windows[0].id)
        var moved := await _dock_motion_sample(host, windows, true)
        var effect := false
        match style:
            "slide": effect = first.position.y > top and first.position.y == last.position.y and first.modulate.a == 1.
            "stagger": effect = first.position.y > top and last.position.y > first.position.y and last.modulate.a == 1.
            "fade": effect = first.position.y == top and last.position.y == top \
                and first.modulate.a > 0. and first.modulate.a < 1. and first.modulate.a == last.modulate.a
        var unchanged: bool = _dock_frames(windows) == baseline and not desk.moving_work_area() and host.configures.is_empty()
        check(moved and effect and unchanged, "%s animates only the overlay dock" % style.capitalize())
        await _dock_motion_sample(host, windows)
        if style == "fade":
            await _chord(KEY_SPACE)
            check(game.panel == "apps", "Super+Space opens Apps from an auto-hidden overlay")
            await keyboard(KEY_ESCAPE)
        else: desk.release_focus()
        var shown := await _dock_motion_sample(host, windows)
        check(shown and first.visible and first.position.y == top and first.modulate.a == 1.
            and _dock_frames(windows) == baseline and host.configures.is_empty(),
            "%s restores the overlay without changing native client dimensions" % style.capitalize())


func _instant_dock(host: WindowClientHost, windows: Array) -> void:
    var desk = game.desktop
    var dock: Button = game.hud.target("apps")
    game.set_dock_preference("animation", "none")
    game.set_dock_preference("placement", "reserve")
    await _dock_motion_sample(host, windows)
    var restored := _commit_dock_buffers(host, windows)
    var reserved: Rect2 = desk.room()
    desk.focus(windows[0].id)
    for window in windows: host.sample(window.slot)
    check(restored and not game.reduced_motion and not dock.visible and not game.hud.dock_moving() and not desk.animating()
        and desk.room().end.y > reserved.end.y and _dock_edge(windows) == desk.room().end.y
        and host.configures.size() == windows.size() and _commit_dock_buffers(host, windows),
        "None settles the dock and reserved work area immediately with one final configure per tile")
    game.set_dock_preference("animation", "slide")
    desk.release_focus()
    var intermediate := await _dock_motion_sample(host, windows, true)
    game.reduced_motion = true
    for window in windows: host.sample(window.slot)
    check(intermediate and dock.visible and not game.hud.dock_moving() and not desk.animating() and desk.room() == reserved
        and _dock_edge(windows) == reserved.end.y and host.configures.size() == windows.size()
        and _commit_dock_buffers(host, windows), "Reduce motion settles a running dock transition and sends only final sizes")
    game.set_dock_preference("visibility", "always")
    desk.focus(windows[1].id)
    for window in windows: host.sample(window.slot)
    check(dock.visible and desk.app_focused() and desk.room() == reserved and host.configures.is_empty(),
        "Always show keeps the dock and reserved geometry when a native app takes focus")


func _reset_dock_preferences() -> void:
    for key: String in game.DOCK_DEFAULTS: game.set_dock_preference(key, game.DOCK_DEFAULTS[key])


func _dock_pins() -> void:
    var desk = game.desktop
    var original = desk.host
    var previous_motion: bool = game.reduced_motion
    var host := WindowClientHost.new()
    host.desk = desk
    host.choices = [{"kind":"firefox", "title":"Firefox"}, {"kind":"terminal", "title":"Terminal"}]
    desk.host = host
    desk.changed.emit()
    game.reduced_motion = true
    await click(game.hud.target("system"))
    if await _tap(game, "Settings"):
        var settings = desk.frame("settings")
        await _dock_preferences(settings)
        await _edit_slots(settings)
        game.close_panel()
        desk.close_window("settings")
        await _hidden_slot_shortcuts(host)
    game.close_panel()
    desk.close_window("settings")
    for index in DockPins.DEFAULT_ACTIONS.size():
        game.dock_pins.assign_slot(index, DockPins.DEFAULT_ACTIONS[index])
    _reset_dock_preferences()
    desk.host = original
    desk.changed.emit()
    host.free()
    game.reduced_motion = previous_motion
    await process_frame


func _set_dock_option(picker: OptionButton, selected: int) -> void:
    await _reveal(picker)
    await click(picker)
    await keyboard(KEY_HOME)
    for step in selected: await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)


func _dock_preferences(settings) -> void:
    var visibility := settings.find_child("DockVisibility", true, false) as OptionButton
    var placement := settings.find_child("DockPlacement", true, false) as OptionButton
    var animation := settings.find_child("DockAnimation", true, false) as OptionButton
    var duration := settings.find_child("DockDuration", true, false) as HSlider
    check(visibility and placement and animation and duration, "Settings exposes the four dock preferences")
    if not visibility or not placement or not animation or not duration: return
    if settings.find_child("JumpToDock", true, false) and await _tap(settings, "JumpToDock"):
        check(visibility.has_focus(), "The Dock jump focuses Visibility")
    check(visibility.item_count == 3 and visibility.selected == 0 and placement.item_count == 2
        and animation.item_count == 4 and duration.min_value == 80 and duration.max_value == 600 and duration.value == 220,
        "Dock Settings starts with all choices and the saved duration range")
    await _set_dock_option(visibility, 1)
    check(game.dock_preference("visibility") == "always" and game.hud.target("apps").visible,
        "Always show takes effect on the live dock")
    await _set_dock_option(placement, 1)
    await _set_dock_option(animation, 2)
    await _reveal(duration)
    duration.grab_focus()
    await keyboard(KEY_RIGHT)
    await _set_dock_option(visibility, 2)
    var choices := ConfigFile.new()
    check(choices.load(game._interface_path) == OK and choices.get_value("dock", "visibility", "") == "hidden"
        and choices.get_value("dock", "placement", "") == "overlay"
        and choices.get_value("dock", "animation", "") == "fade"
        and choices.get_value("dock", "duration_ms", 0) == 221
        and settings.find_child("DockDurationValue", true, false).text == L10n.text("%d ms") % 221,
        "Visibility, placement, animation, and keyboard duration changes save in the sandbox profile")
    check(not game.hud.target("apps").visible and game.hud.first_dock_button() == null
        and game.hud.target("system").visible and game.bottom_inset() == 0.,
        "Hidden removes the entire bottom dock and leaves status controls available")


func _edit_slots(settings) -> void:
    if not await _tap(settings, "DockSettings"): return
    var editor := game._menus.find_child("DockSettings", true, false) as Control
    var search := editor.find_child("SearchDockApps", true, false) as LineEdit if editor else null
    var pins = game.dock_pins
    check(game.panel == "dock_settings" and search and search.has_focus()
        and pins.slots == DockPins.DEFAULT_ACTIONS, "Dock settings opens with search and all eight numbered slots")
    if not search: return
    if await _tap(editor, "DockSlot3"):
        await keyboard(KEY_DELETE)
        var slot := editor.find_child("DockSlot3", true, false) as Button
        check(slot.has_focus() and not pins.slot_action(2) and pins.slot_action(3) == "tile",
            "Delete empties only the selected numbered slot and keeps it focused")
        if await _tap(editor, "DockAction_apps"):
            check(not pins.slot_action(0) and pins.slot_action(2) == "apps"
                and game.hud.slot_hint("apps") == "3", "Moving Apps to slot 3 clears slot 1 and updates its keyboard hint")

    if await _tap(editor, "DockSlot4"):
        await keyboard(KEY_ENTER)
        check(search.has_focus(), "Enter on a slot focuses action and app search")
        for letter: int in [KEY_F, KEY_I, KEY_R, KEY_E]:
            _key(letter, true)
            _key(letter, false)
        await process_frame
        await keyboard(KEY_DOWN)
        var result := editor.find_child("DockAppChoice_firefox", true, false) as Button
        check(result and result.has_focus() and search.text.to_lower() == "fire",
            "Search filters installed apps and Down focuses the matching choice")
        search.grab_focus()
        await keyboard(KEY_ENTER)
        var slot := editor.find_child("DockSlot4", true, false) as Button
        check(slot.has_focus() and pins.slot_action(3) == "launch:firefox" and pins.slot_action(2) == "apps"
            and game.hud.slot_hint("launch:firefox") == "4" and game.hud.target("tile") == null,
            "Search assigns Firefox to the precise slot and removes its previous Tile action")

    if await _tap(editor, "AddDockSlot"):
        var ninth := editor.find_child("DockSlot9", true, false) as Button
        check(ninth and ninth.has_focus() and pins.slots.size() == 9 and not pins.slot_action(8),
            "Add slot creates and focuses one new empty slot")
        if await _tap(editor, "DockAppChoice_firefox"):
            check(pins.slot_action(8) == "launch:firefox" and not pins.slot_action(3),
                "Reassigning an app moves it without duplicating its former slot")
        if await _tap(editor, "DockEmpty"):
            check(not pins.slot_action(8) and pins.slot_action(2) == "apps",
                "Empty clears the added slot and leaves adjacent actions")
        if await _tap(editor, "DockSlot4"): await _tap(editor, "DockAppChoice_firefox")

    var pins_file := ConfigFile.new()
    var path: String = game._interface_path.get_base_dir().path_join("dock-pins.cfg")
    check(pins_file.load(path) == OK and pins_file.get_value("dock", "slots", PackedStringArray()) == PackedStringArray(pins.slots)
        and pins.slot_action(3) == "launch:firefox", "Dock editor saves the exact numbered assignments and empty positions")
    await _tap(editor, "DockSettingsBack")
    var back_target := settings.find_child("DockSettings", true, false) as Button
    check(not game.panel and game.desktop.active == "settings" and back_target.has_focus(),
        "Back returns to the same Settings window and restores Dock settings focus")


func _hidden_slot_shortcuts(host: WindowClientHost) -> void:
    var desk = game.desktop
    var surface := Surface.new()
    surface.setup(host, 0)
    desk.attach(0, "firefox", "Firefox", surface, desk.workspace, false)
    desk.minimize("app0")
    await keyboard(KEY_1)
    check(not game.panel and desk.frame("app0").minimized, "An empty first slot has no dock action")
    await keyboard(KEY_3)
    check(game.panel == "apps" and not game.hud.target("apps").visible,
        "Pressing 3 opens the reassigned Apps action with the dock hidden")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_4)
    var window = desk.frame("app0")
    check(window and window.visible and desk.active == "app0" and not game.hud.target("launch:firefox").visible,
        "Pressing 4 restores the assigned native app while its dock icon is hidden")
    host.received_keys.clear()
    await keyboard(KEY_3)
    check(not game.panel and host.received_keys.filter(func(event): return event.physical_keycode == KEY_3).size() == 2,
        "A focused native app receives bare numbers instead of dock actions")
    desk.detach("app0")

    for index in game.dock_pins.slots.size(): game.dock_pins.assign_slot(index, "")
    game.set_dock_preference("visibility", "always")
    game.set_dock_preference("placement", "reserve")
    check(game.hud.first_dock_button() == null and game.hud.bottom_inset() == 0.
        and game.hud.target("apps") == null and game.hud.target("system").visible,
        "An entirely empty dock releases its reserved space")
    await keyboard(KEY_TAB)
    check(game.hud.target("system").has_focus(), "Tab enters the status bar with no dock buttons")
    await keyboard(KEY_ESCAPE)
    await _chord(KEY_SPACE)
    check(game.panel == "apps", "The global launcher works after removing every dock action")
    await keyboard(KEY_ESCAPE)


func _legacy_dock_profile() -> void:
    var profile := profile_root().path_join("sandbox-dock-legacy-%d-%d" % [Time.get_ticks_usec(), randi()])
    var directory := Platform.session_folder(profile).path_join("Sandbox")
    var preferences := ConfigFile.new()
    preferences.set_value("dock", "auto_hide", false)
    var pins_file := ConfigFile.new()
    pins_file.set_value("dock", "apps", PackedStringArray(["firefox", "terminal", "firefox", "bad id"]))
    var pin_path := directory.path_join("dock-pins.cfg")
    var prepared := DirAccess.make_dir_recursive_absolute(directory) == OK \
        and preferences.save(directory.path_join("interface.cfg")) == OK and pins_file.save(pin_path) == OK
    check(prepared, "Create a disposable profile with legacy dock saves")
    if not prepared: return
    await _load_dock_profile(profile)
    var slots: Array = game.dock_pins.slots
    check(game.dock_preference("visibility") == "always" and game.hud.target("apps").visible
        and game.dock_preference("placement") == "reserve" and slots.slice(0, 8) == DockPins.DEFAULT_ACTIONS
        and slots.slice(8) == ["launch:firefox", "launch:terminal"],
        "Legacy auto-hide and pinned apps restore with their original meaning")
    var migrated := ConfigFile.new()
    check(migrated.load(pin_path) == OK and migrated.get_value("dock", "slots", PackedStringArray()) == PackedStringArray(slots)
        and not migrated.has_section_key("dock", "apps"), "Legacy app pins migrate to numbered slots on disk")
    game.reduced_motion = true
    game.set_dock_preference("visibility", "hidden")
    game.set_dock_preference("placement", "overlay")
    game.set_dock_preference("animation", "none")
    game.set_dock_preference("duration_ms", 480)
    game.dock_pins.assign_slot(0, "launch:firefox")
    game.queue_free()
    await process_frame

    await _load_dock_profile(profile)
    check(game.dock_preference("visibility") == "hidden" and game.dock_preference("placement") == "overlay"
        and game.dock_preference("animation") == "none" and game.dock_preference("duration_ms") == 480
        and game.dock_pins.slot_action(0) == "launch:firefox" and not game.dock_pins.slot_action(8)
        and game.dock_pins.slot_action(9) == "launch:terminal" and game.hud.first_dock_button() == null,
        "Reopening the sandbox restores every saved dock preference and the exact migrated shortcut positions")
    game.queue_free()
    await process_frame


func _load_dock_profile(profile: String) -> void:
    var entry = load(SCENE).instantiate()
    entry.qa_path = profile
    root.add_child(entry)
    current_scene = entry
    await entry.started
    game = entry
    await process_frame


func _youtube_device() -> void:
    var desk = game.desktop
    var original = desk.host
    var motion: bool = game.reduced_motion
    var host := WindowClientHost.new()
    host.desk = desk
    desk.host = host
    var surface := Surface.new()
    surface.setup(host, 0)
    desk.attach(0, "firefox", "Sample browser", surface, desk.workspace, true)
    var texture := _sample_buffer(Vector2i(480, 270))
    host.track(0, surface)
    host.publish(0, texture)
    host.feeds.clients[0].resizable = true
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
        texture = host.feeds.texture(0)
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


func _device_expansion(window, surface: Surface, screen: MeshInstance3D, host: WindowClientHost) -> void:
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

    var projected_buffer := host.feeds.texture(0)
    var stays_covered := true
    var projection_available := true
    var remaining: float = window.scale.distance_to(Vector2.ONE)
    var grows := remaining > 0.
    var deadline := Time.get_ticks_msec() + 2000
    while window.is_expanding() and Time.get_ticks_msec() < deadline:
        await process_frame
        host.sample(0)
        stays_covered = stays_covered and _fills_client(surface)
        projection_available = projection_available and host.projection_texture(0) == projected_buffer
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
    host.sample(0)
    var final := _client_pixels(surface)
    check(stays_covered and projection_available and host.configures.size() == 1
        and host.configures.front().get("size") == final and host.projection_texture(0) == projected_buffer,
        "Device expansion uses the window destination size and keeps the published projection available")
    host.publish(0, _sample_buffer(final))
    check(host.projection_texture(0) == host.feeds.texture(0) and not host.feeds.pending_resizes.has(0),
        "The world and the desktop both use the final delivered browser buffer")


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


func _motion(at: Vector2, relative := Vector2.ZERO, buttons: MouseButtonMask = 0, shift := false, meta := false) -> void:
    _send_motion(at, relative, buttons, shift, meta)
    await process_frame


func _send_motion(at: Vector2, relative: Vector2, buttons: MouseButtonMask, shift: bool, meta: bool) -> void:
    var event := InputEventMouseMotion.new()
    event.position = at
    event.global_position = at
    event.relative = relative
    event.screen_relative = relative
    event.meta_pressed = meta
    event.button_mask = buttons
    event.shift_pressed = shift
    root.push_input(event, true)


func _mouse(at: Vector2, button: MouseButton, down: bool, shift := false) -> void:
    _send_mouse(at, button, down, shift)
    await process_frame


func _send_mouse(at: Vector2, button: MouseButton, down: bool, shift := false, meta := false) -> void:
    var event := InputEventMouseButton.new()
    event.position = at
    event.global_position = at
    event.button_index = button
    event.pressed = down
    event.button_mask = _button_mask(button) if down else 0
    event.meta_pressed = meta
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
    check(not window.minimized and window.visible and controls.visible and desk.active == "navigation"
        and game.hud.get_node("Hide").disabled, "Tile keeps slot 5 inactive for both visible tools")
    var owner := root.gui_get_focus_owner()
    if owner: owner.release_focus()
    await keyboard(KEY_TAB)
    check(window.get_node("TitleBar/Close").has_focus(), "Tab enters a tiled tool on Close")
    await keyboard(KEY_2)
    check(game.panel == "windows" and not _row_action("Navigation", L10n.text("Minimize"))
        and not _row_action("Controls", L10n.text("Minimize"))
        and _row_action("Navigation", L10n.text("Close")) and _row_action("Controls", L10n.text("Close")),
        "The Windows list offers Close for tiles")
    if not await _tap(game, "Navigation"): return
    check(not window.minimized and window.visible and desk.active == "navigation",
        "The Windows list still focuses the selected tile")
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


func _shortcut_event(code: int, down: bool, mask: int, physical := KEY_NONE,
        location := KEY_LOCATION_UNSPECIFIED, letter := 0) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.physical_keycode = physical if physical else code
    event.pressed = down
    event.location = location
    event.unicode = letter
    event.meta_pressed = bool(mask & SUPER)
    event.alt_pressed = bool(mask & ALT)
    event.ctrl_pressed = bool(mask & CTRL)
    event.shift_pressed = bool(mask & SHIFT)
    root.push_input(event, true)


func _chord(code: int, mask := SUPER, physical := KEY_NONE) -> void:
    var modifiers := {SUPER:KEY_META, CTRL:KEY_CTRL, ALT:KEY_ALT, SHIFT:KEY_SHIFT}
    var order := modifiers.keys()
    var held := 0
    for flag: int in order:
        if not mask & flag: continue
        held |= flag
        _shortcut_event(modifiers[flag], true, held, KEY_NONE, KEY_LOCATION_LEFT)
    _shortcut_event(code, true, held, physical)
    _shortcut_event(code, false, held, physical)
    order.reverse()
    for flag: int in order:
        if not mask & flag: continue
        held &= ~flag
        _shortcut_event(modifiers[flag], false, held, KEY_NONE, KEY_LOCATION_LEFT)
    await process_frame


func _wait_until(condition: Callable, limit_ms := 2200) -> bool:
    var deadline := Time.get_ticks_msec() + limit_ms
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    return condition.call()


func _settle_windows() -> bool:
    return await _wait_until(func(): return not game.desktop.animating())


func _sample_client(host: WindowClientHost, slot: int, title: String, workspace := 0, activate := true):
    host.feeds.clients[slot] = {"width":480, "height":270, "state":"live", "token":"qa-%d" % slot, "title":title}
    var surface := Surface.new()
    surface.setup(host, slot)
    var page := workspace if workspace > 0 else int(game.desktop.workspace)
    game.desktop.attach(slot, "qa-%d" % slot, title, surface, page, activate)
    host.track(slot, surface)
    host.publish(slot, _sample_buffer(Vector2i(480, 270)))
    return game.desktop.frame("app%d" % slot)


func _sample_buffer(pixels: Vector2i) -> Texture2D:
    var texture := GradientTexture2D.new()
    texture.gradient = Gradient.new()
    texture.width = pixels.x
    texture.height = pixels.y
    return texture


func _window_manager() -> void:
    var desk = game.desktop
    var previous_host = desk.host
    var motion: bool = game.reduced_motion
    var host := WindowClientHost.new()
    host.desk = desk
    desk.host = host
    game.reduced_motion = true
    desk.go(1)
    desk.set_layout_mode("dwindle")
    var first = _sample_client(host, 0, "Harbor")
    var second = _sample_client(host, 1, "Lighthouse")
    await process_frame
    await _hyprland_commands(first, second, host)
    var third = _sample_client(host, 2, "Village")
    await process_frame
    var wslg := OS.get_environment("NOOKEN_WSLG")
    var had_wslg := OS.has_environment("NOOKEN_WSLG")
    OS.set_environment("NOOKEN_WSLG", "1")
    await _dock_order(host)
    if had_wslg: OS.set_environment("NOOKEN_WSLG", wslg)
    else: OS.unset_environment("NOOKEN_WSLG")
    await _shortcut_edit(host, first)
    await _resize_commands(third)
    await _niri_commands(first, second, third)
    await _workspace_commands(host, third)
    desk.set_layout_mode("floating")
    await _window_transitions(host, first, second)
    await _live_tiles(host, [first, second, third])
    desk.detach(third.id)
    desk.detach(second.id)
    await _app_window_settings(first)
    await _native_window_policy(host, first)
    desk.detach(first.id)
    desk.host = previous_host
    host.free()
    game.reduced_motion = motion


func _native_window_policy(host: WindowClientHost, window) -> void:
    var desk = game.desktop
    var neighbor = _sample_client(host, 1, "Lighthouse")
    var remote = _sample_client(host, 2, "Village", 2, false)
    for mode: String in ["tiled", "dwindle", "niri"]:
        desk.set_layout_mode(mode)
        desk.focus(window.id)
        await _tiled_window_actions(host, window, neighbor, mode)
    await _niri_title_focus(window, neighbor)
    check(desk.can_minimize(remote) and desk.can_maximize(remote), "A floating window on another workspace uses its own layout")
    await _floating_title(host, window, neighbor)
    await _workspace_window_policy(host, window, neighbor, remote)
    desk.detach(neighbor.id)


func _ordinary_title_actions(window, allowed: bool) -> bool:
    var bar := window.get_node("TitleBar") as Control
    var minimize := bar.get_node("Minimize") as Button
    var maximize := bar.get_node("Maximize") as Button
    var close := bar.get_node("Close") as Button
    return bar.is_visible_in_tree() and minimize.visible == allowed and maximize.visible == allowed \
        and close.is_visible_in_tree() and not close.disabled and close.accessibility_name == L10n.text("Close")


func _double_title_click(window) -> void:
    var caption := window.get_node("TitleBar/Caption") as Label
    var point := caption.get_global_rect().get_center()
    await _motion(point)
    var event := InputEventMouseButton.new()
    event.pressed = true
    event.button_index = MOUSE_BUTTON_LEFT
    event.button_mask = MOUSE_BUTTON_MASK_LEFT
    event.double_click = true
    event.position = point
    event.global_position = point
    root.push_input(event, true)
    _send_mouse(point, MOUSE_BUTTON_LEFT, false)


func _tiled_window_actions(host: WindowClientHost, window, neighbor, mode: String) -> void:
    var desk = game.desktop
    var title := "Grid" if mode == "tiled" else mode.capitalize()
    var bounds: Rect2 = window.target_frame()
    var adjacent: Rect2 = neighbor.target_frame()
    host.lifecycle.clear()
    check(desk.is_tiled(window) and not desk.can_minimize(window) and not desk.can_maximize(window)
        and _ordinary_title_actions(window, false) and _ordinary_title_actions(neighbor, false),
        "%s offers Close on each ordinary native tile" % title)
    await _double_title_click(window)
    await _chord(KEY_M)
    await _chord(KEY_F, SUPER | ALT)
    game.action("hide")
    check(window.target_frame() == bounds and neighbor.target_frame() == adjacent and not desk._gesture_active()
        and not window.maximized and not window.minimized and host.lifecycle.is_empty() and desk.active == window.id,
        "%s keeps both tiles in place after title double-click, Hide, and ordinary window shortcuts" % title)

    var room: Rect2 = desk.room()
    await hit(Vector2(room.position.x * .5, room.get_center().y))
    check(game.minimize_on_background and not desk.focused() and window.visible and neighbor.visible
        and not window.minimized and host.lifecycle.is_empty(), "%s background click releases focus and keeps both tiles" % title)
    desk.focus(window.id)
    host.feeds.info(window.slot).minimized = true
    host.poll_windows()
    host.poll_windows()
    check(host.lifecycle == [["resume", window.slot]] and not host.feeds.info(window.slot).minimized
        and window.visible and not window.minimized and window.target_frame() == bounds and host.feeds.active == window.slot,
        "%s clears a native minimize request once without reflowing or changing focus" % title)

    await _chord(KEY_F)
    check(window.fullscreen and not window.maximized and not window.get_node("TitleBar").visible
        and not neighbor.accepts_input() and not game.hud.visible,
        "%s still allows explicit fullscreen over the desktop" % title)
    await _chord(KEY_ESCAPE, SUPER | SHIFT)
    check(not window.fullscreen and window.target_frame() == bounds and neighbor.target_frame() == adjacent
        and neighbor.accepts_input() and game.hud.visible and _ordinary_title_actions(window, false),
        "%s returns from fullscreen to the same tiled layout and actions" % title)


func _title_layout_aligned(window, leading := false) -> bool:
    var title := window.get_node("TitleBar") as Control
    var icon := title.get_node("AppIcon") as TextureRect
    var label := title.get_node("Caption") as Label
    var bar := title.get_global_rect()
    var controls := [title.get_node("Minimize"), title.get_node("Maximize"), title.get_node("Close")]
    if leading: controls.reverse()
    var first: Rect2 = controls[0].get_global_rect()
    var last := first.position.x
    for button: Button in controls:
        var rect := button.get_global_rect()
        if button.disabled or not button.is_visible_in_tree() or not button.icon or not button.accessibility_name \
                or not bar.encloses(rect) or not is_equal_approx(rect.size.y, bar.size.y) \
                or not is_equal_approx(rect.position.y, bar.position.y) or not is_equal_approx(rect.position.x, last):
            return false
        last = rect.end.x
    var art := icon.get_global_rect()
    var text := label.get_global_rect()
    return icon.is_visible_in_tree() and icon.texture != null and label.is_visible_in_tree() and label.max_lines_visible == 1 \
        and absf(art.get_center().y - bar.get_center().y) <= .5 \
        and bar.encloses(art) and bar.encloses(text) and art.end.x <= text.position.x \
        and (last <= art.position.x and is_equal_approx(first.position.x, bar.position.x) if leading
            else text.end.x <= first.position.x and is_equal_approx(last, bar.end.x))


func _title_chrome(window, neighbor) -> void:
    var desk = game.desktop
    var appearance := "dark" if U.Palette.dark else "light"
    var accent: String = U.Palette.accent
    var caption := window.get_node("TitleBar/Caption") as Label
    var close := window.get_node("TitleBar/Close") as Button
    for mode: String in ["light", "dark"]:
        U.apply_theme(mode, accent)
        desk.focus(window.id)
        close.grab_focus()
        var normal := close.get_theme_stylebox("normal") as StyleBoxFlat
        var hover := close.get_theme_stylebox("hover") as StyleBoxFlat
        var focus := close.get_theme_stylebox("focus") as StyleBoxFlat
        check(_title_layout_aligned(window) and caption.text == window.title and close.has_focus()
            and close.tooltip_text == close.accessibility_name and normal.bg_color.a == 0. and hover.bg_color.a > 0.
            and focus.border_width_top > 0 and caption.get_theme_color("font_color") == U.foreground(&"sandbox.chrome_text"),
            "%s title chrome aligns the app icon, caption, and named actions with a visible focus style" % mode.capitalize())
        desk.focus(neighbor.id)
        check(not close.has_focus() and caption.get_theme_color("font_color") == U.foreground(&"sandbox.bar_dim"),
            "%s inactive title uses the status bar's muted caption color" % mode.capitalize())
    U.apply_theme(appearance, accent)
    desk.focus(window.id)
    var theme := "example.sandbox-title-test"
    U.set_plugin_appearance(theme, {}, {}, {"interface":{"layout":{"window":{
        "action_side":"leading", "title_alignment":"right",
    }}}})
    check(_title_layout_aligned(window, true) and caption.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT,
        "The shared window recipe places all title actions on the leading side")
    U.set_plugin_appearance(theme, {}, {})
    check(_title_layout_aligned(window), "Removing the recipe restores the trailing title actions")


func _in_tab_cycle(start: Control, target: Control) -> bool:
    var seen := {}
    var next := start.find_next_valid_focus()
    while next and not seen.has(next):
        if next == target: return true
        seen[next] = true
        next = next.find_next_valid_focus()
    return false


func _niri_title_focus(window, neighbor) -> void:
    var desk = game.desktop
    var first = window if window.target_frame().position.x < neighbor.target_frame().position.x else neighbor
    var next = neighbor if first == window else window
    desk.focus(first.id)
    var density: Vector2 = desk._density()
    var width: float = first.target_frame().size.x
    var expanded: float = desk.room().size.x - next.target_frame().size.x * .3
    desk._resize_by(first, Vector2.AXIS_X, (expanded - width) * density.x)
    await process_frame
    var close := next.get_node("TitleBar/Close") as Button
    var first_close := first.get_node("TitleBar/Close") as Button
    var clip: Rect2 = desk._clip.get_global_rect()
    check(next.visible and clip.intersects(next.presented_frame()) and not clip.intersects(close.get_global_rect())
        and close.focus_mode == Control.FOCUS_NONE and not _in_tab_cycle(first_close, close),
        "Niri Tab traversal skips Close when only the other end of its title is visible")
    desk.focus(next.id)
    await process_frame
    check(clip.encloses(close.get_global_rect()) and close.focus_mode == Control.FOCUS_ALL and _in_tab_cycle(first_close, close),
        "Revealing the Niri column brings Close back into Tab traversal")
    desk.focus(first.id)
    desk._resize_by(first, Vector2.AXIS_X, (width - first.target_frame().size.x) * density.x)


func _narrow_title(window) -> void:
    var desk = game.desktop
    var previous: Rect2 = window.floating
    var original_device: bool = window.has_device
    window.set_device(true)
    var room: Rect2 = desk.room()
    var density: Vector2 = desk._density()
    var width := 208. / density.x
    var narrow := Rect2(Vector2(room.get_center().x - width * .5, previous.position.y), Vector2(width, previous.size.y))
    var title := window.get_node("TitleBar") as Control
    var device := title.get_node("ShowOnDevice") as Button
    var recipe := "example.sandbox-narrow-title"
    for side: String in ["leading", "trailing"]:
        U.set_plugin_appearance(recipe, {}, {}, {"interface":{"layout":{"window":{
            "action_side":side, "button_width_px":48.,
        }}}})
        window.floating = narrow
        desk.focus(window.id)
        var actions := title.get_children().filter(func(child): return child is Button and child.is_visible_in_tree())
        var start := device.get_rect().end.x if side == "leading" else 0.
        var end := title.size.x if side == "leading" else device.position.x
        check(actions.size() == 4 and is_equal_approx(window.presented_frame().size.x * density.x, 208.)
            and window._appearance.settings.button_width_px == 48. and end - start >= 24.,
            "%s actions leave a 24 px title grab area in a 208 px window" % side.capitalize())
        var point := title.get_global_transform_with_canvas() * Vector2((start + end) * .5, title.size.y * .5)
        var delta := Vector2(28., 12.)
        await _drag(point, point + delta)
        check(window.presented_frame().position.is_equal_approx(narrow.position.round() + delta),
            "The narrow %s title strip can still move the floating window" % side)
    U.set_plugin_appearance(recipe, {}, {})
    window.set_device(original_device)
    window.floating = previous
    desk.focus(window.id)


func _title_keyboard(host: WindowClientHost, window, maximize: Button) -> void:
    var motion: bool = game.reduced_motion
    game.reduced_motion = true
    var close := window.get_node("TitleBar/Close") as Button
    var surface := window.client.get_child(0) as Surface
    await click(maximize)
    check(window.maximized and maximize.has_focus(), "Clicking Maximize gives its title button keyboard focus")
    host.received_keys.clear()
    await keyboard(KEY_TAB)
    var moved := close.has_focus()
    await keyboard(KEY_TAB, false, true)
    check(moved and maximize.has_focus() and host.received_keys.is_empty(),
        "Tab and Shift+Tab move between focused title actions without typing in the guest")
    await keyboard(KEY_SPACE)
    check(not window.maximized and host.received_keys.is_empty(), "Space activates the focused title Restore locally")
    await click(maximize)
    var can_restore: bool = window.maximized and maximize.has_focus()
    await keyboard(KEY_ENTER)
    check(can_restore and not window.maximized and host.received_keys.is_empty(), "Enter activates the focused title Restore locally")

    var point := surface.get_global_transform_with_canvas() * surface.display.get_center()
    for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
        maximize.grab_focus()
        await hit(point, button)
        host.received_keys.clear()
        await keyboard(KEY_TAB)
        await keyboard(KEY_SPACE)
        var edges := host.received_keys.map(func(event): return [event.physical_keycode, event.pressed])
        check(surface.has_focus() and edges == [[KEY_TAB, true], [KEY_TAB, false], [KEY_SPACE, true], [KEY_SPACE, false]],
            "After %s-clicking the same client, Tab and Space reach the guest" % ("left" if button == MOUSE_BUTTON_LEFT else "right"))

    maximize.grab_focus()
    host.received_keys.clear()
    _key(KEY_TAB, true)
    await hit(point)
    _key(KEY_TAB, true, false, true)
    _key(KEY_TAB, false)
    check(surface.has_focus() and host.received_keys.is_empty(), "A held title Tab stays local after focus moves into the guest")
    game.reduced_motion = motion


func _floating_title(host: WindowClientHost, window, neighbor) -> void:
    var desk = game.desktop
    desk.focus(window.id)
    await _chord(KEY_T)
    check(not desk.is_tiled(window) and desk.is_tiled(neighbor) and desk.can_minimize(window) and desk.can_maximize(window)
        and _ordinary_title_actions(window, true) and _ordinary_title_actions(neighbor, false),
        "Floating a single client enables that title's ordinary window actions")
    _title_chrome(window, neighbor)
    await _narrow_title(window)
    var original: Rect2 = window.presented_frame()
    var caption := window.get_node("TitleBar/Caption") as Label
    var point := caption.get_global_rect().get_center()
    await hit(point)
    await _motion(point + Vector2(36., 14.), Vector2(36., 14.))
    check(not desk._gesture_active() and window.presented_frame() == original and not window.maximized,
        "A title press and release ends the grab before the next pointer motion")

    game.reduced_motion = false
    await _double_title_click(window)
    var restore := window.get_node("TitleBar/Maximize") as Button
    check(window.maximized and window.in_transition() and window.presented_frame() == original
        and restore.accessibility_name == L10n.text("Restore") and restore.tooltip_text == L10n.text("Restore")
        and restore.get_meta(&"button_symbol") == "sandbox_restore",
        "A floating title double-click starts animated maximize and exposes Restore")
    var maximized := await _settle_windows()
    check(maximized and window.presented_frame() == desk.room(), "The floating window settles in the available work area")
    var enlarged: Rect2 = window.presented_frame()
    point = restore.get_global_rect().get_center()
    await _motion(point)
    _send_mouse(point, MOUSE_BUTTON_LEFT, true)
    _send_mouse(point, MOUSE_BUTTON_LEFT, false)
    check(not window.maximized and window.in_transition() and window.presented_frame() == enlarged,
        "The floating title Restore action starts animating from the displayed maximized frame")
    var settled := await _settle_windows()
    check(settled and not window.maximized and window.presented_frame() == original
        and restore.accessibility_name == L10n.text("Maximize") and restore.get_meta(&"button_symbol") == "sandbox_maximize",
        "The title Restore action animates back to the original floating placement")
    await _title_keyboard(host, window, restore)

    var minimize := window.get_node("TitleBar/Minimize") as Button
    point = minimize.get_global_rect().get_center()
    await _motion(point)
    _send_mouse(point, MOUSE_BUTTON_LEFT, true)
    _send_mouse(point, MOUSE_BUTTON_LEFT, false)
    check(window.minimized and window.visible and window.in_transition() and not window.accepts_input(),
        "A floating title Minimize starts the exit animation and removes window input")
    settled = await _settle_windows()
    var tab := _tab(window.id)
    check(settled and not window.visible and tab and not tab.disabled, "A minimized float keeps its status restore action")
    if tab: await click(tab)
    settled = await _settle_windows()
    check(settled and window.visible and not window.minimized and window.presented_frame() == original,
        "The status tab restores the same floating window after the minimize animation")

    game.reduced_motion = true
    var room: Rect2 = desk.room()
    var field := Vector2(room.position.x * .5, room.get_center().y)
    game.set_minimize_on_background(false)
    await hit(field)
    check(not desk.focused() and window.visible and not window.minimized, "Keep windows open leaves a floating native app visible")
    game.set_minimize_on_background(true)
    desk.focus(window.id)
    await hit(field)
    check(not desk.focused() and not window.visible and window.minimized, "The background minimize setting still applies to native floats")
    desk.focus(window.id)
    host.lifecycle.clear()
    host.feeds.info(window.slot).minimized = true
    host.poll_windows()
    check(window.minimized and not window.visible and desk.active == neighbor.id
        and host.lifecycle == [["suspend", window.slot]], "A native minimize request suspends an individually floated window")
    desk.set_layout_mode("tiled", false)
    check(desk.layout_mode == "tiled" and window.minimized and not desk.is_tiled(window),
        "Cycling layouts preserves a minimized floating exception")
    desk.set_layout_mode("dwindle")
    check(desk.is_tiled(window) and not window.minimized and window.visible and desk.active == neighbor.id
        and host.lifecycle == [["suspend", window.slot], ["resume", window.slot]]
        and _ordinary_title_actions(window, false), "Retiling resumes the previously minimized float and preserves the selected tile")


func _workspace_window_policy(host: WindowClientHost, window, neighbor, remote) -> void:
    var desk = game.desktop
    desk.focus(window.id)
    await _chord(KEY_2, SUPER | SHIFT)
    check(desk.workspace == 2 and window.workspace == 2 and desk.can_minimize(window) and desk.can_maximize(window)
        and _ordinary_title_actions(window, true), "Moving into a floating workspace gives the window its ordinary actions")
    host.lifecycle.clear()
    desk.minimize(neighbor.id)
    desk.maximize(neighbor.id)
    check(desk.workspace == 2 and not neighbor.minimized and not neighbor.maximized and host.lifecycle.is_empty(),
        "An off-workspace tile rejects ordinary actions while a floating workspace is selected")
    await _chord(KEY_1, SUPER | SHIFT)
    check(window.workspace == 1 and desk.is_tiled(window) and _ordinary_title_actions(window, false),
        "Moving back restores the window's tiled title actions")
    desk.minimize(remote.id)
    check(desk.workspace == 1 and remote.minimized, "An off-workspace floating window can still minimize")
    desk.restore_layout_modes({2:"niri"})
    check(desk.workspace == 1 and desk.is_tiled(remote) and not remote.minimized and not remote.visible
        and host.lifecycle == [["suspend", remote.slot], ["resume", remote.slot]],
        "Restoring a saved tiled layout resumes its off-workspace client without a visit")
    desk.go(2)
    check(remote.visible and not desk.can_minimize(remote) and _ordinary_title_actions(remote, false),
        "The restored client appears as a tile when its workspace is visited")
    host.lifecycle.clear()
    var id: String = remote.id
    var slot: int = remote.slot
    if await _tap(remote, "Close"):
        check(host.lifecycle == [["close", slot]] and desk.frame(id) == remote,
            "A tiled title Close asks the native client to close")
        host.feeds.info(slot).state = "closed"
        host.poll_windows()
        check(desk.frame(id) == null and host.lifecycle == [["close", slot], ["release", slot]],
            "The closed tile is released after the native acknowledgement")
    if desk.frame(id): desk.detach(id)
    desk.go(1)


func _hyprland_commands(first, second, host: WindowClientHost) -> void:
    var desk = game.desktop
    var initial: Rect2 = first.target_frame()
    var adjacent: Rect2 = second.target_frame()
    check(desk.layout_mode == "dwindle" and initial.end.x < adjacent.position.x,
        "Hyprland places the first two windows side by side")
    await _chord(KEY_J)
    var top: Rect2 = first.target_frame()
    var bottom: Rect2 = second.target_frame()
    check(top.end.y < bottom.position.y and top.position.x == bottom.position.x,
        "Super+J rotates the chosen Hyprland split")
    await _chord(KEY_UP)
    check(host.feeds.active == first.slot, "Super+Up focuses the upper window")
    await _chord(KEY_DOWN, SUPER | SHIFT)
    check(first.target_frame() == bottom and second.target_frame() == top and host.feeds.active == first.slot,
        "Super+Shift+Down exchanges the window frames and keeps keyboard focus")

    await _motion(bottom.get_center())
    _send_mouse(bottom.get_center(), MOUSE_BUTTON_LEFT, true, false, true)
    await _motion(top.get_center(), top.get_center() - bottom.get_center(), MOUSE_BUTTON_MASK_LEFT, false, true)
    _send_mouse(top.get_center(), MOUSE_BUTTON_LEFT, false)
    await process_frame
    check(first.target_frame() == top and second.target_frame() == bottom and host.feeds.active == first.slot
        and host.buttons.is_empty() and host.releases.is_empty(),
        "Super-drag swaps the two live windows and consumes the pointer sequence")
    await _chord(KEY_J)
    check(first.target_frame() == initial and second.target_frame() == adjacent, "Flipping back restores the split")
    await _chord(KEY_T)
    check(not desk.is_tiled(first) and desk.is_tiled(second), "Super+T floats just the focused window")
    await _chord(KEY_T)
    check(desk.is_tiled(first) and first.target_frame() == initial, "Super+T returns the window to its split")


func _dock_order(host: WindowClientHost) -> void:
    var visited: Array[int] = []
    for key: int in [KEY_RIGHT, KEY_RIGHT, KEY_RIGHT, KEY_LEFT, KEY_LEFT, KEY_LEFT]:
        await _chord(key)
        visited.append(host.feeds.active)
    check(visited == [0, 1, 2, 1, 0, 2], "Super+Left and Super+Right wrap in the displayed app order")
    await _chord(KEY_F8, CTRL)
    check(host.feeds.active == 0, "Ctrl+F8 uses the same app order")
    await _chord(KEY_F8, CTRL | SHIFT)
    check(host.feeds.active == 2, "Ctrl+Shift+F8 reverses the app order")

    host.received_keys.clear()
    _shortcut_event(KEY_CTRL, true, CTRL, KEY_NONE, KEY_LOCATION_LEFT)
    _shortcut_event(KEY_ALT, true, CTRL | ALT, KEY_NONE, KEY_LOCATION_LEFT)
    _shortcut_event(KEY_RIGHT, true, CTRL | ALT)
    _shortcut_event(KEY_ALT, false, CTRL, KEY_NONE, KEY_LOCATION_LEFT)
    _shortcut_event(KEY_RIGHT, false, CTRL)
    _shortcut_event(KEY_CTRL, false, 0, KEY_NONE, KEY_LOCATION_LEFT)
    await process_frame
    check(host.feeds.active == 0 and host.received_keys.all(func(event): return event.physical_keycode != KEY_RIGHT),
        "Ctrl+left Alt runs the desktop shortcut and consumes its release after Alt is lifted")

    host.received_keys.clear()
    _shortcut_event(KEY_CTRL, true, CTRL, KEY_NONE, KEY_LOCATION_LEFT)
    _shortcut_event(KEY_ALT, true, CTRL | ALT, KEY_NONE, KEY_LOCATION_RIGHT)
    _shortcut_event(KEY_RIGHT, true, CTRL | ALT)
    _shortcut_event(KEY_RIGHT, false, CTRL | ALT)
    _shortcut_event(KEY_E, true, CTRL | ALT, KEY_E, KEY_LOCATION_UNSPECIFIED, 0x20ac)
    _shortcut_event(KEY_E, false, CTRL | ALT)
    _shortcut_event(KEY_ALT, false, CTRL, KEY_NONE, KEY_LOCATION_RIGHT)
    _shortcut_event(KEY_CTRL, false, 0, KEY_NONE, KEY_LOCATION_LEFT)
    await process_frame
    check(host.feeds.active == 0 and host.received_keys.any(func(event): return event.unicode == 0x20ac)
        and host.received_keys.filter(func(event): return event.physical_keycode == KEY_RIGHT).size() == 2,
        "Right Alt and AltGr text reach the focused app without running desktop commands")
    await _chord(KEY_RIGHT, CTRL | ALT)
    check(host.feeds.active == 1, "Releasing right Alt re-enables the left Alt alias")


func _shortcut_edit(host: WindowClientHost, first) -> void:
    await _chord(KEY_K)
    var editor := game._menus.find_child("KeyboardShortcuts", true, false) as Control
    var search := editor.find_child("ShortcutSearch", true, false) as LineEdit if editor else null
    check(game.panel == "shortcuts" and search and search.has_focus(), "Super+K opens the Sandbox shortcut editor")
    if not search:
        game.close_panel()
        return
    search.text = L10n.text("Next window in dock order")
    search.text_changed.emit(search.text)
    if not await _tap(editor, "Bind_focus_right"):
        game.close_panel()
        return
    await _chord(KEY_PAGEDOWN)
    var saved := ConfigFile.new()
    var result := saved.load(game._interface_path)
    var keys: Dictionary = saved.get_value("input", "linux_keybindings", {})
    check(result == OK and keys.get("changes", {}).get("focus_right") == (SUPER | KEY_PAGEDOWN)
        and not game._menus.recording_shortcut(), "The shortcut editor writes the recorded binding to the sandbox profile")
    await keyboard(KEY_ESCAPE)
    var tab := _tab(first.id)
    if tab: await click(tab)
    await _chord(KEY_RIGHT)
    var previous := host.feeds.active
    await _chord(KEY_PAGEDOWN)
    check(previous == first.slot and host.feeds.active == first.slot + 1,
        "Only the new shortcut advances to the next app")

    var model = game.desktop.shortcuts.bindings
    model.assign("focus_right", model.default_code("focus_right"))


func _native_frame_size(window) -> Vector2i:
    var density := Vector2(root.size) / root.get_visible_rect().size
    return Vector2i((Vector2(window.target_frame().size) * density).round())


func _resize_commands(window) -> void:
    var desk = game.desktop
    desk.set_layout_mode("floating")
    desk.focus(window.id)
    var initial: Vector2i = _native_frame_size(window)
    for modifier: int in [0, ALT, CTRL]:
        var step := 25 if modifier == ALT else (300 if modifier == CTRL else 100)
        await _chord(KEY_MINUS, SUPER | modifier)
        check(_native_frame_size(window) == initial - Vector2i(step, 0),
            "The width shortcut shrinks the native frame by %d px" % step)
        await _chord(KEY_EQUAL, SUPER | modifier)
        check(_native_frame_size(window) == initial,
            "The width shortcut grows the native frame by %d px" % step)
    for modifier: int in [0, ALT]:
        var step := 25 if modifier == ALT else 100
        await _chord(KEY_UNDERSCORE, SUPER | SHIFT | modifier, KEY_MINUS)
        check(_native_frame_size(window) == initial - Vector2i(0, step),
            "Shift selects the height axis for a %d px decrease" % step)
        await _chord(KEY_PLUS, SUPER | SHIFT | modifier, KEY_EQUAL)
        check(_native_frame_size(window) == initial,
            "The physical Equal key with Shift restores %d px of height" % step)
    await _chord(KEY_HOME, SUPER | ALT)
    await _chord(KEY_MINUS)
    await _chord(KEY_MINUS, SUPER | SHIFT)
    await _chord(KEY_HOME)
    check(_native_frame_size(window) == initial - Vector2i(0, 100),
        "Saving and recalling width preserves the intervening height change")
    check(window.presented_frame() == window.target_frame() and window.floating == window.target_frame(),
        "Floating placement and the settled frame agree after keyboard resize")


func _niri_commands(first, second, third) -> void:
    var desk = game.desktop
    desk.focus(first.id)
    await _chord(KEY_L, SUPER | ALT)
    check(desk.layout_mode == "dwindle", "Reverse layout cycling selects Hyprland from Floating")
    await _chord(KEY_L, SUPER | ALT)
    check(desk.layout_mode == "niri" and first.visible and not third.visible,
        "Niri projects separate scrolling columns")
    await _chord(KEY_LEFT)
    check(desk.active == third.id and third.visible and desk.room().encloses(third.presented_frame()),
        "Wrapping left from the first window reveals the last Niri column")
    await _chord(KEY_J)
    var upper: Rect2 = second.target_frame()
    var lower: Rect2 = third.target_frame()
    check(upper.position.x == lower.position.x and upper.end.y < lower.position.y,
        "Super+J stacks the focused window beneath its neighbor in Niri")
    await _chord(KEY_UP)
    check(desk.active == second.id, "Super+Up focuses the upper Niri stack member")
    await _chord(KEY_DOWN)
    await _chord(KEY_EQUAL, SUPER | SHIFT)
    check(desk.active == third.id and third.target_frame().size.y > lower.size.y
        and second.target_frame().size.y < upper.size.y, "Shift resize redistributes height within the Niri stack")
    await _chord(KEY_J)
    check(third.target_frame().position.x > second.target_frame().position.x,
        "Super+J detaches the window into its own Niri column")
    await _chord(KEY_LEFT, SUPER | SHIFT)
    var moved: Rect2 = desk._strip_frames.get(third.get_instance_id(), Rect2())
    var neighbor: Rect2 = desk._strip_frames.get(second.get_instance_id(), Rect2())
    check(desk.active == third.id and moved.position.x < neighbor.position.x,
        "Super+Shift+Left moves the Niri column and keeps its focus")
    var before: Vector2i = _native_frame_size(third)
    await _chord(KEY_EQUAL)
    var unchanged: Rect2 = desk._strip_frames.get(second.get_instance_id(), Rect2())
    check(_native_frame_size(third).x == before.x + 100 and unchanged.size.x == neighbor.size.x,
        "Widening the focused Niri column preserves its neighbor's width")


func _workspace_commands(host: WindowClientHost, window) -> void:
    var desk = game.desktop
    var pages: Array[int] = []
    for key: int in range(KEY_1, KEY_9 + 1):
        await _chord(key)
        pages.append(desk.workspace)
    await _chord(KEY_0)
    pages.append(desk.workspace)
    check(pages == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10], "The number row addresses all ten workspaces")
    var tenth := game.hud.get_node_or_null("StatusWorkspace10") as Button
    check(tenth and tenth.button_pressed and _target(tenth), "The status bar marks Workspace 10 active")
    await _chord(KEY_1)
    await keyboard(KEY_2)
    var tenth_in_menu := game._menus.find_child("Workspace10", true, false) as Button
    if tenth_in_menu: await click(tenth_in_menu)
    check(desk.workspace == 10 and tenth and tenth.button_pressed,
        "The Workspace 10 button in Windows switches the active workspace")
    await keyboard(KEY_ESCAPE)
    await _chord(KEY_1)
    desk.focus(window.id)
    var token: String = host.feeds.info(window.slot).token
    await _chord(KEY_PARENRIGHT, SUPER | SHIFT, KEY_0)
    check(desk.workspace == 10 and window.workspace == 10 and window.visible and _tab(window.id)
        and host.feeds.active == window.slot and host.feeds.info(window.slot).token == token,
        "Super+Shift+0 moves the focused live window and follows it to Workspace 10")
    await _chord(KEY_1, SUPER | ALT | SHIFT)
    check(desk.workspace == 10 and window.workspace == 1 and not window.visible and not _tab(window.id)
        and desk.active.is_empty(), "Send moves the window and keeps the empty workspace selected")
    await _chord(KEY_TAB, SUPER | CTRL)
    var restore := _tab(window.id)
    check(desk.workspace == 1 and window.visible and restore, "The previous workspace reveals the moved app")
    if restore: await click(restore)
    check(host.feeds.active == window.slot and host.feeds.info(window.slot).token == token,
        "The app keeps its session when moved between workspaces")


func _window_transitions(host: WindowClientHost, window, neighbor) -> void:
    var desk = game.desktop
    desk.focus(window.id)
    var resting: Rect2 = window.target_frame()
    game.reduced_motion = false
    _shortcut_event(KEY_F, true, SUPER)
    _shortcut_event(KEY_F, false, SUPER)
    check(window.fullscreen and window.in_transition() and window.presented_frame() == resting
        and neighbor.visible and not neighbor.accepts_input(), "Fullscreen starts at the visible frame and blocks covered input")
    var advanced := await _wait_until(func():
        return window.presented_frame() != resting and window.presented_frame() != window.target_frame())
    check(advanced, "Fullscreen draws an intermediate frame")
    var intermediate: Rect2 = window.presented_frame()
    _shortcut_event(KEY_F, true, SUPER)
    _shortcut_event(KEY_F, false, SUPER)
    check(window.presented_frame().is_equal_approx(intermediate), "Reversing fullscreen starts from the current frame")
    var settled := await _settle_windows()
    check(settled and window.presented_frame() == resting and neighbor.accepts_input(), "Restore settles on the same window geometry")

    game.reduced_motion = true
    await _chord(KEY_F, SUPER | ALT)
    check(window.maximized and not window.in_transition() and window.presented_frame() == desk.room()
        and game.hud.visible, "Reduce motion maximizes immediately with the status controls available")
    await _chord(KEY_F, SUPER | ALT)
    check(not window.maximized and not window.in_transition() and window.presented_frame() == resting,
        "Maximize restores immediately to the floating placement with Reduce motion")
    await _chord(KEY_F)
    check(window.fullscreen and not window.in_transition() and window.presented_frame() == root.get_visible_rect()
        and not neighbor.visible and not game.hud.visible, "Reduce motion fills the entire output immediately")
    await _chord(KEY_F)
    await _chord(KEY_M)
    var tab := _tab(window.id)
    check(window.minimized and not window.visible and not window.in_transition() and tab and host.feeds.active != window.slot,
        "Reduce motion minimizes immediately and keeps the app's restore target")
    if tab: await click(tab)
    check(window.visible and not window.minimized and not window.in_transition() and window.presented_frame() == resting
        and host.feeds.active == window.slot, "The app tab restores the same client and frame immediately")
    var surface := window.client.get_child(0) as Surface
    await _live_resize(host, window, surface)
    await _cancel_resize(host, window, surface)
    await _rejected_resize(host, window, surface)
    await _programmatic_resize(host, window, surface)
    await _fixed_size_drag(host, neighbor)


func _client_pixels(surface: Surface) -> Vector2i:
    var density := Vector2(root.size) / root.get_visible_rect().size
    return Vector2i((surface.size * density).round())


func _fills_client(surface: Surface) -> bool:
    return surface.display.is_equal_approx(Rect2(Vector2.ZERO, surface.size))


func _live_resize(host: WindowClientHost, window, surface: Surface) -> void:
    var slot: int = window.slot
    var original: Rect2 = window.presented_frame()
    var original_pixels := _client_pixels(surface)
    var original_buffer := _sample_buffer(original_pixels)
    host.feeds.clients[slot].resizable = true
    host.publish(slot, original_buffer)
    host.configures.clear()
    host.buttons.clear()
    host.releases.clear()
    var start: Vector2 = original.position + original.size * .78
    var delta := Vector2(12., -original.size.y * .52).round()
    await _motion(start)
    _send_mouse(start, MOUSE_BUTTON_RIGHT, true, false, true)
    _send_motion(start + delta * .35, delta * .35, MOUSE_BUTTON_MASK_RIGHT, false, true)
    host.sample(slot)
    var first := _client_pixels(surface)
    check(game.desktop.resizing(window) and host.configures.size() == 1
        and host.configures.front().get("size") == first and surface.source.size == original_pixels
        and host.feeds.pending_resizes.get(slot, {}).get("pixels") == first,
        "A modifier drag sends its first native size while the previous buffer remains visible")

    # Deliver more pointer events before the guest commits anything.
    var previous := start + delta * .35
    var full_coverage := _fills_client(surface)
    for amount: float in [.4, .45, .5, .55, .6]:
        var point := start + delta * amount
        _send_motion(point, point - previous, MOUSE_BUTTON_MASK_RIGHT, false, true)
        host.sample(slot)
        full_coverage = full_coverage and _fills_client(surface)
        previous = point
    var latest := _client_pixels(surface)
    host.publish(slot, original_buffer)
    check(full_coverage and host.configures.size() == 1 and surface.source.size == original_pixels
        and host.feeds.pending_resizes.get(slot, {}).get("pixels") == first
        and host.projection_texture(slot) == original_buffer,
        "The frame stays covered through a pointer burst and an older upload cannot acknowledge the pending size")

    var first_buffer := _sample_buffer(first)
    host.publish(slot, first_buffer)
    check(surface.source.size == first and _fills_client(surface) and game.desktop.resizing(window)
        and host.projection_texture(slot) == first_buffer,
        "A committed guest buffer replaces the displayed content while the button is still held")
    var sent := await _wait_until(func():
        host.sample(slot)
        return host.configures.size() >= 2)
    check(sent and host.configures[1].get("size") == latest
        and host.configures[1].at - host.configures[0].at >= Surface.LIVE_RESIZE_MS,
        "The next live request coalesces pointer motion at the Wayland resize cadence")

    # Withhold the acknowledgement. A stalled client must still receive a
    # newer live size, with more backpressure than an acknowledging client.
    var edge := start + delta * .8
    _send_motion(edge, edge - previous, MOUSE_BUTTON_MASK_RIGHT, false, true)
    var stalled_size := _client_pixels(surface)
    var after_stall := await _wait_until(func():
        host.sample(slot)
        return host.configures.size() >= 3)
    check(after_stall and host.configures[2].get("size") == stalled_size
        and host.configures[2].at - host.configures[1].at >= Surface.RESIZE_STALL_MS
        and surface.source.size == first and _fills_client(surface),
        "A slow guest receives the newest live size after backpressure without uncovering the frame")

    # A different final pointer position and a released modifier must still
    # settle immediately, even just after the last in-drag request.
    _send_mouse(start + delta, MOUSE_BUTTON_RIGHT, false)
    host.sample(slot)
    var settled: Rect2 = window.presented_frame()
    var final := _client_pixels(surface)
    check(final != stalled_size and settled == window.floating and settled == window.target_frame()
        and host.configures.size() == 4 and host.configures.back().get("size") == final
        and not game.desktop.resizing(window) and host.buttons.is_empty() and host.releases.is_empty(),
        "Release supersedes the slow request with the exact final size and consumes the modifier gesture")
    host.publish(slot, _sample_buffer(stalled_size))
    check(host.feeds.pending_resizes.get(slot, {}).get("pixels") == final and _fills_client(surface)
        and surface.source.size == stalled_size,
        "A late intermediate buffer stays visible without displacing the final configure")
    check(await _click_guest_edge(host, surface, stalled_size), "A click during final settle uses the visible older buffer coordinates")
    host.publish(slot, _sample_buffer(final))
    check(not host.feeds.pending_resizes.has(slot) and host.configures.size() == 4
        and surface.source.size == final and _fills_client(surface)
        and surface.get_global_rect().is_equal_approx(window.client.get_global_rect())
        and settled.size.aspect() > original.size.aspect() * 1.6,
        "The final guest buffer settles at the strongly changed aspect without an extra configure")
    check(await _click_guest_edge(host, surface, final), "A click near the resized edge reaches the same guest pixels as the drawn buffer")


func _click_guest_edge(host: WindowClientHost, surface: Surface, buffer: Vector2i) -> bool:
    if not _fills_client(surface): return false
    var portion := Vector2(.04, .91)
    var point := surface.get_global_transform_with_canvas() * (surface.display.size * portion)
    host.pointer_pixels.clear()
    await hit(point, MOUSE_BUTTON_LEFT, true)
    var pixel := Vector2i((Vector2(buffer) * portion).floor())
    return host.pointer_pixels == [pixel, pixel]


func _cancel_resize(host: WindowClientHost, window, surface: Surface) -> void:
    var slot: int = window.slot
    var original: Rect2 = window.presented_frame()
    var original_pixels := _client_pixels(surface)
    var start := original.position + original.size * .78
    var delta := Vector2(-46., 73.)
    host.configures.clear()
    host.buttons.clear()
    host.releases.clear()
    # Keep the previous final configure outside the live interval.
    await _motion(start)
    var begin := Time.get_ticks_msec()
    await _wait_until(func(): return Time.get_ticks_msec() - begin >= Surface.LIVE_RESIZE_MS)
    _send_mouse(start, MOUSE_BUTTON_RIGHT, true, false, true)
    _send_motion(start + delta, delta, MOUSE_BUTTON_MASK_RIGHT, false, true)
    host.sample(slot)
    var changed := _client_pixels(surface)
    check(changed != original_pixels and host.feeds.pending_resizes.get(slot, {}).get("pixels") == changed,
        "Cancel has a different in-flight native resize to supersede")
    await keyboard(KEY_ESCAPE)
    host.sample(slot)
    _send_mouse(start + delta, MOUSE_BUTTON_RIGHT, false)
    await process_frame
    check(window.presented_frame() == original and window.floating == original and not game.desktop.resizing(window)
        and surface.source.size == original_pixels and host.configures.size() == 2
        and host.feeds.pending_resizes.get(slot, {}).get("pixels") == original_pixels
        and host.buttons.is_empty() and host.releases.is_empty(),
        "Escape restores the exact initial frame and requests its size even while that buffer is displayed")
    host.publish(slot, _sample_buffer(changed))
    check(host.feeds.pending_resizes.get(slot, {}).get("pixels") == original_pixels and _fills_client(surface),
        "The abandoned configure cannot acknowledge the rollback")
    host.publish(slot, _sample_buffer(original_pixels))


func _rejected_resize(host: WindowClientHost, window, surface: Surface) -> void:
    var slot: int = window.slot
    var start: Vector2 = window.presented_frame().end - Vector2.ONE
    var delta := Vector2(-44., 49.)
    host.configures.clear()
    host.reject_resize = true
    await _motion(start)
    _send_mouse(start, MOUSE_BUTTON_LEFT, true)
    _send_motion(start + delta, delta, MOUSE_BUTTON_MASK_LEFT, false, false)
    var rejected := _client_pixels(surface)
    var sent := await _wait_until(func():
        host.sample(slot)
        return not host.configures.is_empty())
    var attempted_at := Time.get_ticks_msec()
    await _wait_until(func():
        host.sample(slot)
        return Time.get_ticks_msec() - attempted_at > Surface.RESIZE_STALL_MS)
    check(sent and host.configures.size() == 1 and host.configures.front().get("size") == rejected
        and not host.feeds.pending_resizes.has(slot) and surface.source.size != rejected and _fills_client(surface),
        "A rejected configure keeps the frame covered and does not repeat while the edge is held still")
    host.reject_resize = false
    _send_mouse(start + delta, MOUSE_BUTTON_LEFT, false)
    host.sample(slot)
    check(host.configures.size() == 2 and host.configures.back().get("size") == rejected
        and host.feeds.pending_resizes.get(slot, {}).get("pixels") == rejected,
        "An ordinary edge-drag release retries the exact size after the live configure was rejected")
    host.publish(slot, _sample_buffer(rejected))


func _fixed_size_drag(host: WindowClientHost, window) -> void:
    var desk = game.desktop
    desk.focus(window.id)
    var slot: int = window.slot
    var surface := window.client.get_child(0) as Surface
    var info := host.feeds.info(slot)
    info.calculator = true
    host.publish(slot, _sample_buffer(Vector2i(480, 270)))
    host.configures.clear()
    var rect: Rect2 = window.presented_frame()
    var start := rect.end - Vector2.ONE
    var delta := Vector2(-rect.size.x * .52, 28.).round()
    await _motion(start)
    _send_mouse(start, MOUSE_BUTTON_LEFT, true)
    _send_motion(start + delta, delta, MOUSE_BUTTON_MASK_LEFT, false, false)
    host.sample(slot)
    var source := surface.source
    var portion := Vector2(.18, .76)
    var expected := source.position + Vector2i((Vector2(source.size) * portion).floor())
    check(desk.resizing(window) and window.presented_frame().size != rect.size and host.configures.is_empty()
        and source.position == Vector2i(3, 32) and not _fills_client(surface)
        and absf(surface.display.size.aspect() - Vector2(source.size).aspect()) < .02
        and surface.pixel(surface.display.position + surface.display.size * portion) == expected,
        "Fixed-size clients keep their cropped aspect and pixel mapping when their frame resizes")
    _send_mouse(start + delta, MOUSE_BUTTON_LEFT, false)
    host.sample(slot)
    check(host.configures.is_empty(), "Releasing the fixed-size frame leaves the native buffer unchanged")
    info.erase("calculator")
    host.sample(slot)


func _programmatic_resize(host: WindowClientHost, window, surface: Surface) -> void:
    var slot: int = window.slot
    var original: Rect2 = window.presented_frame()
    host.configures.clear()
    game.reduced_motion = false
    await _chord(KEY_F, SUPER | ALT)
    var covered: Array[bool] = []
    var settled := await _wait_until(func():
        host.sample(slot)
        covered.append(_fills_client(surface))
        return not window.in_transition())
    var destination := _client_pixels(surface)
    check(settled and covered.all(func(value): return value) and window.presented_frame() == game.desktop.room()
        and host.configures.size() == 1 and host.configures.front().get("size") == destination,
        "Animated maximize requests just the logical destination size")
    host.publish(slot, _sample_buffer(destination))
    host.configures.clear()
    await _chord(KEY_F, SUPER | ALT)
    var restored := await _wait_until(func():
        host.sample(slot)
        return not window.in_transition())
    var original_pixels := _client_pixels(surface)
    check(restored and window.presented_frame() == original and _fills_client(surface)
        and host.configures.size() == 1 and host.configures.front().get("size") == original_pixels,
        "Animated restore requests the original client size once")
    host.publish(slot, _sample_buffer(original_pixels))
    game.reduced_motion = true


func _live_tiles(host: WindowClientHost, windows: Array) -> void:
    var desk = game.desktop
    for mode: String in ["tiled", "dwindle", "niri"]:
        desk.set_layout_mode(mode)
        desk.focus(windows[0].id)
        await process_frame
        var frames := windows.filter(func(window): return window.accepts_input())
        var before := {}
        for window in frames:
            var slot: int = window.slot
            var surface := window.client.get_child(0) as Surface
            before[slot] = window.presented_frame()
            host.feeds.clients[slot].resizable = true
            host.publish(slot, _sample_buffer(_client_pixels(surface)))
        await _tile_drag(host, mode, frames, before)
    desk.set_layout_mode("floating")


func _tile_drag(host: WindowClientHost, mode: String, frames: Array, before: Dictionary) -> void:
    var desk = game.desktop
    var scroll := mode == "niri"
    var index := 1 if mode == "dwindle" else 0
    var divider := desk._dividers[index] as Control if not scroll and index < desk._dividers.size() else null
    var available := frames.size() >= 2 if scroll else divider != null and divider.visible
    check(available, "%s exposes a live resize target" % mode.capitalize())
    if not available: return
    var first: Rect2 = before[frames.front().slot]
    var start := first.position + first.size * Vector2(.75, .55) if scroll else divider.get_global_rect().get_center()
    var horizontal := scroll or divider.mouse_default_cursor_shape == Control.CURSOR_HSIZE
    var delta := Vector2(38., 0.) if horizontal else Vector2(0., 38.)
    var button := MOUSE_BUTTON_RIGHT if scroll else MOUSE_BUTTON_LEFT
    var original_divider := divider.position if divider else Vector2.ZERO
    var layout_saves: Array[String] = []
    var on_layout := func(_page: int, name: String, _ratio: float): layout_saves.append(name)
    desk.layout_changed.connect(on_layout)
    host.configures.clear()
    host.buttons.clear()
    host.releases.clear()
    await _motion(start)
    var ready_at := Time.get_ticks_msec() + Surface.LIVE_RESIZE_MS
    await _wait_until(func(): return Time.get_ticks_msec() >= ready_at)
    _send_mouse(start, button, true, false, scroll)
    _send_motion(start + delta, delta, _button_mask(button), false, scroll)

    var during := {}
    var resized: Array[int] = []
    var routing_matches := true
    for window in frames:
        var slot: int = window.slot
        host.sample(slot)
        var visible: Rect2 = window.presented_frame()
        during[slot] = visible
        var changes_size: bool = visible.size != before[slot].size
        if changes_size: resized.append(slot)
        routing_matches = routing_matches and desk.resizing(window) == changes_size
    var requests := host.configures.map(func(entry): return entry.slot)
    var expected := 1 if scroll else (2 if mode == "dwindle" else 3)
    check(routing_matches and resized.size() == expected and requests == resized and layout_saves.is_empty()
        and (not divider or divider.position != original_divider),
        "%s previews only affected client sizes before committing the split" % mode.capitalize())
    if scroll:
        var next: int = frames[1].slot
        check(during[next].position.x > before[next].position.x and during[next].size == before[next].size,
            "Niri moves the adjacent column without resizing its client")
    var cancel := mode == "dwindle"
    if cancel: await keyboard(KEY_ESCAPE)
    _send_mouse(start + delta, button, false)
    var settled := true
    for window in frames:
        var slot: int = window.slot
        host.sample(slot)
        settled = settled and window.presented_frame() == (before if cancel else during)[slot] and not desk.resizing(window)
    var saves := [] if cancel or scroll else [mode]
    check(settled and layout_saves == saves and host.configures.size() == resized.size() * (2 if cancel else 1)
        and host.buttons.is_empty() and host.releases.is_empty(),
        "%s ends capture at the exact window geometry without a redundant send" % mode.capitalize())
    if cancel:
        var restored := true
        for window in frames:
            if window.slot not in resized: continue
            var surface := window.client.get_child(0) as Surface
            restored = restored and host.feeds.pending_resizes.get(window.slot, {}).get("pixels") == _client_pixels(surface)
        check(restored and divider.position == original_divider, "Cancel restores the nested divider and original native client sizes")
    desk.layout_changed.disconnect(on_layout)
    for window in frames:
        var surface := window.client.get_child(0) as Surface
        if window.slot in resized: host.publish(window.slot, _sample_buffer(_client_pixels(surface)))


func _app_window_settings(window) -> void:
    var desk = game.desktop
    desk.set_layout_mode("dwindle")
    game.action("settings")
    var settings = desk.frame("settings")
    await process_frame
    check(settings and settings.visible, "Settings opens as a Sandbox window")
    if not settings or not await _tap(settings, "AppWindows"): return
    var ids := ["ShowTitleBar", "ShowBorder", "BorderWidth", "CornerRadius", "BorderColor", "ShowShadow",
        "ShadowSize", "ShadowOpacity", "ShadowQuality", "SnapWindows", "SnapDistance", "TileGap", "Margin"]
    check(ids.all(func(id): return settings.find_child(id, true, false) != null),
        "App Windows presents the shared appearance and tiling settings")
    var title := settings.find_child("ShowTitleBar", true, false) as Button
    var shadow := settings.find_child("ShowShadow", true, false) as Button
    var quality := settings.find_child("ShadowQuality", true, false) as OptionButton
    var border := settings.find_child("BorderWidth", true, false) as HSlider
    var gap := settings.find_child("TileGap", true, false) as HSlider
    var margin := settings.find_child("Margin", true, false) as HSlider
    if not (title and shadow and quality and border and gap and margin): return
    check(title.has_focus() and window._appearance.header == 0., "App Windows jumps to the title-bar control")
    var room: Rect2 = desk.room()
    var old_gap: float = gap.value
    await click(title)
    await _reveal(shadow)
    await click(shadow)
    await _reveal(quality)
    await click(quality)
    await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    for slider: HSlider in [border, gap, margin]:
        await _reveal(slider)
        slider.grab_focus()
        await keyboard(KEY_RIGHT)
    var applied := await _wait_until(func():
        return Config.number("desktop.layout", "tile_gap_px", 0., 0., 48.) == old_gap + 1.)
    var data := StockData.new()
    data.load_profile()
    var values := {}
    for path: String in ["desktop.windows.show_title_bar", "desktop.windows.show_shadow", "desktop.windows.shadow_quality",
            "desktop.windows.border_width_px", "desktop.layout.tile_gap_px", "desktop.layout.margin_px"]:
        if data.fields.has(path): values[path] = data.value(data.fields[path])
    var profile_patch: String = game._interface_path.get_base_dir().path_join(Config.STOCK_PATCH)
    check(applied and Config.active().profile_patch == profile_patch and data.problem.is_empty() and data.current_profile()
        and values.get("desktop.windows.show_title_bar") == true and values.get("desktop.windows.show_shadow") == true
        and values.get("desktop.windows.shadow_quality") == "high" and values.get("desktop.windows.border_width_px") == 5.0
        and values.get("desktop.layout.tile_gap_px") == old_gap + 1. and values.get("desktop.layout.margin_px") == 11.0,
        "App Windows saves the selected values through Stock settings in the sandbox profile")
    var left: Rect2 = window.target_frame()
    var right: Rect2 = settings.target_frame()
    var density := Vector2(root.size) / root.get_visible_rect().size
    check(window._appearance.header > 0. and window._appearance.border == 5.
        and window._appearance._shadow.visible and window._appearance.settings.shadow_quality == "high"
        and desk.room().position.x > room.position.x and absf((right.position.x - left.end.x) * density.x - gap.value) < 1.1,
        "Open windows apply the saved chrome, shadow and workspace spacing")
    await _custom_border(settings, window)
    desk.close_window("settings")


func _custom_border(settings, window) -> void:
    var color := settings.find_child("BorderColor", true, false) as OptionButton
    if not color: return
    await _reveal(color)
    await click(color)
    await keyboard(KEY_END)
    await keyboard(KEY_ENTER)
    var value := settings.find_child("BorderColorValue", true, false) as LineEdit
    check(value and value.is_visible_in_tree() and color.selected == 2, "Custom opens the border color field")
    if not value: return
    await _reveal(value)
    value.grab_focus()
    value.text = "#5b769a"
    value.text_changed.emit(value.text)
    await keyboard(KEY_ENTER)
    var applied := await _wait_until(func(): return window._appearance.settings.border_color == Color("#5b769a"))
    var data := StockData.new()
    data.load_profile()
    var path := "desktop.windows.border_color"
    check(applied and data.fields.has(path) and data.value(data.fields[path]) == "#5b769a",
        "A custom border color updates the open app and persists in its sandbox profile")
