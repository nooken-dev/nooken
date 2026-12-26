extends Control
## An output's canvas owns the same FlatWindow nodes used by the main desk.
## The client's seat, session, texture and token stay with the existing feed.

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Layout := preload("res://desktop/window_layout.gd")
const View := preload("res://desktop/flat_window.gd")

var views := {}
var _windows = ClassDB.instantiate(&"LandsideCompanionWindows")
var _expansion := preload("res://desktop/window_expansion.gd").new()
var zoomed: int:
    get: return _windows.zoomed()
var fullscreen_id: int:
    get: return _windows.fullscreen_id()
var page: int:
    get: return _windows.page()
var keys
var sessions
var _host
var _desk
var _feeds
var _grab: View:
    get: return views.get(_windows.grabbed())
var _guide: Panel


func setup(host, workspace) -> void:
    _host = host
    _expansion.settled.connect(_host.sync_camera_coverage)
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
    _windows.attach(view.id)
    view.move_to_canvas(self, self, at)
    _sync_views()


func take_view(slot: int) -> View:
    var view: View = views.get(slot)
    if not view: return null
    if _grab == view: release_pointer()
    _expansion.cancel()
    view.hide_view()
    views.erase(slot)
    _windows.detach(slot)
    _sync_views()
    return view


func update_view(slot: int, screen, info: Dictionary) -> void:
    var view: View = views.get(slot)
    if not view: return
    if zoomed == slot and _desk.workspace.hidden(slot):
        _suspended(slot)
        return
    var visible_here := _shows(slot)
    if _expansion.retained(view) and _windows.behind_zoom(slot, _desk.workspace.hidden(slot)): return
    if view.visible != visible_here:
        _sync_views()
    if not visible_here: return
    if _host.windows.get(slot, {}).get("title") != info.get("title", ""):
        _host.refresh_tasks()
    var replaced: bool = view.source != screen.region or view._texture != screen.video.albedo_texture
    if _windows.needs_frame(slot, info.get("frames", 0), replaced):
        view.refresh(screen, info)
        _host.request_frame()


func request_frame() -> void:
    _host.request_frame()


func _shows(slot: int) -> bool:
    return _windows.shows(slot, _desk.workspace.hidden(slot))


func _apply_frame(view: View, animate: bool, refit: bool) -> void:
    var frame := Rect2()
    if _windows.can_restore(view.id):
        frame = _windows.frame(view.id, room(), Vector2(get_window().size), _desk.workspace.tile_gap(), Layout.tile_size())
    if view.allocated != frame: view.assign(frame, animate)
    # A deferred dock reservation can arrive after a live resize has begun.
    # Refit to the new room without cancelling the seat's active gesture.
    elif refit: view.refit(view == _grab and view._drag)


func covers_camera() -> bool:
    return _windows.covers_camera(_expansion.moving())


func _sync_views(animate := false) -> void:
    _expansion.cancel()
    var obscured: Array[View] = []
    var grabbed := _grab
    if grabbed and not _shows(grabbed.id): release_pointer()
    for slot: int in views:
        var view: View = views[slot]
        if _shows(slot):
            var shown := view.visible
            if not shown: view.show()
            _apply_frame(view, animate and shown, not shown)
        elif view.visible:
            obscured.append(view)
    var front: View = views.get(zoomed)
    var moving := _expansion.begin(front)
    for view: View in obscured:
        if moving and _windows.behind_zoom(view.id, _desk.workspace.hidden(view.id)):
            _expansion.retain(view, _feeds.cursor)
        else:
            view.hide_view()
    _host.sync_camera_coverage()
    _host.refresh_tasks()

func _resize_views() -> void:
    for slot: int in views:
        if _shows(slot): _apply_frame(views[slot], false, true)
    _host._repaint()


func task_list() -> Dictionary:
    var result := {}
    var front := zoomed
    for slot: int in _windows.members():
        var info: Dictionary = _feeds.info(slot)
        result[slot] = {"title": info.get("title", ""), "token": info.get("token", ""),
            "hidden": _desk.workspace.hidden(slot), "fullscreen": front == slot}
    return result


func workspace_list() -> Array:
    var result: Array = []
    for index: int in _windows.pages():
        result.append({"index": index, "name": str(index)})
    return result


func choose_page(index: int, move := false) -> void:
    var moving: int = _host._displays.focused_app() if move else -1
    if not _windows.choose_page(index, moving): return
    _host._displays.clear_app_focus(_host.connector)
    _sync_views()
    var first: int = _windows.first_visible(views.keys().filter(_desk.workspace.hidden))
    if first >= 0: focus_slot(first)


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
    if not _windows.focus(slot): return false
    _host._displays.activate_app(slot)
    view.move_to_front()
    _sync_views(true)
    return true


func refresh_selection(selected: int) -> void:
    for slot: int in views: views[slot].highlight(slot == selected)
    _host.refresh_tasks()


func minimize(slot: int) -> void:
    if not views.has(slot) or _desk.workspace.hidden(slot): return
    var result: Dictionary = _feeds.suspend(slot, true)
    if result.has("error"):
        views[slot].warn(result.error)
        return
    _suspended(slot)


func _suspended(slot: int) -> void:
    if _windows.minimize(slot, _host._displays.focused_app()): _host._displays.clear_app_focus(_host.connector)
    _sync_views()


func close_app(slot: int) -> void:
    var target: int = _desk.workspace.native_windows.focus_target(slot)
    if not focus_slot(target) or target != slot: return
    var result: Dictionary = _feeds.close_app(slot)
    if result.has("error"): views[slot].warn(result.error)


func open_launcher() -> void:
    _host.open_page("launcher")


func room() -> Rect2:
    var reserved: float = _host.dock.reserved_height() * _density().y
    return _windows.room(Vector2(get_window().size), Layout.margin(), reserved, _host.dock.edge == "top")


func _density() -> Vector2:
    return Vector2(get_window().size) / get_viewport_rect().size.max(Vector2.ONE)


func zoom(slot: int, fullscreen := false) -> void:
    if not focus_slot(slot): return
    if _windows.zoom(slot, _host._displays.focused_app(), fullscreen): _sync_views(true)


func compact_agent(_slot: int) -> bool:
    return false


func is_tile(_slot: int) -> bool:
    return false


func can_restore_drag(slot: int) -> bool:
    return _windows.can_restore(slot)


func unsnap(slot: int) -> void:
    _windows.unsnap(slot)


func restore_drag(slot: int) -> void:
    unsnap(slot)
    _sync_views()


func save_floating(_slot: int, _point: Vector2, _pixels: Vector2i) -> void:
    # The live node owns its placement on this output for the session.
    _host._repaint()


func _snap(point: Vector2) -> Rect2:
    if not Config.flag("desktop.layout", "snap_windows", true): return Rect2()
    var distance := Config.number("desktop.layout", "snap_distance_px", 24., 4., 72.)
    return _windows.snap(room(), point, distance, _density().x, _desk.workspace.tile_gap(), Layout.tile_size())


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
    if not area.has_area() or not _windows.pin(slot, room(), area): return
    views[slot].remember_floating(origin)
    _sync_views(true)


func frame_cancelled(slot: int) -> void:
    _windows.frame_handled(slot, false)


func release_pointer() -> void:
    var grabbed := _grab
    var pending: Dictionary = _windows.release_pointer()
    if grabbed: grabbed.cancel()
    if pending and _feeds.active == pending.slot:
        for button: int in pending.buttons:
            _release_button(pending.slot, button, pending.pixel)
    if _feeds.cursor.custom_viewport == get_window(): _feeds.cursor.use_viewport()


func _release_button(slot: int, button: int, pixel: Vector2i) -> void:
    var release := InputEventMouseButton.new()
    release.button_index = button as MouseButton
    _feeds.pointer(slot, release, pixel)


func _input(event: InputEvent) -> void:
    if not _host.visible or _host._modal or _host.owns_dialog() or not _desk.app.initialized: return
    if event is InputEventKey:
        if _host.dock.menu_has_focus(): return
        if send_key(event): get_viewport().set_input_as_handled()
    elif event is InputEventMouse:
        if not _grab and _host.dock.accepts(event): return
        if _pointer(event):
            _host._repaint()
            get_viewport().set_input_as_handled()
    elif event is InputEventPanGesture and not _grab:
        var view := _view_at(event.position)
        if view and _feeds.active == view.id:
            var hit := view.hit(event.position)
            if hit.get("inside", false) and _feeds.scroll(view.id, event, hit.pixel, event.delta):
                get_viewport().set_input_as_handled()
        elif not view and _host.camera and not _host.camera.covered:
            _host.camera._handle_input(event)


func send_key(event: InputEventKey) -> bool:
    var slot: int = _host._displays.focused_app()
    var code := event.physical_keycode if event.physical_keycode else event.keycode
    keys.track_alt(event)
    var action: String = keys.bindings.lookup(event) if event.pressed and keys.bindings else ""
    match _windows.key(slot, _feeds.active, code, event.pressed, event.echo, action):
        "Ignore": return false
        "Client": return _feeds.key(slot, event)
        "Cancel": views[slot].cancel()
        "Close": close_app(slot)
        "Minimize": minimize(slot)
        "Maximize": zoom(slot)
        "Fullscreen": zoom(slot, true)
        "Launcher": open_launcher()
        "Next": focus_slot(_windows.cycle_window(slot, 1))
        "Previous": focus_slot(_windows.cycle_window(slot, -1))
        "NextPage": choose_page(_windows.cycle_page(1))
        "PreviousPage": choose_page(_windows.cycle_page(-1))
    return true


func _view_at(point: Vector2) -> View:
    for index in range(get_child_count() - 1, -1, -1):
        var view := get_child(index) as View
        if view and view.id >= 0 and view.visible and not _expansion.retained(view) and not view.hit(point).is_empty(): return view
    return null


func _pointer(event: InputEventMouse) -> bool:
    var grabbed := _grab
    var view := grabbed if is_instance_valid(grabbed) else _view_at(event.position)
    var button := event as InputEventMouseButton
    var command: String = keys.pointer_command(button, true) if button and not grabbed else "Ignore"
    if command in ["PreviousPage", "NextPage"]:
        choose_page(_windows.cycle_page(-1 if command == "PreviousPage" else 1))
        return true
    if not view:
        if _feeds.cursor.custom_viewport == get_window(): _feeds.cursor.leave()
        if button and button.pressed: _host._displays.clear_app_focus(_host.connector)
        if _host.camera and not _host.camera.covered: _host.camera._handle_input(event)
        return false
    var pressed := button != null and button.pressed
    var route: String = _windows.pointer(view.id, pressed)
    if route == "Ignore": return false
    var held := route == "Client"
    if not held:
        if event is InputEventMouseMotion: view.hover_edge_actions(event.position)
        if route == "Focus":
            if not focus_slot(view.id) or _host._displays.focused_app() != view.id: return true
        if command in ["Move", "Resize"]:
            var point: Vector2 = event.position * view.density
            var edge := Vector2.ZERO
            if command == "Resize":
                if not view._resize_ok: return true
                edge = keys.resize_corner(view, point)
            view.begin_drag(point, edge, button.button_index)
            _windows.frame_handled(view.id, view._drag)
            return true
        if view.wants_gui(event): return false
        if view.handle(event):
            _windows.frame_handled(view.id, view._drag)
            return true
    var hit := view.hit(event.position, held)
    if not hit.get("inside", false) and not held:
        if _feeds.cursor.custom_viewport == get_window(): _feeds.cursor.leave()
        return false
    _feeds.cursor.use_viewport(get_window())
    var pixel: Vector2i = hit.pixel if hit.has("pixel") else _windows.last_pixel()
    if pixel.x < 0 and not held: return false
    if event is InputEventMouseMotion and held and _windows.can_take_move():
        if _feeds._call("take_move", view.id).get("requested", false):
            var move: Dictionary = _windows.take_move(view.id)
            if move.is_empty(): return true
            _release_button(view.id, MOUSE_BUTTON_LEFT, move.pixel)
            _feeds.cursor.leave()
            view.begin_drag(move.press * view.density, Vector2.ZERO, MOUSE_BUTTON_LEFT)
            view._motion(event.position * view.density)
            return true
    var sent: bool = _feeds.pointer(view.id, event, pixel)
    if not sent and event is InputEventMouseMotion: _feeds.cursor.hover(view.id, pixel)
    if held or button:
        _windows.delivered(view.id, button.button_index if button else MOUSE_BUTTON_NONE, pressed, sent, event.position, pixel)
    return sent or button != null
