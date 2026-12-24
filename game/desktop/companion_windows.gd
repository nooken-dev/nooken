extends Control
## An output's canvas owns the same FlatWindow nodes used by the main desk.
## The client's seat, session, texture and token stay with the existing feed.

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Layout := preload("res://desktop/window_layout.gd")
const View := preload("res://desktop/flat_window.gd")

var views := {}
var zoomed := -1
var fullscreen_id := -1
var page := 1
var keys
var sessions
var _host
var _desk
var _feeds
var _pages := {}
var _frames := {}
var _held := 0
var _grab: View
var _last_pixel := Vector2i.ZERO
var _press_at := Vector2.ZERO
var _key_claims := {}
var _guide: Panel


func setup(host, workspace) -> void:
    _host = host
    _desk = workspace.desk
    _feeds = workspace.feeds
    keys = workspace.keys
    sessions = workspace.sessions
    name = "AppWindows"
    mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(self)
    _guide = U.panel(self, U.CLEAR)
    _guide.add_theme_stylebox_override("panel", U.plate(&"desktop.snap_preview", U.R_CHIP, 0, 0, 0, &"desktop.snap_preview_edge", U.SELECT))
    _guide.hide()
    get_window().size_changed.connect(_resize_views)


func add_view(view: View, at: Variant) -> void:
    views[view.id] = view
    _pages[view.id] = page
    view.move_to_canvas(self, self, at)
    _sync_views()


func take_view(slot: int) -> View:
    var view: View = views.get(slot)
    if not view: return null
    if _grab == view: release_pointer()
    view.hide_view()
    views.erase(slot)
    _pages.erase(slot)
    _frames.erase(slot)
    unsnap(slot)
    _sync_views()
    return view


func update_view(slot: int, screen, info: Dictionary) -> void:
    var view: View = views.get(slot)
    if not view: return
    var visible_here := _shows(slot)
    if view.visible != visible_here:
        _sync_views()
    if not visible_here: return
    if _host.windows.get(slot, {}).get("title") != info.get("title", ""):
        _host.refresh_tasks()
    var frame: int = info.get("frames", 0)
    if frame != _frames.get(slot, -1) or view.source != screen.region or view._texture != screen.video.albedo_texture:
        _frames[slot] = frame
        view.refresh(screen, info)
        _host.request_frame()


func _shows(slot: int) -> bool:
    return _pages.get(slot) == page and (zoomed < 0 or zoomed == slot) and not _desk.workspace.hidden(slot)


func _sync_views() -> void:
    if _grab and not _shows(_grab.id): release_pointer()
    for slot: int in views:
        var view: View = views[slot]
        if _shows(slot):
            if not view.visible:
                view.show()
                view.refit()
        elif view.visible:
            view.hide_view()
    _host.sync_camera_coverage()
    _host.refresh_tasks()

func _resize_views() -> void:
    for slot: int in views:
        if zoomed == slot: views[slot].assign(_zoom_frame())
        else: views[slot].refit()
    _host._repaint()


func task_list() -> Dictionary:
    var result := {}
    for slot: int in views:
        if _pages.get(slot) == page:
            var info: Dictionary = _feeds.info(slot)
            result[slot] = {"title": info.get("title", ""), "token": info.get("token", ""),
                "hidden": _desk.workspace.hidden(slot), "fullscreen": zoomed == slot}
    return result


func workspace_list() -> Array:
    var used: Array = _pages.values()
    if page not in used: used.append(page)
    used.sort()
    var result: Array = []
    for index: int in used:
        if not result.is_empty() and result[-1].index == index: continue
        result.append({"index": index, "name": str(index)})
    return result


func choose_page(index: int, move := false) -> void:
    if index < 1 or index > 10: return
    var focused: int = _host._displays.focused_app()
    if move and focused in views: _pages[focused] = index
    if page == index: return
    if zoomed >= 0: restore_drag(zoomed)
    page = index
    _host._displays.clear_app_focus(_host.connector)
    _sync_views()
    for slot: int in task_list():
        if _shows(slot):
            focus_slot(slot)
            break


func focus_slot(slot: int) -> bool:
    slot = _desk.workspace.native_windows.focus_target(slot)
    var view: View = views.get(slot)
    if not view:
        var output: String = _host._displays.app_display(slot)
        if output == _host.connector: return false
        if not output.is_empty(): return _host._displays.focus_app(slot)
        if not _feeds.info(slot).is_empty(): _desk.workspace.open_view(slot)
        return false
    if _desk.workspace.hidden(slot):
        var result: Dictionary = _feeds.suspend(slot, false)
        if result.has("error"):
            view.warn(result.error)
            return false
    if zoomed >= 0 and zoomed != slot: restore_drag(zoomed)
    page = _pages[slot]
    _host._displays.activate_app(slot)
    view.move_to_front()
    _sync_views()
    return true


func refresh_selection(selected: int) -> void:
    for slot: int in views: views[slot].highlight(slot == selected)
    _host.refresh_tasks()


func minimize(slot: int) -> void:
    if _desk.workspace.hidden(slot): return
    var result: Dictionary = _feeds.suspend(slot, true)
    if result.has("error"):
        views[slot].warn(result.error)
        return
    if zoomed == slot: restore_drag(slot)
    if slot == _host._displays.focused_app(): _host._displays.clear_app_focus(_host.connector)
    _sync_views()


func close_app(slot: int) -> void:
    var target: int = _desk.workspace.native_windows.focus_target(slot)
    if not focus_slot(target) or target != slot: return
    var result: Dictionary = _feeds.close_app(slot)
    if result.has("error"): views[slot].warn(result.error)


func open_launcher() -> void:
    _host.open_page("launcher")


func room() -> Rect2:
    var density := _density()
    var inset := Vector2.ONE * Layout.margin()
    var reserved: float = ceilf(_host.dock.reserved_height() * density.y)
    var extent := Vector2(get_window().size) - inset * 2. - Vector2(0., reserved)
    if _host.dock.edge == "top": inset.y += reserved
    return Rect2(inset, extent.max(Vector2(160, 120)))


func _density() -> Vector2:
    return Vector2(get_window().size) / get_viewport_rect().size.max(Vector2.ONE)


func _zoom_frame() -> Rect2:
    return Rect2(Vector2.ZERO, Vector2(get_window().size)) if fullscreen_id >= 0 else room()


func zoom(slot: int, fullscreen := false) -> void:
    if not focus_slot(slot): return
    if zoomed == slot and (fullscreen_id == slot) == fullscreen:
        restore_drag(slot)
    else:
        zoomed = slot
        fullscreen_id = slot if fullscreen else -1
        views[slot].assign(_zoom_frame(), true)
    _sync_views()


func compact_agent(_slot: int) -> bool:
    return false


func is_tile(_slot: int) -> bool:
    return false


func can_restore_drag(slot: int) -> bool:
    return views[slot].allocated.has_area()


func unsnap(slot: int) -> void:
    if zoomed == slot:
        zoomed = -1
        fullscreen_id = -1


func restore_drag(slot: int) -> void:
    unsnap(slot)
    views[slot].assign(Rect2())
    _sync_views()


func save_floating(_slot: int, _point: Vector2, _pixels: Vector2i) -> void:
    # The live node owns its placement on this output for the session.
    _host._repaint()


func _snap(point: Vector2) -> Rect2:
    if not Config.flag("desktop.layout", "snap_windows", true): return Rect2()
    var frame := room()
    var distance := Config.number("desktop.layout", "snap_distance_px", 24., 4., 72.)
    var radius := maxf(distance * 2. / 3., distance * _density().x)
    return Layout.snap(frame, point.clamp(frame.position, frame.end), radius, _desk.workspace.tile_gap())


func preview_title(_slot: int, point: Vector2, _locked: bool) -> void:
    var area := _snap(point)
    _guide.visible = area.has_area()
    if _guide.visible:
        _guide.position = area.position / _density()
        _guide.size = area.size / _density()
        _guide.move_to_front()


func cancel_preview() -> void:
    _guide.hide()


func drop_title(slot: int, point: Vector2, _locked: bool, origin: Vector2) -> void:
    cancel_preview()
    var area := _snap(point)
    if not area.has_area(): return
    views[slot].remember_floating(origin)
    if area == room(): zoom(slot)
    else: views[slot].assign(area, true)


func release_pointer() -> void:
    _held = 0
    if _grab: _grab.cancel()
    _grab = null
    _key_claims.clear()
    if _feeds.cursor.custom_viewport == get_window(): _feeds.cursor.use_viewport()


func _input(event: InputEvent) -> void:
    if not _host.visible or _host._modal or _host.owns_dialog() or not _desk.app.initialized: return
    if event is InputEventKey:
        if _host.dock.menu_has_focus(): return
        if send_key(event): get_viewport().set_input_as_handled()
    elif event is InputEventMouse:
        if not _held and not _grab and _host.dock.accepts(event): return
        if _pointer(event):
            _host._repaint()
            get_viewport().set_input_as_handled()
    elif event is InputEventPanGesture and not _held and not _grab:
        var view := _view_at(event.position)
        if view and _feeds.active == view.id:
            var hit := view.hit(event.position)
            if hit.get("inside", false) and _feeds.scroll(view.id, event, hit.pixel, event.delta):
                get_viewport().set_input_as_handled()
        elif not view and _host.camera and not _host.camera.covered:
            _host.camera._handle_input(event)


func send_key(event: InputEventKey) -> bool:
    var slot: int = _host._displays.focused_app()
    if not views.has(slot): return false
    var code := event.physical_keycode if event.physical_keycode else event.keycode
    if not event.pressed and _key_claims.erase(code): return true
    if event.pressed:
        if code == KEY_ESCAPE and _grab and _grab.cancel():
            _grab = null
            return true
        var action: String = keys.bindings.lookup(event) if keys.bindings else ""
        if action in ["close", "close_q", "minimize", "maximize", "fill", "desktop_screens", "launcher", "quick_find"] \
                or _key_claims.has(code):
            _key_claims[code] = true
            if not event.echo:
                match action:
                    "close", "close_q": close_app(slot)
                    "minimize": minimize(slot)
                    "maximize": zoom(slot)
                    "fill": zoom(slot, true)
                    "desktop_screens", "launcher", "quick_find": open_launcher()
            return true
    return _feeds.active == slot and _feeds.key(slot, event)


func _view_at(point: Vector2) -> View:
    for index in range(get_child_count() - 1, -1, -1):
        var view := get_child(index) as View
        if view and view.id >= 0 and view.visible and not view.hit(point).is_empty(): return view
    return null


func _pointer(event: InputEventMouse) -> bool:
    var view := _grab if is_instance_valid(_grab) else _view_at(event.position)
    var button := event as InputEventMouseButton
    if not view:
        if _feeds.cursor.custom_viewport == get_window(): _feeds.cursor.leave()
        if button and button.pressed: _host._displays.clear_app_focus(_host.connector)
        if _host.camera and not _host.camera.covered: _host.camera._handle_input(event)
        return false
    if not _held:
        if event is InputEventMouseMotion: view.hover_edge_actions(event.position)
        if button and button.pressed and not _grab:
            if not focus_slot(view.id) or _host._displays.focused_app() != view.id: return true
        if view.wants_gui(event): return false
        if view.handle(event):
            _grab = view if view._drag else null
            return true
    var hit := view.hit(event.position, _held != 0)
    if not hit.get("inside", false) and not _held:
        if _feeds.cursor.custom_viewport == get_window(): _feeds.cursor.leave()
        return false
    _feeds.cursor.use_viewport(get_window())
    var pixel: Vector2i = hit.get("pixel", _last_pixel)
    if pixel.x < 0 and not _held: return false
    if event is InputEventMouseMotion and _held == MOUSE_BUTTON_MASK_LEFT:
        if _feeds._call("take_move", view.id).get("requested", false):
            var release := InputEventMouseButton.new()
            release.button_index = MOUSE_BUTTON_LEFT
            _feeds.pointer(view.id, release, _last_pixel)
            _feeds.cursor.leave()
            _held = 0
            view.begin_drag(_press_at * view.density, Vector2.ZERO, MOUSE_BUTTON_LEFT)
            view._motion(event.position * view.density)
            return true
    _last_pixel = pixel
    var sent: bool = _feeds.pointer(view.id, event, pixel)
    if not sent and event is InputEventMouseMotion: _feeds.cursor.hover(view.id, pixel)
    if button and button.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE,
            MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
        var mask := 1 << (button.button_index - 1)
        if button.pressed and sent:
            _grab = view
            _held |= mask
            if mask == MOUSE_BUTTON_MASK_LEFT: _press_at = event.position
        elif not button.pressed:
            _held &= ~mask
    if not _held: _grab = null
    return sent or button != null
