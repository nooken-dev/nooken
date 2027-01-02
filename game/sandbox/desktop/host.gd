extends Control
## Adapter for the game's native feed pump. It owns just one input seat and
## the sandbox's own app profiles. Configuring the bridge acquires a directory
## lock without loading a world, creating props or restoring a game session.
const Platform := preload("res://desktop/platform.gd")
const Feeds := preload("res://desktop/feeds.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const Surface := preload("res://sandbox/desktop/surface.gd")
const Frame := preload("res://sandbox/desktop/window_frame.gd")

signal browser_window(slot: int, info: Dictionary)
signal window_released(slot: int)
signal frame_exposed(slot: int)

var desk
var feeds: Feeds
var choices := []
var ready_catalog := true
var screen_off_camera: Callable
var projected_video_slot := -1
var _revision := ""
var _catalog_at := 0
var _pending := ""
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
var keys:
    get: return desk.shortcuts
var showing: bool:
    get: return not _surfaces.is_empty()
var native_windows
var _next_check := 0
var _isolated_browser := false
var _restore_browser_pending := true


func setup(manager, profile: String) -> void:
    desk = manager
    mouse_filter = MOUSE_FILTER_IGNORE
    set_process(false)
    # Sandbox apps always belong to Nooken's Linux compositor. A Windows
    # renderer can present the WSL session, but never enumerate host windows.
    if DisplayServer.get_name() == "headless" or Platform.trial() or not Platform.wayland(): return
    if Platform.hosted(): db.native = load("res://desktop/presenter.gd").new()
    elif ClassDB.class_exists(&"IslandBridge"): db.native = ClassDB.instantiate(&"IslandBridge")
    else: return
    if not db.native.has_method("desktop_command"): return
    var player_profile := Platform.profile().path_join("Sandbox")
    if not profile: profile = player_profile
    _isolated_browser = profile != player_profile
    var reply: Variant = JSON.parse_string(db.native.configure(profile))
    if not reply is Dictionary or _failed(reply): return
    _input = ClassDB.instantiate(&"NookenAppInput")
    native_windows = ClassDB.instantiate(&"NookenNativeWindows")
    work_focus.setup(self)
    feeds = Feeds.new()
    feeds.process_priority = process_priority - 1
    add_child(feeds)
    feeds.setup(self)
    feeds.present_exposed = _present_exposed
    feeds.direct._available = false
    refresh_apps()


func _failed(reply: Dictionary) -> bool:
    if not reply.has("error"): return false
    desk.notice.emit(reply.error)
    return true


func refresh_apps() -> void:
    if feeds and ready_catalog: _catalog(feeds._call("catalog", -1, _revision))


func _catalog(reply: Dictionary) -> void:
    ready_catalog = not reply.get("pending", false)
    _catalog_at = Time.get_ticks_msec() + 80
    if not ready_catalog: set_process(true)
    if _failed(reply): return
    if ready_catalog and _restore_browser_pending:
        _restore_browser_pending = false
        _restore_browser.call_deferred()
    if not reply.has("apps"): return
    Apps.update(reply.apps, reply.get("icons", {}), reply.get("stock", []), reply.get("default_browser", ""))
    _revision = str(int(reply.get("revision", 0)))
    choices.clear()
    for item: Array in Apps.entries():
        choices.append({"kind":item[0], "title":item[1]})
    desk.changed.emit()


func _restore_browser() -> void:
    if feeds._call("sandbox_browser_resume", -1, "qa" if _isolated_browser else "").get("resume", false):
        launch("firefox")


func launch(kind: String) -> bool:
    if not feeds or _pending or not choices.any(func(item): return item.kind == kind): return false
    var options := {"sandbox_qa":true} if kind == "firefox" and _isolated_browser else {}
    var reply := feeds.launch(kind, "sandbox", 0, options)
    if _failed(reply): return false
    if reply.get("pending", false):
        _pending = kind
        set_process(true)
        return true
    return _bind(reply.get("token", ""), kind, desk.workspace, true)


func _poll_launch() -> void:
    var result := feeds.launch_status()
    if result.get("pending", false): return
    var kind := _pending
    _pending = ""
    if not _failed(result): _bind(result.get("token", ""), kind, desk.workspace, true)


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


func client_open(slot: int) -> bool:
    return feeds != null and feeds.info(slot).get("state") in ["live", "starting"]


func focus_target(view: Frame) -> Frame:
    var target: int = native_windows.focus_target(view.slot, feeds.clients)
    return _view(target) if _surfaces.has(target) else view


func suspend(slot: int, value: bool) -> bool:
    return not _failed(feeds.suspend(slot, value))


func request_close(slot: int) -> void:
    _failed(feeds.close_app(slot))


func _release(slot: int) -> void:
    if _selected == slot: blur()
    native_windows.forget(slot)
    feeds.release(slot)
    _surfaces.erase(slot)
    window_released.emit(slot)
    desk.detach(_view(slot).id)


func covered_slots() -> Array[int]:
    var hidden: Array[int] = []
    for slot: int in _surfaces:
        var view := _view(slot)
        if _surfaces[slot].is_visible_in_tree() or slot == projected_video_slot: continue
        if view.has_device and not view.minimized and view.workspace == desk.workspace:
            # The device can still sample this texture when the canvas is hidden.
            if not view.in_world or not feeds.current_image(slot, feeds.texture(slot)) \
                    or not screen_off_camera.is_valid() or not screen_off_camera.call(slot):
                continue
        hidden.append(slot)
    return hidden


func projection_texture(slot: int) -> Texture2D:
    # Keep the published frame available during a resize. The stage's crop
    # follows the title and committed size, and never samples an older size
    # with the crop for a newer frame.
    var texture := feeds.texture(slot)
    var info := feeds.info(slot)
    if not texture or info.get("state") != "live" \
            or not info.get("mapped", false) or info.get("frames", 0) <= 0 \
            or info.get("picture", false) or info.get("suspended", false) or info.get("minimized", false):
        return null
    var size := Vector2(info.get("width", 0), info.get("height", 0))
    return texture if texture.get_size() == size else null


func _update_surface(slot: int, view: Frame, info: Dictionary) -> void:
    if not view.accepts_input(): return
    # Work area changes reuse the previous buffer until the newest geometry settles.
    # An explicit resize can still configure the client during the transition.
    var live_resize: bool = desk.resizing(view)
    _surfaces[slot].update_client(info, feeds.texture(slot), live_resize, view.holds_resize(),
        desk.moving_work_area())


func _present_exposed(slot: int) -> void:
    var view := _view(slot)
    if not view or not _surfaces.has(slot): return
    _update_surface(slot, view, feeds.info(slot))
    frame_exposed.emit(slot)


func _arrivals() -> void:
    while native_windows.has_pending():
        var item: Dictionary = native_windows.next_window(feeds.clients, {
            "held":_input.held() != 0, "selected":_selected, "using":_selected >= 0})
        if not item or not native_windows.reserve(item.token): return
        var parent := _view(item.origin)
        _bind(item.token, "", parent.workspace if parent else desk.workspace, item.focus)


func _minimize_requested(view: Frame) -> void:
    if view.minimized: return
    if desk.can_minimize(view):
        desk.minimize(view.id)
    elif client_open(view.slot):
        # The bridge keeps the native request pending until resume. Clear it
        # without changing focus or reflowing the workspace.
        suspend(view.slot, false)


func _process(_delta: float) -> void:
    var now := Time.get_ticks_msec()
    if not ready_catalog and now >= _catalog_at:
        _catalog(feeds._call("catalog_poll", -1, _revision))
    if _pending: _poll_launch()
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
            if info.get("minimized", false): _minimize_requested(view)
            var title := _title(info, view.kind)
            if view.title != title:
                view.rename_window(title)
                desk.changed.emit()
            if not view.transient and Apps.browser(view.kind):
                browser_window.emit(slot, info)
        _update_surface(slot, view, info)
        if slot != _selected: continue
        if _input.pending() and info.get("state") == "live":
            select(slot)
        elif _input.keyboard() and feeds.active != slot:
            # Drop held keys when the compositor changes focus.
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


func capturing() -> bool:
    return _input != null and _input.held() != 0


func edit(code: Key) -> void:
    if _selected < 0: return
    var terminal: bool = feeds.info(_selected).get("kind", "") in ["terminal", "codex", "opencode", "claude"]
    if terminal and code in [KEY_A, KEY_X]: return
    var modifiers: Array[int] = [KEY_CTRL, KEY_SHIFT] if terminal else [KEY_CTRL]
    send_key(code, modifiers)


func send_key(code: Key, modifiers: Array[int] = []) -> void:
    if _selected < 0 or not _input.keyboard() or feeds.active != _selected: return
    var slot := _selected
    var held: Array[int] = []
    for key in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
        if _input.key_down(key): held.append(key)
    # Keep the host's held-key records intact while the client receives
    # the command with precisely the requested modifiers.
    var event := InputEventKey.new()
    for key in held: _shortcut_key(slot, event, key, false)
    for key in modifiers: _shortcut_key(slot, event, key, true)
    event.ctrl_pressed = KEY_CTRL in modifiers
    event.shift_pressed = KEY_SHIFT in modifiers
    _shortcut_key(slot, event, code, true)
    _shortcut_key(slot, event, code, false)
    event.ctrl_pressed = false
    event.shift_pressed = false
    for key in modifiers: _shortcut_key(slot, event, key, false)
    for key in held: _shortcut_key(slot, event, key, true)


func _shortcut_key(slot: int, event: InputEventKey, key: int, pressed: bool) -> void:
    event.keycode = key
    event.physical_keycode = key
    event.pressed = pressed
    feeds.key(slot, event)


func pointer(slot: int, event: InputEventMouse, at: Vector2i, point: Vector2) -> void:
    if _selected != slot: return
    var button := event as InputEventMouseButton
    var index := button.button_index if button else MOUSE_BUTTON_NONE
    var down := button != null and button.pressed
    # Never deliver a stale mouse-up to a client selected mid-gesture.
    var route: String = _input.pointer(slot, slot, at, index, down, feeds.info(slot).get("state") == "live", true)
    if route == "Activate": select(slot)
    elif route != "Client": return
    var sent := feeds.pointer(slot, event, at)
    _input.delivered(slot, index, down, sent, point, at)


func captured(event: InputEventMouse) -> bool:
    if _selected < 0 or not _input.held(): return false
    var surface := _surfaces[_selected]
    var at := surface.pixel(surface.get_global_transform_with_canvas().affine_inverse() * event.position)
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
