extends "res://qa/ui_test.gd"
## Exercise the standalone scene without launching external apps. Pass
## -- --white-sandbox to reach that scene through the normal player launcher.
const Sandbox := preload("res://sandbox/sandbox.gd")
const SCENE := "res://sandbox/sandbox.tscn"
const U := preload("res://ui/paint.gd")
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
        await _interface()
        await _keyboard_focus()
        await _status_bar()
        await _camera()
        await _movement()
        await _windows()
        game.queue_free()
        await process_frame
    check(saved == _saves(profile), "Opening, using and leaving the sandbox preserves island saves")
    print("QA checks ", checks, " issues ", failures)
    quit(1 if failures else 0)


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
    await keyboard(KEY_B)
    await keyboard(KEY_I)
    var buttons: Array = game.hud.find_children("*", "Button", true, false)
    check(not game.panel and game.desktop.windows().is_empty() and not game.get("builder") and not game.get("db")
        and buttons.filter(func(b): return b.is_visible_in_tree()).size() == ACTIONS.size() + STATUS.size(),
        "Builder and Pockets shortcuts have no island session or menus to open")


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
    var at: Vector3 = game.pilot.global_position
    var bar: Rect2 = game.hud.get_node("StatusBar").get_global_rect()
    await hit(bar.get_center())
    await hit(bar.get_center(), MOUSE_BUTTON_WHEEL_UP)
    check(bar.position == Vector2.ZERO and bar.size.x == root.get_visible_rect().size.x
        and not game.navigation.moving and is_equal_approx(game.navigation.zoom, 1.),
        "The status bar spans the screen and shields the field from clicks and scrolling")
    await click(game.hud.get_node("StatusWorkspace3"))
    check(desk.workspace == 3 and game.hud.get_node("StatusWorkspace3").button_pressed
        and not game.hud.get_node("StatusWorkspace1").button_pressed, "The bar selects the active workspace")
    await click(game.hud.get_node("StatusWorkspace1"))
    await _system()
    await _calendar()
    await click(game.hud.get_node("Help"))
    var controls = desk.frame("controls")
    check(controls and controls.visible and desk.workspace == 1 and game.pilot.global_position.is_equal_approx(at),
        "Help opens Controls and clicks on the bar never send the pilot walking")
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
    var motion := _setting(L10n.text("Reduce motion"))
    var full := _setting(L10n.text("Full screen"))
    check(game.panel == "system" and motion and full, "The System panel shows both display controls")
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
    await keyboard(KEY_ESCAPE)
    game.tray._windows = layout
    check(not game.panel, "Escape dismisses System")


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
    var pilot: Vector3 = game.pilot.global_position
    var torso: Vector2 = game.camera.unproject_position(pilot + Vector3.UP * 1.05)
    var face: Vector2 = game.camera.unproject_position(pilot + Vector3.UP * 1.72)
    check(room.encloses(left) and room.encloses(right) and room.has_point(torso) and room.has_point(face)
        and left.end.x < minf(torso.x, face.x) and right.position.x > maxf(torso.x, face.x),
        "Navigation and Controls keep the pilot's face and torso clear at " + str(root.size))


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
    var at: Vector3 = game.pilot.global_position
    await keyboard(KEY_Q)
    var left: float = nav.yaw
    check(is_equal_approx(absf(angle_difference(yaw, left)), PI / 4.), "Q rotates the view by 45 degrees")
    await keyboard(KEY_R)
    check(is_zero_approx(angle_difference(nav.yaw, yaw)), "R reverses the turn")
    await keyboard(KEY_6)
    check(is_zero_approx(angle_difference(nav.yaw, left)), "6 turns left like Q")
    await keyboard(KEY_7)
    check(is_zero_approx(angle_difference(nav.yaw, yaw)), "7 turns right like R")
    await hit(root.get_visible_rect().get_center(), MOUSE_BUTTON_WHEEL_UP)
    check(nav.zoom > 1., "Scroll up zooms in over the field")
    for i in 7: await keyboard(KEY_PLUS)
    check(is_equal_approx(nav.zoom, 1.6), "Keyboard zoom stops at 160 percent")
    for i in 12: await keyboard(KEY_MINUS)
    check(is_equal_approx(nav.zoom, .5), "Keyboard zoom stops at 50 percent")
    await keyboard(KEY_Q)
    await keyboard(KEY_HOME)
    check(is_equal_approx(nav.zoom, 1.) and is_zero_approx(angle_difference(nav.yaw, yaw)),
        "Home restores the default view")
    await click(game.hud.get_node("Left"))
    await keyboard(KEY_8)
    check(is_zero_approx(angle_difference(nav.yaw, yaw)) and game.pilot.global_position.is_equal_approx(at),
        "Center restores the view and camera actions never move the pilot")


func _key(key: Key, down: bool, shift := false, echo := false) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.physical_keycode = key
    event.pressed = down
    event.echo = echo
    event.shift_pressed = shift
    if down and key < 128: event.unicode = key
    root.push_input(event, true)


func _walk(key: Key, run := false) -> Vector3:
    var start: Vector3 = game.pilot.global_position
    if run: _key(KEY_SHIFT, true, true)
    _key(key, true, run)
    await create_timer(.4).timeout
    _key(key, false, run)
    if run: _key(KEY_SHIFT, false, false)
    await create_timer(.2).timeout
    return game.pilot.global_position - start


func _drag(from: Vector2, to: Vector2, hold := .0) -> void:
    for down in [true, false]:
        var point := from if down else to
        var motion := InputEventMouseMotion.new()
        motion.position = point
        motion.global_position = point
        if not down:
            motion.relative = to - from
            motion.button_mask = MOUSE_BUTTON_MASK_LEFT
        root.push_input(motion, true)
        await process_frame
        var button := InputEventMouseButton.new()
        button.position = point
        button.global_position = point
        button.button_index = MOUSE_BUTTON_LEFT
        button.pressed = down
        button.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
        root.push_input(button, true)
        await process_frame
        if down and hold: await create_timer(hold).timeout


func _movement() -> void:
    await keyboard(KEY_Q)
    await create_timer(.38).timeout
    var walk := await _walk(KEY_D)
    var run := await _walk(KEY_LEFT, true)
    var right: Vector3 = game.camera.global_basis.x
    check(walk.normalized().dot(right) > .98 and walk.length() > .5 and run.dot(right) < -walk.length() * 1.2,
        "After rotating, D walks screen-right and Shift with the left arrow runs farther in the opposite direction")
    var start: Vector3 = game.pilot.global_position
    var target := start + right * 1.7
    await hit(game.camera.unproject_position(target))
    check(game.navigation.moving and game.navigation.destination.distance_to(target) < .15,
        "Clicking the field picks the ground under the pointer")
    await _settle()
    check(not game.navigation.moving and game.pilot.global_position.distance_to(target) < .2,
        "The pilot reaches the selected spot and stops")
    var center: Vector2 = game.camera.unproject_position(game.pilot.global_position)
    await _drag(center + Vector2(180, 0), center - Vector2(180, 0), .28)
    check(game.navigation.moving and (game.navigation.destination - game.pilot.global_position).dot(right) < -.2,
        "Holding and steering replaces the original destination")
    await keyboard(KEY_ESCAPE)
    check(not game.navigation.moving, "Escape cancels the walk")
    await create_timer(.2).timeout


func _settle() -> void:
    var deadline := Time.get_ticks_msec() + 3000
    while game.navigation.moving and Time.get_ticks_msec() < deadline: await process_frame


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
    _key(KEY_W, true)
    await create_timer(.18).timeout
    var walking: bool = game.navigation.speed > 0.
    await click(game.hud.get_node("Apps"))
    _key(KEY_W, false)
    var at: Vector3 = game.pilot.global_position
    check(game.panel == "apps" and walking and is_zero_approx(game.navigation.speed),
        "Opening Apps stops a walk in progress")
    var movement := await _walk(KEY_D)
    _key(KEY_2, true)
    _key(KEY_2, false)
    var search := game.find_child("SearchApps", true, false) as LineEdit
    check(search and search.text.to_lower() == "d2" and game.panel == "apps" and movement.is_zero_approx(),
        "The search field receives letters and digits without moving or switching panels")
    await keyboard(KEY_ESCAPE)
    await create_timer(.2).timeout
    check(not game.panel and game.pilot.global_position.is_equal_approx(at),
        "Escape dismisses the launcher and released movement keys stay released")
    await keyboard(KEY_1)
    if not await _tap(game, "Navigation"): return
    var window = desk.frame("navigation")
    check(window and window.visible and not game.panel and desk.active == "navigation",
        "1 opens Apps and Navigation launches in a focused window")
    if not window: return
    _key(KEY_D, true)
    await create_timer(.18).timeout
    check(desk.focused() and game.pilot.global_position.is_equal_approx(at), "A focused tool owns walking keys")
    await keyboard(KEY_ESCAPE)
    _key(KEY_D, true, false, true)
    await create_timer(.18).timeout
    _key(KEY_D, false)
    check(not desk.focused() and window.visible and game.pilot.global_position.is_equal_approx(at),
        "Escape releases window focus without turning a held key repeat into a walk")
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
        and game.pilot.global_position.is_equal_approx(at) and not game.navigation.moving,
        "Restoring, scrolling and dragging windows never steer or zoom the world")
    await _tap(window, L10n.text("Zoom in"))
    check(game.navigation.zoom > zoom, "A Navigation button controls the world camera")
    await _tap(window, L10n.text("Walk to start"))
    await _settle()
    check(game.pilot.global_position.length() < .1 and not game.navigation.moving,
        "Walk to start brings the pilot back to the origin")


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
    check("Shift" in keys and "Q / R" in keys and "F1" in keys,
        "Controls documents movement, camera and help shortcuts")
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
    var at: Vector3 = game.pilot.global_position
    await keyboard(KEY_END)
    var end := page.scroll_vertical
    check(end > 0 and absf(end - (bar.max_value - bar.page)) < 1., "End reaches the last Controls shortcut")
    await keyboard(KEY_PAGEUP)
    var previous := page.scroll_vertical
    await keyboard(KEY_DOWN)
    check(previous < end and page.scroll_vertical > previous, "Page Up and the Down arrow scroll the focused Controls list")
    await keyboard(KEY_HOME)
    check(page.scroll_vertical == 0 and game.pilot.global_position.is_equal_approx(at)
        and game.navigation.zoom == zoom and game.navigation.yaw == yaw,
        "Home returns to the top of Controls without moving the camera or pilot")
