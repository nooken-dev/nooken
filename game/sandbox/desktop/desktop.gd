extends Node
## A single canvas for tools and native clients, independent of
## island saves and the island's menus. Selection survives a return to walking.
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Layout := preload("res://desktop/window_layout.gd")
const Frame := preload("res://sandbox/desktop/window_frame.gd")
const Host := preload("res://sandbox/desktop/host.gd")
const WORKSPACE_COUNT := 4

signal changed
signal notice(message: String)

var host := Host.new()
var active := ""
var workspace := 1
var tiled: bool:
    get: return _layouts.get(workspace, false)
var _layouts: Dictionary[int, bool] = {}
var _focused := false
var _stack: Control
var _insets := Vector2.ZERO
var _tools: Dictionary[String, Frame] = {}
var _anchored: Dictionary[String, Vector2] = {}
var _open: Dictionary[String, Frame] = {}
var _controls: ScrollContainer
var _held_keys: Dictionary[int, bool] = {}
var _drag: Frame
var _press := Vector2.ZERO
var _origin := Rect2()
var _edges := Vector2.ZERO


func setup(profile := "") -> void:
    _stack = U.layer(self)
    _stack.name = "WindowStack"
    _stack.theme = U.theme()
    _stack.resized.connect(_reflow)
    get_window().focus_exited.connect(release_focus)
    Config.watch(self, ["desktop.layout", "ui.sizing"], _reflow)
    add_child(host)
    host.setup(self, profile)


func set_insets(top: float, bottom: float) -> void:
    var next := Vector2(top, bottom)
    if _insets == next: return
    _insets = next
    _reflow()


func room() -> Rect2:
    var viewport := get_viewport().get_visible_rect().size
    var margin := (Vector2.ONE * Layout.margin() / _density()).ceil()
    return Rect2(margin + Vector2(0., _insets.x),
        (viewport - margin * 2. - Vector2(0., _insets.x + _insets.y)).max(Vector2.ONE))


func _density() -> Vector2:
    if DisplayServer.get_name() == "headless": return Vector2.ONE
    return Vector2(get_window().size) / get_viewport().get_visible_rect().size


func add_tool(id: String, title: String, content: Control, initial_size: Vector2) -> void:
    if id == "controls": _controls = content as ScrollContainer
    var view := Frame.new()
    _stack.add_child(view)
    view.hide()
    view.setup(self, id, id, title, content)
    if id in ["navigation", "controls"]: _anchored[id] = initial_size
    else: view.floating = _initial_rect(initial_size, _tools.size())
    _tools[id] = view
    changed.emit()


func _tool_rect(id: String, preferred: Vector2) -> Rect2:
    var area := room()
    var compact := get_viewport().get_visible_rect().size.x < 1200
    var inset := U.px(U.SM if compact else U.GUTTER)
    if compact: preferred.x = minf(preferred.x, U.px(U.PICKER) * 2)
    var x := area.position.x + inset if id == "navigation" else area.end.x - preferred.x - inset
    return _fit(Rect2(Vector2(x, roundf(area.get_center().y - preferred.y * .5)), preferred))


func _initial_rect(preferred: Vector2, index: int) -> Rect2:
    var area := room()
    var offset := Vector2.ONE * U.px(U.ROW_SM) * (index % 5)
    return _fit(Rect2((area.get_center() - preferred * .5 + offset).round(), preferred))


func apps() -> Array:
    var choices := []
    for tool: Frame in _tools.values():
        choices.append({"kind":tool.kind, "title":tool.title})
    choices.append_array(host.choices)
    return choices


func refresh_apps() -> void:
    host.refresh_apps()


func windows() -> Array:
    var result := []
    for view: Frame in _open.values():
        result.append({"id":view.id, "kind":view.kind, "title":view.title, "workspace":view.workspace,
            "slot":view.slot,
            "minimized":view.minimized, "maximized":view.maximized})
    return result


func frame(id: String) -> Frame:
    return _open.get(id)


func launch(kind: String) -> bool:
    for view: Frame in _open.values():
        if view.kind == kind: return focus(view.id)
    if not _tools.has(kind): return host.launch(kind)
    var tool := _tools[kind]
    tool.workspace = workspace
    _open[kind] = tool
    return focus(kind)


func attach(slot: int, kind: String, title: String, surface: Control, page: int, activate: bool) -> void:
    var view := Frame.new()
    _stack.add_child(view)
    view.setup(self, "app%d" % slot, kind, title, surface, slot)
    view.workspace = page
    var info := host.feeds.info(slot)
    view.transient = info.has("parent")
    var dimensions := Vector2(info.get("width", 0), info.get("height", 0))
    if view.transient and dimensions.x > 0 and dimensions.y > 0:
        # A dialog should not split a tile or enlarge its buttons to fill it.
        var frame_size := view.client.position + Vector2.ONE * view.client.position.x
        view.floating = _initial_rect((dimensions / _density()).ceil() + frame_size, 0)
    else:
        view.floating = _initial_rect((room().size * .8).round(), _open.size())
    _open[view.id] = view
    if activate: focus(view.id)
    else: _update()


func focused() -> bool:
    return _focused


func app_focused() -> bool:
    var view := frame(active)
    return _focused and view != null and view.slot >= 0


func release_focus() -> void:
    _drag = null
    _held_keys.clear()
    if not _focused: return
    _focused = false
    host.blur()
    var owner := get_viewport().gui_get_focus_owner()
    if owner and _stack.is_ancestor_of(owner): owner.release_focus()
    _update()


func set_device(slot: int, value: bool) -> void:
    var view := frame("app%d" % slot)
    if not view or view.has_device == value: return
    view.set_device(value)
    if value and not view.minimized: show_in_world(view.id)
    else: _update()


func show_in_world(id: String) -> void:
    var view := frame(id)
    if not view or not view.has_device or view.minimized: return
    view.in_world = true
    if active == id and _focused: release_focus()
    else: _update()


func open_from_device(slot: int, origin: Rect2) -> void:
    var view := frame("app%d" % slot)
    if not view: return
    var expand := view.in_world
    if focus(view.id) and active == view.id and expand:
        view.expand_from(origin)


func focus(id: String) -> bool:
    var view := frame(id)
    if not view: return false
    if view.slot >= 0:
        view = host.focus_target(view)
        if view.minimized and not host.suspend(view.slot, false): return false
    if active != view.id or not _focused:
        _drag = null
        _held_keys.clear()
        host.blur()
        var owner := get_viewport().gui_get_focus_owner()
        if owner: owner.release_focus()
    workspace = view.workspace
    active = view.id
    _focused = true
    view.minimized = false
    view.in_world = false
    view.move_to_front()
    if view.slot >= 0: host.select(view.slot)
    _update()
    return true


func cycle(step: int) -> void:
    var ids: Array[String] = []
    for view: Frame in _open.values():
        if view.workspace == workspace and _available(view): ids.append(view.id)
    if not ids: return
    var index := ids.find(active)
    if index < 0: index = -1 if step > 0 else 0
    focus(ids[posmod(index + step, ids.size())])


func _available(view: Frame) -> bool:
    # Skip blocked parents during automatic selection. Explicitly selecting
    # one still restores its modal, even if that modal was minimized.
    return view.slot < 0 or host.focus_target(view) == view


func _select_front() -> void:
    var previous := _focused
    _focused = false
    active = ""
    _drag = null
    _held_keys.clear()
    host.blur()
    for index in range(_stack.get_child_count() - 1, -1, -1):
        var other := _stack.get_child(index) as Frame
        if not _open.has(other.id) or other.workspace != workspace or other.minimized or other.in_world: continue
        if not _available(other): continue
        if previous:
            focus(other.id)
            return
        active = other.id
        break
    _update()


func minimize(id: String) -> void:
    var view := frame(id)
    if not view or view.minimized: return
    if view.slot >= 0 and not host.suspend(view.slot, true): return
    view.minimized = true
    if id == active: _select_front()
    else: _update()


func maximize(id: String) -> void:
    var view := frame(id)
    if not view: return
    view.maximized = not view.maximized
    focus(id)


func close_window(id: String) -> void:
    var view := frame(id)
    if not view: return
    if view.slot >= 0:
        # Keep the view until the client acknowledges close. An editor can
        # open a save dialog, or the user can cancel that dialog and continue.
        if focus(id) and active == id: host.request_close(view.slot)
    else: detach(id)


func detach(id: String) -> void:
    var view := frame(id)
    if not view: return
    _open.erase(id)
    view.hide()
    view.minimized = false
    view.maximized = false
    if view.slot >= 0:
        _stack.remove_child(view)
        view.queue_free()
    if active == id: _select_front()
    else: _update()


func go(index: int, move := false) -> void:
    if index < 1 or index > WORKSPACE_COUNT or index == workspace: return
    if move:
        var view := frame(active)
        if not view: return
        if view.transient:
            for other: Frame in _open.values():
                if other.slot >= 0 and host.focus_target(other) == view: other.workspace = index
        view.workspace = index
        workspace = index
        _update()
    else:
        workspace = index
        _select_front()


func set_tiled(value: bool) -> void:
    _layouts[workspace] = value
    for view: Frame in _open.values():
        if view.workspace == workspace: view.maximized = false
    _update()


func _update() -> void:
    _reflow()
    changed.emit()


func _reflow() -> void:
    var visible: Array[Frame] = []
    var count := 0
    for view: Frame in _open.values():
        if view.workspace != workspace or view.minimized or view.in_world:
            view.finish_expansion()
            view.hide()
        else:
            visible.append(view)
            if not view.transient: count += 1
    if not visible: return
    var area := room()
    var grid := _tiles(area, count) if tiled and count > 0 else {}
    var index := 0
    for view: Frame in visible:
        # Keep the pilot clear when the viewport changes until the player
        # explicitly moves or resizes a tool.
        if _anchored.has(view.id): view.floating = _tool_rect(view.id, _anchored[view.id])
        var bounds := _fit(view.floating)
        if not view.transient:
            bounds = grid.get(index, bounds)
            index += 1
        if view.maximized: bounds = area
        view.present(bounds, _focused and active == view.id)


func _tiles(area: Rect2, count: int) -> Dictionary:
    var gap := Config.number("desktop.layout", "tile_gap_px", 12., 0., 48.)
    if ClassDB.class_exists(&"NookenGrid"):
        var indices: Array[int] = []
        indices.assign(range(count))
        var split := Config.number("desktop.layout", "initial_split_fraction", .5, .2, .8)
        var density := _density()
        var grid := Layout.tiles(Rect2(area.position * density, area.size * density), indices, gap, split)
        for index: int in grid:
            var tile: Rect2 = grid[index]
            grid[index] = Rect2(tile.position / density, tile.size / density)
        return grid
    # The standalone project can be opened without a compiled extension.
    var result := {}
    var columns := ceili(sqrt(count))
    var rows := ceili(float(count) / columns)
    var stride := (area.size + Vector2.ONE * gap) / Vector2(columns, rows)
    for i in count:
        var at := Vector2(i % columns, floori(float(i) / columns)) * stride
        result[i] = Rect2(area.position + at.ceil(), (stride - Vector2.ONE * gap).floor())
    return result


func _fit(rect: Rect2) -> Rect2:
    var area := room()
    var extent := rect.size.max(Layout.tile_size()).min(area.size)
    return Rect2(rect.position.clamp(area.position, area.end - extent), extent)


func has_point_at(point: Vector2) -> bool:
    return _view_at(point) != null


func _view_at(point: Vector2) -> Frame:
    for i in range(_stack.get_child_count() - 1, -1, -1):
        var view := _stack.get_child(i) as Frame
        if view.visible and view.get_global_rect().has_point(point): return view
    return null


func begin_drag(view: Frame, point: Vector2, edges := Vector2.ZERO) -> void:
    if not focus(view.id) or active != view.id: return
    view.finish_expansion()
    _drag = view
    _press = point
    _edges = edges
    _origin = view.get_rect()


func _motion(point: Vector2) -> void:
    var delta := (point - _press).round()
    if not delta: return
    _anchored.erase(_drag.id)
    if _drag.maximized or (tiled and not _drag.transient):
        var anchor := (_press - _origin.position) / _origin.size
        _origin = _drag.floating
        _origin.position = (_press - anchor * _origin.size).round()
        _drag.maximized = false
        if tiled and not _drag.transient: set_tiled(false)
    var bounds := _origin
    if not _edges: bounds.position += delta
    else:
        var area := room()
        var minimum := Layout.tile_size().min(area.size)
        for axis in 2:
            if _edges[axis] < 0:
                var end := _origin.end[axis]
                bounds.position[axis] = clampf(_origin.position[axis] + delta[axis], area.position[axis], end - minimum[axis])
                bounds.size[axis] = end - bounds.position[axis]
            elif _edges[axis] > 0:
                bounds.size[axis] = clampf(_origin.size[axis] + delta[axis], minimum[axis], area.end[axis] - _origin.position[axis])
    _drag.floating = _fit(bounds)
    _drag.present(_drag.floating, true)


func _scroll_controls(event: InputEventKey) -> bool:
    if not _controls or event.get_modifiers_mask(): return false
    var bar := _controls.get_v_scroll_bar()
    var line := U.px(U.ROW_SM)
    var page := maxi(line, floori(bar.page) - line)
    var offset := _controls.scroll_vertical
    match event.keycode if event.keycode else event.physical_keycode:
        KEY_UP: offset -= line
        KEY_DOWN: offset += line
        KEY_PAGEUP: offset -= page
        KEY_PAGEDOWN: offset += page
        KEY_HOME: offset = 0
        KEY_END: offset = ceili(bar.max_value)
        _: return false
    if event.pressed: _controls.scroll_vertical = offset
    return true


func handle(event: InputEvent) -> bool:
    if event is InputEventKey:
        # A held walking key must not type into a newly focused client.
        # Conversely, leaving a client mid-key must not start a walk.
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        if event.echo and not _held_keys.has(code): return true
        if event.pressed: _held_keys[code] = true
        else: _held_keys.erase(code)
        if not _focused: return false
        if KEY_ESCAPE in [event.keycode, event.physical_keycode] and event.pressed and not event.echo:
            release_focus()
            return true
        if active == "controls" and _scroll_controls(event): return true
        return host.key(event)
    if not event is InputEventMouse: return false
    if _drag:
        if event is InputEventMouseMotion: _motion(event.position)
        elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed: _drag = null
        return true
    if host.captured(event): return true
    if event is InputEventMouseButton and event.pressed:
        var hovered := get_viewport().gui_get_hovered_control()
        if hovered and not _stack.is_ancestor_of(hovered): return false
        var view := _view_at(event.position)
        if view:
            if active != view.id or not _focused: focus(view.id)
            if active != view.id: return true # Native modal redirected the press.
        elif event.button_index == MOUSE_BUTTON_LEFT: release_focus()
    # Let Godot dispatch to the topmost client, toolbar or HUD control.
    return false
