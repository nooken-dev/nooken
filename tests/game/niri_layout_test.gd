extends "res://qa/desktop_shortcuts.gd"
## Check scrolling through the game UI with real clients and a scratch island.

func run_desks():
    var owner: String = space.computer
    if space.keys.bindings == null and space.keys.alternate(): prefix = ALIAS
    if not space.launch("editor",owner):
        check(false,"Open the first scrolling tile")
        return
    var first := await ready_slot("editor",owner)
    if first < 0 or not await choose_layout("NiriWindows"): return
    check(space.layout_for(owner) == "niri","The layout menu saves Niri for this desk")
    var initial: Vector2 = space.views[first].allocated.size
    var slots: Array[int] = [first]
    for i in range(3):
        if not space.launch("editor",owner,true):
            check(false,"Open another scrolling tile")
            return
        var id := await ready_slot("editor",owner)
        if id < 0: return
        slots.append(id)
    var last: int = slots.back()
    var work: Rect2 = space.room()
    check(not space.views[first].visible and work.encloses(space.views[last].bounds),
        "Opening four clients scrolls the focused column into view")
    check(slots.all(func(id): return space.tiles.frames[id].size == initial),
        "Adding columns preserves every tile's width and height")
    await check_live_desktop_config(last)

    if not await tap_named(space,"Window"+str(first)): return
    check(feeds.active == first and work.encloses(space.views[first].bounds),
        "A dock click reveals an off-screen client and restores its keyboard focus")
    space.set_dock_app_titles("hide")
    var duplicate: Button = space.dock._tasks[slots[1]]
    check(duplicate.find_children("*","Panel",true,false).is_empty() and
        duplicate.find_children("*","PanelContainer",true,false).is_empty(),
        "A duplicate app keeps a plain icon in the dock")
    await chord(KEY_LEFT,prefix)
    check(feeds.active == last,"Left wraps to the last dock window from the same app")
    await pause(.3)
    check(space.room().encloses(space.views[last].bounds),
        "Cycling reveals the focused column after scrolling")
    await chord(KEY_RIGHT,prefix)
    check(feeds.active == first,"Right wraps back to the first dock window")
    space.set_dock_app_titles("show")
    await chord(KEY_RIGHT,prefix)
    check(feeds.active == slots[1],"Right focuses the next instance in dock order")
    await scroll_wheel(work.get_center() / space.density(),MOUSE_BUTTON_WHEEL_DOWN)
    check(feeds.active == slots[2] and work.encloses(space.views[slots[2]].bounds),
        "Shift-wheel scrolls the next column into view")

    desk.focus_screen(first)
    await pause(.3)
    await pan_strip(work)
    check(space._scroll_offset > 0. and feeds.active == slots[1],
        "A Super-middle drag moves the viewport and focuses a visible column")

    desk.focus_screen(last)
    await pause(.3)
    await chord(KEY_J,prefix)
    var upper: Rect2 = space.views[slots[2]].bounds
    var lower: Rect2 = space.views[last].bounds
    check(upper.position.x == lower.position.x and upper.size.x == lower.size.x and upper.end.y < lower.position.y,
        "Super+J stacks windows vertically in one column")
    await chord(KEY_UP,prefix)
    check(feeds.active == slots[2],"Up focuses the upper window in a column")
    await chord(KEY_DOWN,prefix)
    await chord(KEY_EQUAL,prefix | SHIFT)
    check(space.views[last].bounds.size.y > lower.size.y,
        "The height shortcut resizes the focused member of a column")
    await chord(KEY_J,prefix)
    check(space.tiles.frames[last].position.x > space.tiles.frames[slots[2]].position.x,
        "Super+J moves the stacked window back into its own column")
    await chord(KEY_LEFT,prefix | SHIFT)
    check(feeds.active == last and space.tiles.frames[last].position.x < space.tiles.frames[slots[2]].position.x,
        "Shift+Left exchanges columns and keeps the same app focused")

    var second_size: Vector2 = space.tiles.frames[slots[2]].size
    var width: float = space.tiles.frames[last].size.x
    await chord(KEY_EQUAL,prefix)
    check(space.tiles.frames[last].size.x == width + 100. and space.tiles.frames[slots[2]].size == second_size,
        "Resizing one column keeps its neighbors at their previous sizes")

    var strip = space.tiles.strip
    var offset: float = strip.offset
    await chord(KEY_2,prefix)
    check(not game.mode and space.showing and space.tiles.strip != strip,"An empty workspace has its own scrolling strip")
    await chord(KEY_1,prefix)
    check(feeds.active == last and space.tiles.strip == strip and is_equal_approx(strip.offset,offset),
        "Switching back restores the previous strip and its scroll position")
    await chord(KEY_F,prefix)
    check(space.fullscreen_id == last and not space.stack_clip.clip_contents,
        "Fullscreen temporarily expands beyond the work area")
    await chord(KEY_F,prefix)
    await pause(.3)
    check(space.stack_clip.clip_contents and is_equal_approx(strip.offset,offset),
        "Restoring fullscreen returns to the same viewport")

    desk.focus_screen(first)
    await pause(.35)
    check(not space.views[last].visible,"A fully off-screen column does not present its app texture")
    feeds.close_app(last)
    var deadline := Time.get_ticks_msec() + 4500
    while space.tiles.frames.has(last) and Time.get_ticks_msec() < deadline: await pause(.08)
    check(not space.tiles.frames.has(last) and feeds.active == first,
        "Closing an off-screen client removes its column without changing focus")

    space.set_dock_position("top")
    await pause(.3)
    var clip: Rect2 = space.stack_clip.get_global_rect()
    check(clip.position.is_equal_approx(space.room().position / space.density())
        and clip.size.is_equal_approx(space.room().size / space.density()),
        "The scrolling clip follows the work area when the dock moves to the top")

    space.set_layout("tiled")
    await chord(KEY_L,prefix)
    await pause(.3)
    check(space.layout_name == "niri","Super+L cycles from Tiled to Niri")
    if not await tap_named(space,"Workspace%d" % space.pages.current()) or not await tap_named(space,"WindowSettings"): return
    if not await tap_named(game.ui,"DefaultNiri") or not await tap_named(game.ui,"UseDefaultLayout"): return
    check(space.default_layout() == "niri" and space.follows_default,
        "Settings supports Niri as the inherited desktop default")
    await check_window_preview()
    await check_dock_visibility(first)
    await check_dock_customization(first)


func check_window_preview() -> void:
    if not await tap_named(game.ui,"OpenWindowAppearance"): return
    var window = game.ui.overlay.find_child("PreviewWindow",true,false)
    var picker = game.ui.overlay.find_child("PreviewSource",true,false)
    var feed = game.ui.overlay.find_child("WindowPreview",true,false)._feed
    check(window and picker and feed._choices.size() > 3, "Choose from multiple real apps and the island map")
    if window and picker and feed._choices.size() > 3:
        var id: int = desk.selected
        var screen = desk.screens[id]
        var bounds: Rect2 = space.views[id].bounds
        var pixels: Vector2i = screen.pixels
        check(window._texture == screen.video.albedo_texture and window.source.position == screen.region.position
            and window.display_rect.size == Vector2(window.source.size),
            "Inspect the selected application's actual pixels")
        if not await tap_named(game.ui,"PreviewZoom"): return
        check(window.source == screen.region, "Fit shows the complete client buffer")
        var row = game.ui.overlay.find_child("StockScroll",true,false).get_parent()._visible_rows["desktop.windows.corner_radius_px"]
        var slider = row.find_children("*","HSlider",true,false)[0]
        var original: float = slider.value
        slider.value = 23.
        await pause(.2)
        check(window._radius == slider.value and space.views[id]._radius == original
            and space.views[id].bounds == bounds and screen.pixels == pixels,
            "A pending radius redraws only the preview and preserves the client's allocation")
        slider.value = original
        if not await tap_named(game.ui,"PreviewSource"): return
        var other: int = space.pages.members(false).filter(func(slot): return slot!=id)[0]
        if not await tap_named(game.ui,"PreviewSource"+str(other)): return
        check(feed._views.size()==2 and feed._views[other]._texture==desk.screens[other].video.albedo_texture
            and not window.bounds.intersects(feed._views[other].bounds),
            "Two live apps share one desktop without overlap")
        if not await tap_named(game.ui,"PreviewSource-1"): return
        check(feed._views.size()==3 and feed._views[-1]._texture is ViewportTexture and desk.selected==id,
            "Adding the island map leaves both clients alone")
        if not await tap_named(game.ui,"PreviewSource"+str(other)): return
        check(feed._views.size()==2 and space.views.has(other), "Removing a preview keeps the real client open")
        await keyboard(KEY_ESCAPE)
        await pause(.15)
        check(game.mode=="stock_settings" and not feed._popup,"Escape closes only the windows list")
    await tap_named(game.ui,"MenuBack")


func check_live_desktop_config(id: int) -> void:
    var patch := OS.get_environment("NOOKEN_GAME_CONFIG")
    check(patch == output.path_join("game.local.toml"),"Layout configuration uses a scratch file")
    if patch != output.path_join("game.local.toml"): return
    var before: Rect2 = space.room()
    var radius: float = space.views[id]._radius
    await check_corners(space.views[id],radius>0.)
    var edit := FileAccess.open(patch,FileAccess.WRITE)
    if not edit:
        check(false,"Write scratch configuration")
        return
    var appearance := "[desktop.layout]\ntile_gap_px = 0\n[desktop.windows]\ncorner_radius_px = 18\n"
    edit.store_string(appearance)
    edit.close()
    await pause(.95)
    var frames: Dictionary = space.tiles.frames
    var previous: Rect2 = frames[space.tiles.strip.neighbor(id,Vector2.LEFT)]
    check(space.tile_gap() == 0. and previous.end.x == frames[id].position.x,
        "A live gap edit brings adjoining Niri columns together")
    check(space.views[id]._radius == 18.,"Hosted windows read the corner radius in physical pixels")
    await check_corners(space.views[id],true)
    edit = FileAccess.open(patch,FileAccess.WRITE)
    edit.store_string(appearance + "[desktop.dock]\nvisibility = 'overlay'\n")
    edit.close()
    await pause(.95)
    check(space.dock.visibility_mode == "overlay" and space.dock._shown and space.room().size.y > before.size.y,
        "A live overlay edit leaves the dock visible and gives windows its space")
    DirAccess.remove_absolute(patch)
    await pause(.95)
    check(space.room() == before and space.views[id]._radius == radius,
        "Removing the scratch override restores the reserved dock and the original corners")


func check_dock_visibility(id: int) -> void:
    if not await tap_named(game.ui,"dock_visibility2"): return
    check(db.settings.dock_visibility == "auto_hide","Settings saves Auto-hide for app views")
    if not await tap_named(game.ui,"DoneWindowSettings"): return
    await pause(.65)
    var shelf = space.dock
    var full_room: Rect2 = space.room()
    var panel_frame: Rect2 = space.views[id].bounds
    check(not shelf.visible and shelf.reserved_height() == 0. and panel_frame.size.y == full_room.size.y,
        "Auto-hide releases the full work area and starts with the dock hidden")
    var edge := Vector2(root.get_visible_rect().get_center().x,2.)
    await move_pointer(edge)
    await pause(.28)
    check(shelf.visible and shelf.bar.phase == 0. and space.views[id].bounds == panel_frame,
        "Hovering the edge reveals the dock above the tile without resizing it")
    if not await tap_named(space,"WindowOptions"): return
    await move_pointer(root.get_visible_rect().get_center())
    await pause(.65)
    check(shelf.visible and is_instance_valid(shelf.menu),"An open dock menu keeps Auto-hide from dismissing it")
    await keyboard(KEY_ESCAPE)
    var deadline := Time.get_ticks_msec() + 1500
    var stationary := true
    while shelf.visible and Time.get_ticks_msec() < deadline:
        if space.views[id].bounds != panel_frame: stationary = false
        await process_frame
    check(not is_instance_valid(shelf.menu) and not shelf.visible and stationary and space.views[id].bounds == panel_frame,
        "Leaving the dock hides it again without moving the window")
    space.set_dock_position("bottom")
    edge.y = root.get_visible_rect().size.y - 2.
    await move_pointer(edge)
    await pause(.28)
    check(shelf.visible and shelf.bar.phase == 0. and space.room() == full_room,
        "Auto-hide reveals at the selected bottom edge too")

func check_dock_customization(id: int) -> void:
    if not await tap_named(space, "Workspace%d" % space.pages.current()) or not await tap_named(space, "CustomizeDock"): return
    var bar: Control = space.dock.bar
    await pause(.6)
    check(bar.is_visible_in_tree() and space.dock.visibility_mode == "auto_hide",
        "The live preview stays visible in the editor with Auto-hide enabled")
    space.set_dock_visibility("reserved")
    if not await tap_named(game.ui, "dock_position0"): return
    check(bar.global_position.y < root.get_visible_rect().get_center().y,
        "The live preview moves to the top before closing the editor")
    if not await tap_named(game.ui, "dock_position1"): return
    check(db.prefs("settings").get("dock_position") == "bottom", "The dock editor saves the selected edge")
    var find_preview: Control = space.dock.active_workspace_button()
    if find_preview:
        await click(find_preview)
        check(game.mode == "dock_settings", "Clicking the dock preview leaves the editor open")
        if game.mode != "dock_settings": return
    var shown: ScrollContainer = game.ui.find_child("ShownDockItems", true, false)
    var hidden: ScrollContainer = game.ui.find_child("HiddenDockItems", true, false)
    if not shown or not hidden: return
    var find: Control = shown.find_child("DockItem_new", true, false)
    var workspace: Control = shown.find_child("DockItem_workspace", true, false)
    await drag_dock(find, workspace.get_global_rect().position + Vector2(50, 6), 0., true)
    check(db.settings.get("dock_items", []).front() == "new", "Dragging before a row changes the dock order")
    var layout: Control = shown.find_child("DockItem_layout", true, false)
    shown.ensure_control_visible(layout.get_parent())
    await pause(.2)
    await drag_dock(layout, hidden.get_global_rect().get_center())
    shown.scroll_vertical = 0
    await pause(.2)
    check("layout" not in db.settings.dock_items and hidden.find_child("DockItem_layout", true, false) != null,
        "Dragging to Hidden removes a dock control")
    var applications: Control = shown.find_child("DockItem_applications", true, false)
    check(applications != null and game.ui.find_children("DockItem_app_*", "", true, false).is_empty(),
        "Open windows produce a single Applications block in the editor")
    var window_ids: Array[int] = space.pages.members()
    find = shown.find_child("DockItem_new", true, false)
    await drag_dock(applications, find.get_global_rect().position + Vector2(50, 6))
    check(db.prefs("settings").get("dock_items", []).slice(0, 2) == ["applications", "new"],
        "Dragging Applications saves its dock position")
    var find_button: Control = bar.find_child("NewWindow", true, false)
    var task: Control = bar.find_child("Window%d" % id, true, false)
    var workspace_button: Button = space.dock.active_workspace_button()
    check(bar.is_visible_in_tree() and task and not find_button and workspace_button
        and task.global_position.x < workspace_button.global_position.x and space.dock._tasks.keys() == window_ids
        and bar.global_position.y > root.get_visible_rect().get_center().y
        and not bar.find_child("WindowOptions", true, false),
        "The live preview applies order, hidden controls, and bottom placement")
    await check_dock_dividers(shown, hidden, bar)

    if not await tap_named(game.ui, "DoneDockSettings"): return
    if not await tap_named(space, "Workspace%d" % space.pages.current()) or not await tap_named(space, "CustomizeDock"): return
    shown = game.ui.find_child("ShownDockItems", true, false)
    hidden = game.ui.find_child("HiddenDockItems", true, false)
    applications = shown.find_child("DockItem_applications", true, false)
    await drag_dock(applications, hidden.get_global_rect().get_center())
    check("applications" not in db.settings.dock_items and space.dock._tasks.is_empty()
        and space.pages.members() == window_ids, "Hiding Applications removes its dock buttons and keeps the windows open")
    applications = hidden.find_child("DockItem_applications", true, false)
    if not await tap_named(applications, "ToggleDockItem"): return
    check(db.settings.dock_items.back() == "applications" and space.dock._tasks.keys() == window_ids,
        "The Show button restores all app buttons at the end of the dock")
    if not await tap_named(game.ui, "DoneDockSettings"): return
    var patch := OS.get_environment("NOOKEN_GAME_CONFIG")
    if patch != output.path_join("game.local.toml"): return
    var docked_height: float = space.room().size.y
    var override := FileAccess.open(patch, FileAccess.WRITE)
    if not override:
        check(false, "Write the scratch dock configuration")
        return
    override.store_string("[profile]\noverride_saved_preferences = true\n[desktop.dock]\nitems = []\n")
    override.close()
    await pause(1.2)
    check(not space.dock._shown and space.dock.reserved_height() == 0. and space.room().size.y > docked_height,
        "An empty managed list hides the dock and releases the work area")
    game.open("settings",{"category":"desktop"})
    if not await tap_named(game.ui, "OpenDockSettings"): return
    var reset: Button = game.ui.find_child("ResetDockItems", true, false)
    check(reset.disabled and not db.settings.dock_items.is_empty() and not bar.is_visible_in_tree(),
        "Settings can open the editor with no dock and the file override preserves saved items")
    DirAccess.remove_absolute(patch)
    await pause(1.2)
    if not await tap_named(game.ui, "ResetDockItems"): return
    check(not db.prefs("settings").has("dock_items") and space.dock.items == space.dock.Items.DEFAULT,
        "Reset items restores the configured defaults")

func check_dock_dividers(shown: ScrollContainer, hidden: ScrollContainer, bar: Control) -> void:
    var add: Control = game.ui.find_child("AddDockDivider", true, false)
    var applications: Control = shown.find_child("DockItem_applications", true, false)
    if not add or not applications:
        check(false, "Find the divider source and Applications row")
        return
    var stock_count: int = space.dock.items.count("divider")
    var first := applications.get_global_rect().position + Vector2(50, 6)
    await drag_dock(add, first)
    var entries: Array = db.prefs("settings").get("dock_items", [])
    var preview_row := bar.find_child("DockGroup1",true,false).get_child(0)
    var leading: Control = preview_row.get_child(0)
    check(entries.slice(0, 3) == ["divider", "applications", "new"] and entries.count("divider") == stock_count + 1
        and String(leading.name).begins_with("Divider") and not leading.is_visible_in_tree(),
        "A divider at the start stays in the layout without leaving a line on its edge")
    var divider: Control = shown.find_child("DockItem_divider_0", true, false)
    var find: Control = shown.find_child("DockItem_new", true, false)
    await drag_dock(divider, find.get_global_rect().end - Vector2(55, 5))
    check(db.settings.dock_items.slice(0, 3) == ["applications", "new", "divider"],
        "Moving a divider puts it exactly between the chosen controls")
    divider = shown.find_child("DockItem_divider_0", true, false)
    await drag_dock(divider, hidden.get_global_rect().get_center())
    check(db.settings.dock_items.count("divider") == stock_count,
        "Dropping a divider in Hidden removes only that divider")
    var bottom := Vector2(shown.get_global_rect().get_center().x, shown.get_global_rect().end.y - 5.)
    await drag_dock(add, bottom, .75)
    check(shown.scroll_vertical > 0 and db.settings.dock_items.back() == "divider",
        "Dragging to the edge scrolls the list and places a divider at the end")

func drag_dock(source: Control, target: Vector2, hold := 0., feedback := false) -> void:
    if not source:
        check(false, "Find the dock row to drag")
        return
    var start := source.get_global_rect().position + Vector2(16, source.size.y * .5)
    await move_pointer(start)
    await _button(start, MOUSE_BUTTON_LEFT, true)
    var previous := start
    for point in [start.lerp(target, .35), target]:
        var motion := InputEventMouseMotion.new()
        motion.position = point
        motion.global_position = point
        motion.relative = point - previous
        motion.button_mask = MOUSE_BUTTON_MASK_LEFT
        root.push_input(motion, true)
        previous = point
        await process_frame
    if hold > 0.: await pause(hold)
    if feedback:
        check(root.gui_is_dragging() and source.modulate.a < 1., "Dragging keeps a faded copy of the source row")
    var name_ := source.name
    var released := Time.get_ticks_msec()
    await _button(target, MOUSE_BUTTON_LEFT, false)
    if feedback:
        await check_row_motion(name_, released)
    else:
        await pause(.2)


func check_row_motion(row_name: StringName, released: int) -> void:
    # The editor defers rebuilding the list, then starts the tween after layout.
    # Sample painted frames and allow for scheduling the first and last draw.
    var duration := roundi(1000. * DockPaint.seconds(preload("res://ui/settings/dock_editor.gd").REORDER_SECONDS))
    var deadline := released + duration + 750
    var displaced := -1
    var settled := -1
    var peak := 0.
    while Time.get_ticks_msec() < deadline:
        await RenderingServer.frame_post_draw
        var row := game.ui.find_child(row_name, true, false) as Control
        if not row or not row.is_visible_in_tree(): continue
        peak = maxf(peak, row.position.length())
        if displaced < 0 and peak > 1.: displaced = Time.get_ticks_msec()
        if displaced >= 0 and row.position.is_zero_approx():
            settled = Time.get_ticks_msec()
            break
    var elapsed := settled - released
    print("MEASURE dock_reorder duration_ms=",duration," elapsed_ms=",elapsed," peak_px=",peak)
    check(displaced >= 0 and settled > displaced and elapsed >= duration * .75 and settled <= deadline,
        "The reordered row animates from its drop position and settles at the destination")


func scroll_wheel(at: Vector2, button: MouseButton) -> void:
    for pressed in [true,false]:
        var event := InputEventMouseButton.new()
        event.position = at
        event.global_position = at
        event.button_index = button
        event.shift_pressed = true
        event.pressed = pressed
        root.push_input(event,true)
        await process_frame
    await pause(.3)


func pan_strip(work: Rect2) -> void:
    var density: Vector2 = space.density()
    var at := work.get_center() / density
    var motion := InputEventMouseMotion.new()
    motion.relative = Vector2(-work.size.x * .24 / density.x,0.)
    motion.position = at + motion.relative
    motion.global_position = motion.position
    motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
    await _button(at,MOUSE_BUTTON_MIDDLE,true,true)
    root.push_input(motion,true)
    await process_frame
    var view = space.views[desk.selected]
    var off_left := Vector2(work.position.x - 1.,work.get_center().y) / density
    check(view.visible and view.bounds.position.x < work.position.x and not space.hit(off_left),
        "A partially visible tile stays full size and yields no hit outside the viewport")
    await shot("niri-columns")
    await _button(motion.position,MOUSE_BUTTON_MIDDLE,false)
    await pause(.35)
