extends "res://qa/linux_workspace.gd"
## Use actual game controls, native clients and the game viewport exclusively.
## All screenshots here are of disposable test accounts and a local fixture.
const DockPaint := preload("res://ui/paint.gd")
var space

func _event(code: int, down: bool, mask: int, letter := 0, location := KEY_LOCATION_UNSPECIFIED) -> void:
    var event := InputEventKey.new()
    event.pressed = down
    event.keycode = code
    event.physical_keycode = code
    event.meta_pressed = mask & KEY_MASK_META != 0
    event.shift_pressed = mask & KEY_MASK_SHIFT != 0
    event.ctrl_pressed = mask & KEY_MASK_CTRL != 0
    event.alt_pressed = mask & KEY_MASK_ALT != 0
    event.unicode = letter
    event.location = location
    root.push_input(event,true)


func type_query(query: String) -> void:
    for i in query.length():
        var code := query.to_upper().unicode_at(i)
        _event(code,true,0,query.unicode_at(i))
        _event(code,false,0)
        await process_frame
    await pause(.16)


func tap_named(parent: Node, key: String) -> bool:
    await pause(.12)
    var target: Control = parent.find_child(key, true, false)
    if not target or not target.is_visible_in_tree():
        check(false, "Visible control " + key)
        return false
    await click(target)
    await pause(.24)
    return true

func check_compact_agent(slot: int) -> void:
    var view = space.views[slot]
    var room: Rect2 = space.room()
    var frame: Rect2 = view.bounds
    var client: Rect2 = view.display_rect
    var content: Rect2 = view.content_area(frame)
    check(frame == view.allocated and frame.size == (room.size * Vector2(.8,.92)).round()
        and frame.get_center().distance_to(room.get_center()) <= 1.,
        "The agent keeps its centered frame at 80% of the workspace width")
    var native := Vector2(view.source.size).max(Vector2.ONE)
    var fit := minf(1., minf(content.size.x / native.x, content.size.y / native.y))
    check(view.source.has_area() and content.encloses(client) and client.size == (native * fit).round()
        and client.get_center().distance_to(content.get_center()) <= 1.,
        "The entire app buffer fits the agent frame at its original aspect ratio")
    var pixel: Vector2i = view.source.get_center()
    check(view.hit(view.point_for(Vector2(pixel))).get("pixel") == pixel,
        "Pointer input maps back to the displayed native pixels")

func wait_agent_buffer(slot: int) -> void:
    var view = space.views[slot]
    var target := Vector2i(view.content_area(view.allocated).size)
    var deadline := Time.get_ticks_msec() + 4000
    while view.source.size != target and Time.get_ticks_msec() < deadline:
        await process_frame
    check(view.source.size == target and view.display_rect.size == Vector2(target),
        "The agent renders natively at the full content size")

func choose_layout(button: String) -> bool:
    if not await tap_named(space,"WindowOptions"): return false
    if not await tap_named(space,button): return false
    check(not is_instance_valid(space.dock.menu),"Choosing a layout closes the menu")
    return true

func check_dock(web: int) -> bool:
    var bar: Control = space.dock.bar
    var layout := bar.find_child("WindowOptions", true, false) as Button
    var island := bar.find_child("ReturnIsland",true,false) as Button
    check(island and island.accessibility_name.ends_with(space.keys.prefix_hint("back","Shift + Esc")),
        "The island badge shows the full desktop return shortcut")
    check(bar.size.y <= DockPaint.px(DockPaint.ROW_MD) and bar.size.x <= root.get_visible_rect().size.x * space.dock.MAX_WIDTH_FRACTION
        and layout and layout.text.is_empty() and layout.accessibility_name.begins_with("Window layout") and not bar.find_child("TileWindows", true, false),
        "One app leaves room for more tasks and the Layout icon opens a menu")
    var task := bar.find_child("Window%d" % web, true, false) as Button
    check(task and task.get_theme_stylebox("hover") != task.get_theme_stylebox("normal") and
        task.get_theme_stylebox("hover").get_minimum_size() == task.get_theme_stylebox("normal").get_minimum_size() and
        task.get_theme_stylebox("focus") != task.get_theme_stylebox("normal"),
        "App hover tints in place and keyboard focus retains its own outline")
    if not await tap_named(space,"WindowOptions"): return false
    check(space.dock.menu_has_focus() and root.gui_get_focus_owner().name == space.dock.LayoutPicker.CHOICES[space.layout_name][0],
        "Layout opens with the current layout focused")
    await keyboard(KEY_ESCAPE)
    check(not space.dock.menu and layout.has_focus(),"Escape returns keyboard focus to Layout")
    task.grab_focus()
    await keyboard(KEY_F10,false,true)
    check(space.dock.menu_has_focus() and space.dock.menu.has_meta("task_slot"),
        "Shift + F10 on an app focuses its window actions")
    await keyboard(KEY_ESCAPE)
    check(not space.dock.menu and task.has_focus(),"Escape returns keyboard focus to the running app button")
    var workspace := space.dock.active_workspace_button() as Button
    check(workspace and workspace.icon,"The active workspace shows its options chevron")
    if not await tap_named(space,"WindowOptions"): return false
    await shot("window-layout")
    if not await tap_named(space,"FloatWindows"): return false
    if not await tap_named(space,"Workspace%d" % space.pages.current()): return false
    if not await tap_named(space,"WorkFocus"): return false
    check(game.work_focus.active and feeds.active == web,"Focus from the menu keeps the app active")
    if not space.dock.status.windows_host():
        if not await tap_named(space,"DockWifi"): return false
        check(game.mode == "connections" and game.work_focus.active,"Wi-Fi keeps the island paused in Focus mode")
        game.back()
        await pause(.45)
        check(space.showing and feeds.active == web and game.work_focus.active,
            "Back from Wi-Fi restores the same focused app")
    if not await tap_named(space,"Workspace%d" % space.pages.current()): return false
    if not await tap_named(space,"WindowSettings"): return false
    if not await tap_named(game.ui,"DefaultTiled"): return false
    check(space.layout_for(computer_profile("shore")) == "floating" and space.layout_for(computer_profile("cove")) == "tiled",
        "A new default applies only to desks without a saved layout")
    if not await tap_named(game.ui,"UseDefaultLayout"): return false
    check(space.follows_default and space.layout_name == "tiled","The current desk can rejoin the default")
    space.set_ratio(.5)
    if not await tap_named(game.ui,"DefaultDwindle"): return false
    check(space.layout_name == "dwindle" and space.layout_for(computer_profile("shore")) == "dwindle",
        "Saving a split ratio preserves layout inheritance")
    if not await tap_named(game.ui,"DoneWindowSettings"): return false
    check(feeds.active == web and space.showing and game.work_focus.active,"Settings returns to the focused app")
    var deadline := Time.get_ticks_msec() + 1800
    while space.dock.bar.phase > 0. and Time.get_ticks_msec() < deadline:
        await process_frame
    if not await tap_named(space,"ExitFocus"): return false
    check(not game.work_focus.active and feeds.active == web,"The moon resumes the island in one click")
    return true

func ready_slot(kind: String, computer: String) -> int:
    var deadline := Time.get_ticks_msec() + 16000
    while Time.get_ticks_msec() < deadline:
        var slot: int = desk.selected
        var info: Dictionary = feeds.info(slot)
        if info.get("kind") == kind and space.belongs(info,computer) and info.get("state") == "live" and feeds.active == slot and feeds.texture(slot):
            await pause(.45)
            return slot
        await pause(.05)
    var current: Dictionary = feeds.info(desk.selected)
    print("Window readiness timeout for ", kind, " selected=", desk.selected, " active=", feeds.active,
        " client=", current.get("kind", ""), " state=", current.get("state", ""), " owner_match=", space.belongs(current,computer),
        " texture=", feeds.texture(desk.selected) != null if desk.selected >= 0 else false, " mode=", game.mode)
    check(false,"Focused " + kind + " belongs to " + computer)
    return -1

func exercise():
    output = OS.get_environment("NOOKEN_WORKSPACE_QA").replace("\\","/")
    if not OS.is_debug_build() or not preload("res://desktop/platform.gd").wayland() \
            or not output.is_absolute_path() or not output.get_file().begins_with("workspace.") \
            or not FileAccess.file_exists(output.path_join("firefox/user.js")) or DirAccess.dir_exists_absolute(output.path_join("island")):
        quit(2)
        return
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    if "workspace" in desk: space = desk.workspace
    check(space != null, "Window manager installed on Wayland")
    if space: await run_desks()
    for slot in feeds.clients: feeds.close_app(slot)
    await pause(1.)
    await done()

func check_floating_dock_size(id: int) -> void:
    var task := "Window" + str(id)
    var selected: int = desk.selected
    if selected != id and not await tap_named(space, task): return
    var view = space.views[id]
    var screen = desk.screens[id]
    var original: Vector2 = view.bounds.size
    var corner: Vector2 = view.bounds.end + Vector2(3., 3.)
    await drag(corner / view.density, (corner - Vector2(96., 80.)) / view.density)
    await pause(.65)
    var resized: Rect2 = view.bounds
    check(resized.size.x < original.x and resized.size.y < original.y, "Dragging the corner resizes the floating window")

    var changed_pixels: Vector2i = screen.pixels + Vector2i(84, 64)
    await leave_hosted_app()
    check(id in space.covered_slots(), "A hidden floating window stops uploading")
    var reply: Dictionary = feeds.resize_client(id, changed_pixels)
    check(id not in space.covered_slots(), "A pending resize wakes the hidden client")
    var deadline := Time.get_ticks_msec() + 3000
    while screen.pixels != changed_pixels and Time.get_ticks_msec() < deadline:
        await process_frame
    check(not reply.has("error") and not view.visible and screen.pixels == changed_pixels,
        "The app buffer can change while its floating view is hidden")
    check(id in space.covered_slots(), "The resized window returns to covered polling")

    if await tap_named(space, task):
        deadline = Time.get_ticks_msec() + 3000
        while view.bounds != resized and Time.get_ticks_msec() < deadline:
            await process_frame
        check(view.bounds == resized, "The dock restores both the position and size of the resized floating window")
    if space.showing and selected != id: desk.focus_screen(selected)

func panel_finished() -> bool:
    var deadline := Time.get_ticks_msec() + 1500
    while desk.panel_transition.visible and Time.get_ticks_msec() < deadline:
        await process_frame
    return not desk.panel_transition.visible

func panel_at(view, frame: Rect2) -> bool:
    var deadline := Time.get_ticks_msec() + 3000
    while Time.get_ticks_msec() < deadline:
        if view.visible and view.bounds == frame and view.presented_frame() == frame and not view.resizing():
            return true
        await process_frame
    printerr("Expected panel ", frame, " but saw ", view.presented_frame(), " with client ", view.source)
    return false

func check_visor(web: int, edit: int, original: String) -> void:
    var actor = game.stage.player
    var screen = desk.screens[web]
    var at: Vector2 = root.get_camera_3d().unproject_position(screen.global_position)
    check(desk.screens.values().all(func(s): return not s.is_visible_in_tree()), "Esc keeps the island clear without a headset")
    check(not desk.ray_at(at) and not desk.hovering(at), "Hidden apps cannot intercept island input")
    check(space.dock.visible and feeds.info(web).token == original, "Dock and live browser stay available without wearing anything")
    await shot("island-clear")
    await keyboard(KEY_F8)
    await pause(.35)
    check(game.stage.camera.current and not screen.visible and not desk.controls.in_place.visible, "F8 without the headset keeps the island view")
    check(space.computer == feeds.info(web).computer and desk.controls.available.size() == 2,
        "F8 from the island lists the apps of the computer shown on the dock")
    await keyboard(KEY_ESCAPE)
    check(space.computer == feeds.info(web).computer and space.dock._tasks.has(web),
        "Canceling the app picker keeps the dock's computer")
    var equip: Button = game.ui.play.find_child("ToggleVisor",true,false)
    check(is_instance_valid(equip), "Headset control on the island HUD")
    if not equip: return
    await click(equip)
    await pause(.25)
    at = root.get_camera_3d().unproject_position(screen.global_position)
    check(desk.wearing_visor() and screen.visible and desk.screens[edit].visible, "Wearing the headset reveals both active apps")
    check(space.covered_slots().is_empty(), "Both headset screens receive live frames")
    check(not desk.screens[2].visible and db.prefs("settings").get("visor",false), "Spare monitors are hidden and equipment is saved")
    check(desk.ray_at(at).get("id",-1) == web, "Headset restores 3D input on the same screen")
    await shot("island-headset")
    var initial_pose: Transform3D = screen.global_transform
    await drag(at,at+Vector2(46.,23.))
    var moved: Transform3D = screen.global_transform
    check(not moved.is_equal_approx(initial_pose), "A headset drag changes the actual 3D placement")
    var browser = space.views[web]
    var editor = space.views[edit]
    var saved: Rect2 = browser.bounds
    var snapped: Rect2 = editor.bounds
    at = root.get_camera_3d().unproject_position(screen.global_position)
    await hit(at)
    check(desk.panel_transition.visible and browser._visual.get_parent() == desk.panel_transition._capture
        and feeds.active == web and not game.ui.info.visible,
        "A VR tap animates the live client before revealing the flat window")
    await leave_hosted_app()
    check(await panel_finished() and browser._visual.get_parent() == browser and screen.visible,
        "Escape during the transition restores the island panel")
    await hit(at)
    await pause(.055)
    await shot("panel-opening")
    check(await panel_finished() and browser._visual.get_parent() == browser
        and space.showing and desk.selected == web and feeds.active == web and browser.visible
        and not editor.visible and not space.hidden(edit), "A VR tap opens only that browser and keeps the editor running")
    check(browser.bounds.size == saved.size and browser.bounds.get_center().distance_to(space.room().get_center()) <= 1.,
        "A VR tap centers the window at its current size")
    await shot("single-screen")
    var centered: Rect2 = browser.bounds
    if not await window_action(web,"MaximizeApp"): return
    check(await panel_at(browser,space.room()) and not editor.visible, "The single window can still maximize")
    if not await window_action(web,"MaximizeApp"): return
    check(await panel_at(browser,centered) and browser.centered and not editor.visible and feeds.active == web,
        "Restore keeps the same centered window in focus")
    await keyboard(KEY_F,false,false,true)
    check(await panel_at(browser,Rect2(Vector2.ZERO,Vector2(root.size))) and space.fullscreen_id == web and not editor.visible,
        "The single panel can cover the entire output")
    await keyboard(KEY_F,false,false,true)
    check(await panel_at(browser,centered) and browser.centered and space.fullscreen_id < 0 and not editor.visible and feeds.active == web,
        "Leaving fullscreen restores just the centered panel")
    await leave_hosted_app()
    check(await panel_finished() and screen.global_transform.is_equal_approx(moved) and screen.visible and desk.screens[edit].visible,
        "Esc returns to both VR screens without moving them")
    await hit(root.get_camera_3d().unproject_position(desk.screens[edit].global_position))
    check(await panel_finished() and feeds.active == edit and editor.visible and not browser.visible and editor.bounds.size == snapped.size
        and editor.bounds.get_center().distance_to(space.room().get_center()) <= 1., "Clicking the other panel centers only the snapped editor")
    if not await window_action(edit,"MinimizeApp"): return
    await pause(.3)
    check(not desk.is_focused() and space.hidden(edit) and screen.visible, "Minimizing a VR window returns to the island")
    if not await tap_named(space,"Window"+str(edit)): return
    if not await tap_named(space,"Window"+str(web)): return
    check(browser.visible and editor.visible and browser.bounds == saved and editor.bounds == snapped,
        "The dock restores the original floating and snapped positions")
    await leave_hosted_app()
    await pause(.12)
    await keyboard(KEY_V)
    await pause(.14)
    check(not desk.wearing_visor() and not screen.visible and not desk.spatial.visible, "V takes off the headset and clears 3D hover controls")
    check(not db.prefs("settings").get("visor",true), "Headset removal survives saving")
    if not await tap_named(space,"Window"+str(web)): return
    check(space.showing and feeds.active == web and feeds.info(web).token == original, "A dock click restores the same session without the headset")
    await keyboard(KEY_V)
    check(not desk.wearing_visor() and space.showing, "Typing V in an app never changes equipment")
    await keyboard(KEY_BACKSPACE)
    if not await window_action(web,"ShowInWorld"): return
    await pause(.22)
    var returned: Transform3D = screen.global_transform
    var center: Vector2 = game.stage.camera.unproject_position(returned.origin)
    check(desk.wearing_visor() and screen.visible and screen.scale.is_equal_approx(moved.basis.get_scale())
        and absf(center.x-root.get_visible_rect().get_center().x) < 4.
        and (returned.origin-actor.global_position).dot(actor.global_basis.z) > 1.
        and desk.ray_at(center).get("id",-1) == web, "VR brings the same browser into view at its saved scale")
    await keyboard(KEY_V)
    check(not desk.wearing_visor() and desk.screens.values().all(func(s): return not s.visible), "Taking it off hides every screen at once")
    if not await tap_named(space,"Window"+str(web)): return
    await keyboard(KEY_F8,false,false,true)
    if not await tap_named(desk.controls.root,"WearHeadset"): return
    check(desk.wearing_visor() and desk.mode == desk.Mode.EDIT and desk.lens.current, "Wear from F8 to arrange monitors")
    screen.global_position += Vector3.RIGHT
    var before: Transform3D = screen.global_transform
    desk.arrange()
    check(not screen.global_transform.is_equal_approx(before) and screen.scale.is_equal_approx(before.basis.get_scale()),
        "Gather repositions the screen and keeps its size")
    await keyboard(KEY_ESCAPE)
    check(screen.global_transform.is_equal_approx(returned) and not desk.is_focused(),"Cancel arrangement restores the player's manual placement")
    if not await tap_named(space,"Window"+str(web)): return
    await keyboard(KEY_F8,false,false,true)
    if not await tap_named(desk.controls.root,"ArrangeScreens"):return
    await keyboard(KEY_V)
    check(not desk.wearing_visor() and not desk.is_focused() and game.stage.camera.current, "V also leaves screen layout and restores the island camera")
    if desk.is_focused(): desk.leave()
    if desk.wearing_visor(): await keyboard(KEY_V)

# A bright backing makes the test independent of the island and time of day.
# Isolate the window mask from the drop shadow when sampling the backing.
func check_corners(view, rounded := false) -> void:
    var shadow: bool = view._shadow.visible
    view._shadow.hide()
    var backing := ColorRect.new()
    backing.color = Color.MAGENTA
    backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
    backing.position = Vector2.ONE * view.GRIP
    backing.size = view.bounds.size
    backing.show_behind_parent = true
    view.add_child(backing)
    view.move_child(backing, 0)
    await RenderingServer.frame_post_draw
    var frame := root.get_texture().get_image()
    backing.queue_free()
    view._shadow.visible = shadow
    for side: Vector2 in [Vector2(-1,-1), Vector2(1,-1), Vector2(-1,1), Vector2(1,1)]:
        var tip: Vector2 = view.bounds.get_center() + side * (view.bounds.size * .5 - Vector2.ONE * 1.5)
        var outside := frame.get_pixelv(Vector2i(tip))
        var inside := frame.get_pixelv(Vector2i(tip - side * 7.))
        var exposed := outside.r > .6 and outside.b > .6 and outside.g < .2
        check(exposed == rounded and not (inside.r > .6 and inside.b > .6 and inside.g < .2),
            "%s app corner at %s keeps the interior opaque" % ["Rounded" if rounded else "Square",side])

func activate_dock_task(id: int) -> bool:
    var task: Button = space.dock._tasks[id]
    if task.visible: return await tap_named(space,task.name)
    if not await tap_named(space,"DockMore"): return false
    var entry := space.dock.menu.find_child("More"+task.name,true,false) as Button
    if not entry:
        check(false,"A parked app has a corresponding menu row")
        return false
    entry.grab_focus()
    await process_frame
    return await tap_named(space.dock.menu,entry.name)


func check_crowded_dock(slots: Array[int]) -> void:
    var dock = space.dock
    var before: Vector2 = dock.size
    var titles: String = dock.app_titles
    var height: float = dock.bar.size.y
    if before.x >= 1600 and titles == "auto":
        check(not dock.layout.more and dock._tasks.size() == slots.size()
            and dock._tasks.values().all(func(button): return button.is_visible_in_tree()),
            "Fit uses spare desktop space to keep all ten app buttons on the shelf")
    space.set_dock_app_titles("show")
    dock.size.x = minf(before.x,DockPaint.px(DockPaint.BOOK_WIDTH))
    await pause(.4)
    if not await tap_named(space,"DockMore"): return
    var parked: Array = dock.menu.find_children("MoreWindow*","Button",true,false)
    var visible := 0
    for id in slots:
        var button: Button = dock._tasks[id]
        if button.visible:
            visible += 1
            check(dock.bar.get_global_rect().grow(.5).encloses(button.get_global_rect()),"Window fits its dock slot")
        else:
            var proxy := dock.menu.find_child("More"+button.name,true,false) as Button
            check(proxy and proxy.accessibility_name == button.accessibility_name,"More identifies "+button.name)
            if feeds.info(id).kind == "calculator":
                var labels := proxy.find_children("*","Label",true,false) if proxy else []
                check(labels.size() == 1 and labels.front().text == "Calculator","More shows the app name without a generated suffix")
                var hint := proxy.find_child("WindowPosition",true,false) as Control if proxy else null
                check(hint and hint.mouse_filter == Control.MOUSE_FILTER_IGNORE and proxy.get_global_rect().encloses(hint.get_global_rect()),
                    "Identical tiled windows have a position cue inside their row that leaves clicks to the button")
    check(visible + parked.size() == slots.size() and not parked.is_empty()
        and dock.bar.size.y == height and root.get_visible_rect().encloses(dock.menu.get_global_rect()),
        "Each of the ten windows appears once and the shelf keeps its height")
    if parked:
        var button: Button = parked.back()
        var id := int(String(button.name).trim_prefix("MoreWindow"))
        button.grab_focus()
        await process_frame
        await keyboard(KEY_F10,false,true)
        check(dock.menu and dock.menu.get_meta("task_slot",-1) == id,"More routes window actions to the correct instance")
        await keyboard(KEY_ESCAPE)
        if await activate_dock_task(id):
            check(feeds.active == id and dock._tasks[id].visible,"Focusing a parked app puts it on the shelf")
    dock.dismiss()
    dock.size = before
    space.set_dock_app_titles(titles)
    space.set_dock_preference("density","compact")
    space.set_dock_preference("width","full")
    await pause(.4)
    var caption := dock.bar.find_child("FocusedWindowTitle",true,false) as Label
    check(dock.bar.size.y < height and dock.reserved_height() < height and dock._tasks.size() == slots.size(),
        "A full compact dock fits all ten clients without increasing its work-area reservation")
    var marked: Array[int] = []
    for id in slots:
        var task: Button = dock._tasks[id]
        var mark := task.get_node_or_null("TaskMark") as Control
        if mark and mark.modulate.a > 0.: marked.append(id)
        check(task.size.x == task.size.y and task.find_children("*","Label",true,false).is_empty(),
            "Compact auto keeps one square icon target for "+task.name)
        for state in ["normal","hover","pressed","hover_pressed"]:
            var face := task.get_theme_stylebox(state) as DockPaint.Surface
            check(face and not face.bevel and not face.shadow_size
                and not face.border_width_top and not face.border_width_bottom and not face.border_width_left
                and not face.border_width_right, "Compact "+task.name+" stays flat in "+state)
    check(marked == [feeds.active], "Only the focused window has the compact selection mark")
    if root.get_visible_rect().size.x >= 1600:
        check(caption and caption.is_visible_in_tree() and absf(caption.get_global_rect().get_center().x - root.get_visible_rect().get_center().x) < 1.
            and caption.text == space.sessions.window_title(feeds.info(feeds.active)), "The focused title is centered on screen")
    # Wait through the native resize deadline. Clients with a minimum size
    # can keep larger buffers without covering every tile in a warning.
    await pause(2.)
    var complete := true
    for slot in slots:
        var view = space.views[slot]
        if not view.display_rect.has_area() or not view.content_area(view.allocated).encloses(view.display_rect):
            complete = false
        if view._warn_until > Time.get_ticks_msec() and view._warning == "The app kept its previous size.":
            complete = false
    check(complete,"Changing dock height keeps every live client visible without a resize warning")
    await shot("ten-clients-full-width")
    space.set_dock_preference("density","standard")
    space.set_dock_preference("width","fit")
    desk.focus_screen(slots.back())
    await pause(.4)


func run_desks():
    game.open("computer",{"id":"shore"})
    await pause(.35)
    await shot("computer")
    if not await tap_named(game.ui, "DeskBrowser"): return
    var web := await ready_slot("firefox",computer_profile("shore"))
    if web < 0: return
    var original: String = feeds.info(web).token
    check(await title_has(web,"Nooken ready"), "Computer opens its own Firefox")
    if not await check_dock(web): return
    game.open("launcher")
    await process_frame
    await shot("new-window")
    await type_query("editor")
    await keyboard(KEY_ENTER,false,true)
    var edit := await ready_slot("editor",computer_profile("shore"))
    if edit < 0: return
    check(web != edit and space.views[web].visible and space.views[edit].visible,"Opening a second app keeps Firefox visible")
    if not await choose_layout("TileWindows"): return
    await pause(.65)
    var a = space.views[web]
    var b = space.views[edit]
    check(space.tiled and not a.bounds.intersects(b.bounds), "Tiled windows have no overlap")
    check(absf(a.bounds.position.y - b.bounds.position.y) < .1 and a.bounds.size.y == b.bounds.size.y, "Tiles align along their top and bottom edges")
    check(a.display_rect.size == Vector2(desk.screens[web].pixels),"Tiled Firefox paints at native pixel size")
    await shot("tiles")
    await check_corners(a,true)
    var left: Rect2 = a.bounds
    var right: Rect2 = b.bounds
    await drag(title_point(b),a.bounds.get_center()/a.density)
    await pause(.45)
    check(b.bounds == left and a.bounds == right, "Dragging the title bar swaps tiles without rebinding clients")
    await drag(title_point(b),a.bounds.get_center()/a.density)
    await pause(.45)
    check(a.bounds == left and b.bounds == right, "A second title drag restores tile order")
    var px: Vector2 = Vector2(desk.screens[web].pixels)*.5
    await hit(desk.point_for(web,px))
    await keyboard(KEY_W)
    check(feeds.active == web and await title_has(web,"Nooken input w",3.), "First click focuses and types into the correct tile")
    var before: Rect2 = a.bounds
    var grip: Vector2 = Vector2((a.bounds.end.x + b.bounds.position.x) * .5, a.bounds.get_center().y) / a.density
    await drag(grip,grip + Vector2(75,0))
    await pause(.65)
    check(a.bounds.size.x > before.size.x and not a.bounds.intersects(b.bounds), "Split handle resizes both clients")
    check(db.prefs("settings").window_layouts[computer_profile("shore")].tiled, "Per-computer layout mode is persisted")
    if not await window_action(web,"MaximizeApp"): return
    await pause(.6)
    check(a.visible and not b.visible and a.bounds.size.x > before.size.x,"Maximize isolates one tile")
    if not await window_action(web,"MaximizeApp"): return
    await pause(.6)
    check(b.visible and not a.bounds.intersects(b.bounds), "Restore keeps the layout")
    if not await window_action(web,"MinimizeApp"): return
    await pause(.5)
    check(feeds.active == edit and not a.visible and not desk.screens[web].visible and feeds.info(web).get("suspended",false), "Minimize frees screen space and moves focus to editor")
    if not await window_action(edit,"MinimizeApp"): return
    await pause(.3)
    check(not desk.is_focused() and feeds.active == -1 and not desk.screens[edit].visible,"Minimizing the last app releases game controls")
    await shot("shelf")
    await keyboard(KEY_V)
    check(desk.screens.values().all(func(s): return not s.visible), "Wearing the headset never restores minimized apps")
    await keyboard(KEY_V)
    if not await tap_named(space, "Window"+str(web)): return
    await pause(.75)
    # Firefox fires onfocus on restore. The local fixture replaces its title
    # then, so append to the field to prove the contents were preserved.
    await keyboard(KEY_R)
    check(feeds.active == web and feeds.info(web).token == original and await title_has(web,"Nooken input wr",2.),"Restore from island shelf keeps the same live tab")
    if not await tap_named(space, "Window"+str(edit)): return
    await pause(.45)
    if not await choose_layout("FloatWindows"): return
    await pause(.65)
    check(not space.tiled and a.visible and b.visible,"Floating mode opens both")
    await drag(b.bounds.get_center()/b.density,Vector2(1.,root.get_visible_rect().size.y*.5),true)
    await pause(.6)
    check(absf(b.bounds.position.x - space.room().position.x)<1. and b.bounds.size.x < space.room().size.x*.51, "Super-drag snaps to the left half")
    await shot("floating")
    var original_size := root.size
    root.size = Vector2i(1000,654)
    await pause(.75)
    check(space.room().encloses(b.bounds) and absf(b.bounds.size.x*2. + space.GAP - space.room().size.x) < 2., "Snapped window stays on its edge at minimum game size")
    root.size = original_size
    await pause(.7)
    check(absf(b.bounds.size.x*2. + space.GAP - space.room().size.x)<2., "Snapped window grows back with game")
    check(a.place_floating(space.room().position + Vector2(18.,25.),Vector2i.ZERO)
        and a.bounds.get_center().distance_to(space.room().get_center()) > 10., "Move the browser off center before entering VR")
    await check_floating_dock_size(web)
    await leave_hosted_app()
    await pause(.2)
    await check_visor(web,edit,original)
    game.open("computer",{"id":"cove"})
    await pause(.25)
    if not await tap_named(game.ui,"DeskBrowser"): return
    var second := await ready_slot("firefox",computer_profile("cove"))
    if second < 0: return
    check(second != web and feeds.info(second).token != original and await title_has(second,"Nooken ready"), "Two computers in the same project have independent Firefox sessions")
    check(not a.visible and not b.visible and not space.find_child("Window"+str(web),true,false), "Other computer windows stay out of this workspace")
    await keyboard(KEY_F8,true)
    check(feeds.active == second,"Window cycling stays on this computer")
    check(space.title(computer_profile("cove")) != space.title(computer_profile("shore")),"Identical desk names are disambiguated")
    if not await tap_named(space, "Workspace%d" % space.pages.current()): return
    await shot("switch")
    var focused := root.gui_get_focus_owner()
    check(space.dock.menu_has_focus() and space.dock.menu.name == "Workspaces"
        and focused.name == "NameWorkspace",
        "The current workspace opens with its rename action focused")
    await keyboard(KEY_ESCAPE)
    check(not is_instance_valid(space.dock.menu) and feeds.active == second,
        "Dismissing workspace settings keeps the current computer active")
    await leave_hosted_app()
    game.open("computer",{"id":"shore"})
    await pause(.25)
    if not await tap_named(game.ui,"DeskBrowser"): return
    await pause(.35)
    check(space.computer == computer_profile("shore") and not space.views[second].visible,
        "Returning to the physical desk hides the other computer's apps")
    check(feeds.active == web and feeds.info(web).token == original and b.visible and not space.tiled,"Returning to computer resumes exact browser and layout")
    if not await tap_named(space, "Window"+str(edit)): return
    check(feeds.active == edit, "Dock raises an occluded floating window")
    if not await choose_layout("TileWindows"): return
    await keyboard(KEY_F8,false,false,true)
    await pause(.5)
    check(desk.controls.available.size() == 2, "F8 only shows this computer's apps")
    await shot("picker")
    if not await tap_named(desk.controls.root,"LaunchCalculator"): return
    var calc := await ready_slot("calculator",computer_profile("shore"))
    if calc < 0: return
    check(calc != web and calc != edit and a.visible and b.visible, "F8 adds a third app without replacing either existing window")
    var saved_size := root.size
    var panel: Vector2i = DisplayServer.screen_get_size()
    for resolution in [Vector2i(1000,654),Vector2i(2464,1000),saved_size]:
        if resolution.x > panel.x or resolution.y > panel.y: continue
        root.size = resolution
        await pause(.85)
        var frame: Rect2 = space.room()
        var clean := true
        for id in [web,edit,calc]:
            var view = space.views[id]
            clean = clean and view.visible and frame.encloses(view.bounds)
            for other_id in [web,edit,calc]:
                if id != other_id: clean = clean and not view.bounds.intersects(space.views[other_id].bounds)
        check(clean and root.get_visible_rect().encloses(space.dock.bar.get_global_rect()), "Three independent clients fit above dock at " + str(root.size))
        if root.size == resolution: await shot("three-"+str(resolution.x))
    if not await window_action(calc,"CloseApp"): return
    await pause(.8)
    check(not space.views[calc].visible and a.visible and b.visible,"Closing a tile reflows both survivors")
    if desk.selected != edit and not await tap_named(space,"Window"+str(edit)): return
    if not await window_action(edit,"CloseApp"): return
    await pause(1.)
    check(feeds.active == web and not b.visible and feeds.info(web).token == original,"Closing one app leaves the other running")
    game.open("launcher")
    await process_frame
    await type_query("firefox")
    await keyboard(KEY_ENTER,false,true)
    var extra := await ready_slot("firefox",computer_profile("shore"))
    if extra < 0: return
    check(extra != web and feeds.info(extra).instance == 1 and feeds.info(extra).token != original and await title_has(extra,"Nooken ready"),"New Firefox opens side by side with its own profile")
    await hit(desk.point_for(web,Vector2(desk.screens[web].pixels)*.5))
    await keyboard(KEY_END)
    await keyboard(KEY_K)
    check(await title_has(web,"Nooken input wrk",2.) and await title_has(extra,"Nooken ready",2.),"Input in the first Firefox does not reach the second")
    await leave_hosted_app()
    game.open("help",{"chapter":preload("res://ui/settings/guide.gd").CHAPTERS.size()-1})
    await pause(.35)
    await shot("help")
    game.close_all()
    await full_desk(second,web,extra)

func cycle_dock(slots: Array[int]) -> bool:
    # The focused app remains reachable when the dock moves buttons into More.
    var pending := slots.duplicate()
    var first: int = feeds.active
    for step in slots.size():
        await keyboard(KEY_F8,true)
        var id: int = feeds.active
        if id not in pending: return false
        pending.erase(id)
        var deadline := Time.get_ticks_msec() + 1200
        while true:
            await process_frame
            var button: Control = space.dock.bar.find_child("Window%d" % id,true,false)
            var clip: Rect2 = space.dock.bar.get_global_rect()
            if button and root.get_visible_rect().encloses(clip):
                if button.is_visible_in_tree() and clip.grow(.5).encloses(button.get_global_rect()): break
                if space.dock.layout.more and button in space.dock.layout._parked: break
            if Time.get_ticks_msec() >= deadline: return false
    return pending.is_empty() and feeds.active == first

func full_desk(second:int, web:int, extra:int) -> void:
    var token:String=feeds.info(second).token
    feeds.close_app(second)
    var until:=Time.get_ticks_msec()+6500
    while Time.get_ticks_msec()<until and space.find_window(token): await pause(.12)
    check(not space.find_window(token),"The other computer releases its own client only")
    if space.find_window(token):return
    desk.focus_screen(web)
    space.set_tiled(true)
    var slots: Array[int]=[web,extra]
    for i in 8:
        if not space.launch("calculator",computer_profile("shore"),true):
            check(false,"Launch client "+str(i+3))
            return
        var app:=await ready_slot("calculator",computer_profile("shore"))
        if app<0:return
        slots.append(app)
        if slots.size() in [5,10]:
            await measure_tiles(web,slots.size())
            desk.focus_screen(app)
            await pause(.25)
    check(space.all_windows().size()==10 and space.ids(computer_profile("shore")).size()==10,"Ten real clients running on the same computer")
    var previous:=root.size
    for resolution in [Vector2i(1000,654),previous]:
        root.size=resolution
        await pause(.85)
        var fits:=true
        var identified:=true
        var clean_labels:=true
        var accessible:=root.get_visible_rect().encloses(space.dock.bar.get_global_rect())
        for id in slots:
            var view=space.views[id]
            if not view.visible or not space.room().encloses(view.bounds): fits=false
            var info: Dictionary = feeds.info(id)
            var numbered: String = space.dock.Apps.name_of(info) + " " + str(int(info.instance)+1)
            if info.instance > 0:
                var title: Label = view._caption
                if not title.visible or not title.text or title.text.begins_with(numbered):
                    identified = false
            for other in slots:
                if id!=other and view.bounds.intersects(space.views[other].bounds):fits=false
            var target:Control=space.find_child("Window"+str(id),true,false)
            if not target:
                accessible = false
            elif not target.visible:
                if not space.dock.layout.more or target not in space.dock.layout._parked: accessible = false
            elif not space.dock.bar.get_global_rect().grow(.5).encloses(target.get_global_rect()):
                accessible = false
            if target:
                if target.find_child("Instance",true,false): clean_labels = false
                if info.instance > 0 and numbered in target.tooltip_text: clean_labels = false
                var label := target.find_child("AppTitle",true,false) as Label
                if label and info.kind == "calculator" and label.text != "Calculator": clean_labels = false
        check(fits,"All ten tiles fit without overlap at "+str(root.size))
        check(identified,"Window titles omit profile numbers at "+str(root.size))
        check(clean_labels,"Duplicate dock targets and tooltips have no generated counters at "+str(root.size))
        check(accessible and not space.dock.bar.find_child("DockScroll",true,false),
            "Ten full targets are on the dock or in More at "+str(root.size))
        check(await cycle_dock(slots),"Cycle across all ten apps including those in More at "+str(root.size))
        await shot("ten-clients-"+str(resolution.x))
        if not await activate_dock_task(slots.back()):return
        check(space.hidden(slots.back()) and space.ids(computer_profile("shore"),false).size()==9,"Minimize a duplicate app in the ten-window grid")
        if not await activate_dock_task(slots.back()):return
        check(feeds.active==slots.back() and space.ids(computer_profile("shore"),false).size()==10,"Restore that exact app in the same grid")
    await check_crowded_dock(slots)
    await keyboard(KEY_F8,false,false,true)
    await pause(.38)
    check(desk.controls.available.size()==10 and root.get_visible_rect().encloses(desk.controls.search.get_global_rect()),"F8 finds all ten clients on this desk")
    var order:Array=desk.controls.available.map(func(item):return space.slot_for(item.token))
    var expected:=order.duplicate()
    expected.sort()
    check(order==expected,"F8 follows the visible numbered screen order")
    desk.controls.search.text="screen 2"
    var filtered:Array=desk.controls._filtered()
    check(filtered.size()==1 and space.slot_for(filtered[0].token)==1,"F8 screen numbers cannot be confused with app instance numbers")
    desk.controls.search.clear()
    await shot("ten-picker")
    await keyboard(KEY_ESCAPE)
    await _close_grid(slots)


func _close_grid(slots: Array[int]) -> void:
    var tokens := {}
    for id in slots:
        tokens[id] = feeds.info(id).token
        space.minimize(id)
    check(slots.all(space.hidden) and not space.showing, "Minimize the entire ten-client grid")
    for id in slots:
        desk.focus_screen(id)
        await process_frame
    var restored := func(id: int) -> bool:
        var image: Texture2D = feeds.texture(id)
        var view = space.views[id]
        return image != null and feeds.info(id).get("token") == tokens[id] and view.visible and not view.resizing() \
            and view._texture == image and desk.screens[id].video.albedo_texture == image
    var deadline := Time.get_ticks_msec() + 12000
    while not slots.all(restored) and Time.get_ticks_msec() < deadline: await process_frame
    check(slots.all(restored), "Each restored client shares its frame with the flat and island views")
    if failures: return
    var images := slots.map(func(id): return weakref(feeds.texture(id)))
    for id in slots: feeds.close_app(id)
    var closed := func(id: int) -> bool:
        var info: Dictionary = feeds.info(id)
        return info.get("state") == "closed" and info.get("token") == tokens[id] and not feeds.texture(id) \
            and not space.views[id]._texture and not desk.screens[id].video.albedo_texture
    deadline = Time.get_ticks_msec() + 12000
    var released := func(image: WeakRef) -> bool: return not image.get_ref()
    while Time.get_ticks_msec() < deadline and (not slots.all(closed) or not images.all(released)): await process_frame
    check(slots.all(closed), "Closing all ten clients preserves their final states without retaining textures")
    check(images.all(released), "The last ten published textures have no remaining owners")

func measure_tiles(web:int,count:int) -> void:
    # Use one changing tile at both counts. Every other client is a real,
    # mostly idle Linux window. This is not a ten-video playback workload.
    desk.focus_screen(web)
    await pause(.45)
    if count==5:
        await keyboard(KEY_ENTER)
        if not await title_has(web,"Nooken second",4.):
            check(false,"The tiled browser navigates to a scrollable fixture")
            return
    await keyboard(KEY_S)
    var moving:=await title_has(web,"Nooken moving",3.)
    if not moving:
        print("Scroll response missing for ", count, " clients, selected=", desk.selected,
            " active=", feeds.active, " keyboard=", desk.app_has_keyboard(), " state=", feeds.info(web).get("state"),
            " page_ready=", await title_has(web, "Nooken second", .1))
    check(moving,"Scroll the active real browser among %d visible clients"%count)
    if not moving:return
    feeds.toggle_stats()
    feeds.stats.hide()
    await measure("tiled_%d_scrolling"%count)
    var frames:=0
    for surface in samples.back().monitors:
        if surface.monitor==web+1:frames=int(surface.presented)
    check(frames>10 and space.ids(computer_profile("shore"),false).size()==count and space.views[web].visible,"New browser frames are presented at %d clients"%count)
    feeds.toggle_stats()
    await keyboard(KEY_S)
    check(await title_has(web,"Nooken stopped",3.),"Stop the scrolling tile with the keyboard")
