extends Control
## Adapter for the game's native feed pump. It owns just one input seat and
## the sandbox's own app profiles. Configuring the bridge acquires a directory
## lock without loading a world, creating props or restoring a game session.
const Platform := preload("res://desktop/platform.gd")
const Feeds := preload("res://desktop/feeds.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const Surface := preload("res://sandbox/desktop/surface.gd")
const Frame := preload("res://sandbox/desktop/window_frame.gd")

var desk
var feeds: Feeds
var choices := []
var ready_catalog := true
var _revision := ""
var _catalog_at := 0
var _pending := ""
var _display_token := ""
var _display_deadline := 0
var _captures := {}
var _surfaces: Dictionary[int, Surface] = {}
var _selected := -1
var _input

# Feeds delivers compositor events to the monitor and workspace controllers.
# In this scene both are the same canvas, with no exclusive fullscreen path.
var db := {}
var work_focus := preload("res://desktop/work_focus.gd").new()
var monitors:
    get: return self
var workspace:
    get: return self
var showing: bool:
    get: return not _surfaces.is_empty()
var tiled: bool:
    get: return desk.tiled
var native_windows
var _next_check := 0


func setup(manager, profile: String) -> void:
    desk = manager
    mouse_filter = MOUSE_FILTER_IGNORE
    set_process(false)
    if DisplayServer.get_name() == "headless" or Platform.trial(): return
    if Platform.hosted(): db.native = load("res://desktop/presenter.gd").new()
    elif ClassDB.class_exists(&"IslandBridge"): db.native = ClassDB.instantiate(&"IslandBridge")
    else: return
    if not db.native.has_method("desktop_command"): return
    if not profile: profile = Platform.profile().path_join("Sandbox")
    var reply: Dictionary = JSON.parse_string(db.native.configure(profile))
    if _failed(reply): return
    _input = ClassDB.instantiate(&"NookenAppInput")
    native_windows = ClassDB.instantiate(&"NookenNativeWindows")
    work_focus.setup(self)
    feeds = Feeds.new()
    feeds.process_priority = process_priority - 1
    add_child(feeds)
    feeds.setup(self)
    feeds.direct._available = false
    if feeds.nested: refresh_apps()
    elif OS.get_name() == "Windows":
        choices.append({"kind":"calculator", "title":L10n.text("Calculator")})


func _failed(reply: Dictionary) -> bool:
    if not reply.has("error"): return false
    desk.notice.emit(reply.error)
    return true


func refresh_apps() -> void:
    if not feeds: return
    if feeds.nested:
        if ready_catalog: _catalog(feeds._call("catalog", -1, _revision))
        return
    # On desktop capture hosts, ask for titles only when Apps is opened.
    choices.clear()
    _captures.clear()
    if OS.get_name() == "Windows":
        choices.append({"kind":"calculator", "title":L10n.text("Calculator")})
    for item: Dictionary in feeds.windows():
        var key := "capture-" + str(item.token)
        _captures[key] = item
        choices.append({"kind":key, "title":item.title})
    if feeds.last_problem: desk.notice.emit(feeds.last_problem)
    desk.changed.emit()


func _catalog(reply: Dictionary) -> void:
    ready_catalog = not reply.get("pending", false)
    _catalog_at = Time.get_ticks_msec() + 80
    if not ready_catalog: set_process(true)
    if _failed(reply) or not reply.has("apps"): return
    Apps.update(reply.apps, reply.get("icons", {}), reply.get("stock", []), reply.get("default_browser", ""))
    _revision = str(int(reply.get("revision", 0)))
    choices.clear()
    for item: Array in Apps.entries():
        choices.append({"kind":item[0], "title":item[1]})
    desk.changed.emit()


func launch(kind: String) -> bool:
    if not feeds or _pending or not choices.any(func(item): return item.kind == kind): return false
    # The Mac picker includes both open windows and installed applications.
    # Only a window token can be bound, never a desktop app catalog key.
    var item: Dictionary = _captures.get(kind, {})
    if item and not item.get("launch", false): return _attach(item.token, kind)
    var reply := feeds.launch(item.get("token", kind), "sandbox")
    if _failed(reply): return false
    if reply.get("pending", false):
        _pending = kind
        set_process(true)
        return true
    return _attach(reply.get("token", ""), kind)


func _attach(token: String, kind: String) -> bool:
    if not token: return false
    if OS.get_name() != "macOS": return _bind(token, kind, desk.workspace, true)
    var access := feeds._call("permissions")
    if not access.get("screen", false) or not access.get("control", false):
        desk.notice.emit(L10n.text("Allow viewing and control before connecting a window."))
        return false
    _pending = kind
    _display_token = token
    _display_deadline = Time.get_ticks_msec() + 5000
    set_process(true)
    return true


func _poll_launch(now: int) -> void:
    if _display_token:
        var state := feeds._call("prepare_display")
        if not _failed(state):
            if now >= _display_deadline:
                desk.notice.emit(L10n.text("The app display did not become ready. Try Mac desktop."))
            elif state.get("pending", false): return
            else: _bind(_display_token, _pending, desk.workspace, true)
        feeds._call("cancel_display")
        _display_token = ""
        _pending = ""
        return
    var result := feeds.launch_status()
    if result.get("pending", false): return
    var kind := _pending
    _pending = ""
    if not _failed(result): _attach(result.get("token", ""), kind)


func _bind(token: String, kind: String, page: int, activate: bool) -> bool:
    if not token: return false
    for existing: int in _surfaces:
        if feeds.info(existing).get("token") == token:
            return not activate or desk.focus(_view(existing).id)
    var slot := 0
    while _surfaces.has(slot): slot += 1
    var info := feeds.bind_window(slot, token)
    if _failed(info): return false
    var surface := Surface.new()
    surface.setup(self, slot)
    _surfaces[slot] = surface
    if not kind: kind = Apps.presentation_kind(info)
    desk.attach(slot, kind, _title(info, kind), surface, page, activate)
    set_process(true)
    return true


func _title(info: Dictionary, kind: String) -> String:
    var caption: String = info.get("title", "").strip_edges()
    return caption if caption else Apps.display_name(kind)


func _view(slot: int) -> Frame:
    return desk.frame("app%d" % slot)


func focus_target(view: Frame) -> Frame:
    var target: int = native_windows.focus_target(view.slot, feeds.clients)
    return _view(target) if _surfaces.has(target) else view


func suspend(slot: int, value: bool) -> bool:
    return not feeds.nested or not _failed(feeds.suspend(slot, value))


func request_close(slot: int) -> void:
    if feeds.nested: _failed(feeds.close_app(slot))
    else: _release(slot)


func _release(slot: int) -> void:
    if _selected == slot: blur()
    native_windows.forget(slot)
    feeds.release(slot)
    _surfaces.erase(slot)
    desk.detach(_view(slot).id)


func covered_slots() -> Array[int]:
    var hidden: Array[int] = []
    for slot: int in _surfaces:
        if not _surfaces[slot].is_visible_in_tree(): hidden.append(slot)
    return hidden


func _arrivals() -> void:
    while native_windows.has_pending():
        var item: Dictionary = native_windows.next_window(feeds.clients, {
            "held":_input.held() != 0, "selected":_selected, "using":_selected >= 0})
        if not item or not native_windows.reserve(item.token): return
        var parent := _view(item.origin)
        _bind(item.token, "", parent.workspace if parent else desk.workspace, item.focus)


func _process(_delta: float) -> void:
    var now := Time.get_ticks_msec()
    if not ready_catalog and now >= _catalog_at:
        _catalog(feeds._call("catalog_poll", -1, _revision))
    if _pending: _poll_launch(now)
    _arrivals()
    var poll := now >= _next_check
    if poll: _next_check = now + 125
    for slot: int in _surfaces.keys():
        var info := feeds.info(slot)
        var view := _view(slot)
        if poll:
            if info.get("state") in ["closed", "error"]:
                _failed(info)
                _release(slot)
                continue
            if feeds.nested and info.get("minimized", false) and not view.minimized: desk.minimize(view.id)
            var title := _title(info, view.kind)
            if view.title != title:
                view.rename_window(title)
                desk.changed.emit()
        if not view.visible: continue
        _surfaces[slot].update_client(info, feeds.texture(slot))
        if slot != _selected: continue
        if _input.pending() and info.get("state") == "live":
            select(slot)
        elif _input.keyboard() and feeds.active != slot:
            # A desktop capture can lose its native seat during a resize.
            # Drop stale held keys and let the next press reacquire focus.
            _input.blur()
    if _surfaces.is_empty() and ready_catalog and not _pending: set_process(false)


func select(slot: int) -> void:
    _selected = slot
    if _input.request(feeds.info(slot).get("state") != "live", false):
        var accepted := feeds.focus(slot)
        _input.focused(accepted)
        if not accepted and feeds.last_problem: desk.notice.emit(feeds.last_problem)


func blur() -> void:
    _selected = -1
    if not feeds: return
    _input.blur()
    feeds.blur()


func key(event: InputEventKey) -> bool:
    if _selected < 0: return false
    if event.pressed and not event.echo and not _input.keyboard(): select(_selected)
    var code := event.physical_keycode if event.physical_keycode else event.keycode
    if _input.allows_key(code, event.pressed) and feeds.key(_selected, event) and event.pressed:
        _input.pressed(code)
    return true


func pointer(slot: int, event: InputEventMouse, at: Vector2i, point: Vector2) -> void:
    if _selected != slot: return
    var button := event as InputEventMouseButton
    var index := button.button_index if button else MOUSE_BUTTON_NONE
    var down := button != null and button.pressed
    # Never deliver a stale mouse-up to a client selected mid-gesture.
    var route: String = _input.pointer(slot, slot, at, index, down, feeds.info(slot).get("state") == "live", feeds.nested)
    if route == "Activate": select(slot)
    elif route != "Client": return
    var sent := feeds.pointer(slot, event, at)
    _input.delivered(slot, index, down, sent, point, at)


func captured(event: InputEventMouse) -> bool:
    if _selected < 0 or not _input.held(): return false
    var surface := _surfaces[_selected]
    var at := surface.pixel(event.position - surface.global_position)
    if not feeds.nested: at = at.clamp(surface.source.position, surface.source.end - Vector2i.ONE)
    pointer(_selected, event, at, event.position)
    return true


func take_client_window_move() -> void:
    if _selected < 0 or not _input.movable(_selected): return
    if not feeds._call("take_move", _selected).get("requested", false): return
    var release := InputEventMouseButton.new()
    release.button_index = MOUSE_BUTTON_LEFT
    if not feeds.pointer(_selected, release, _input.pixel()): return
    var move: Dictionary = _input.take_move(_selected)
    if move:
        feeds.cursor.leave()
        desk.begin_drag(_view(_selected), move.press)


func open_request(request: Dictionary) -> void:
    if request.has("token") and not request.get("background", false):
        _bind(request.token, "", desk.workspace, true)


func portal_picker(request: Dictionary) -> void:
    # No sharing or island file picker in this scene. Always answer so the
    # client is free to continue and never inherits another client's grant.
    if not request.get("cancelled", false):
        feeds._call("portal_reply", int(request.slot), JSON.stringify({
            "token":request.token, "id":int(request.id), "status":"cancelled"}))
