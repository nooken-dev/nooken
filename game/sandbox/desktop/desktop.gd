extends Node
## A single canvas for tools and native clients, independent of
## island saves and menus. Each sandbox workspace keeps its window arrangement.
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Layout := preload("res://desktop/window_layout.gd")
const Frame := preload("res://sandbox/desktop/window_frame.gd")
const Arrangement := preload("res://sandbox/desktop/arrangement.gd")
const Host := preload("res://sandbox/desktop/host.gd")
const WORKSPACE_COUNT := 4
const LAYOUT_MODES := Arrangement.MODES

signal changed
signal notice(message: String)
signal layout_changed(page: int, mode: String, ratio: float)

var host := Host.new()
var active := ""
var workspace := 1
var layout_mode: String:
    get: return _arrangement.desk(workspace).mode
var tiled: bool:
    get: return layout_mode != "floating"
var _arrangement := Arrangement.new()
var _focused := false
var _canvas: Control
var _clip: Control
var _stack: Control
var _guide: Panel
var _dividers: Array[Control] = []
var _tile_resize_button := MOUSE_BUTTON_NONE
var _strip_frames := {}
var _scroll_workspace := 0
var _scroll_offset := 0.
var _scroll: Tween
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
var _drag_moved := false
var _drag_tiled := false
var _right_alt := false


func setup(profile := "") -> void:
    _canvas = U.layer(self)
    _clip = Control.new()
    _clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _canvas.add_child(_clip)
    _stack = Control.new()
    _stack.name = "WindowStack"
    _stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _stack.theme = U.theme()
    _clip.add_child(_stack)
    _guide = U.panel(_canvas, &"desktop.snap_preview", U.R_CHIP)
    _guide.add_theme_stylebox_override("panel", U.plate(&"desktop.snap_preview", U.R_CHIP, 0, 0, 0,
        &"desktop.snap_preview_edge", U.SELECT))
    _guide.hide()
    _canvas.resized.connect(_reflow)
    get_window().focus_exited.connect(_window_unfocused)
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
    else: view.floating = _initial_rect(initial_size, 0 if id == "settings" else _tools.size())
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
    _arrangement.add(tool.get_instance_id())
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
    _arrangement.add(view.get_instance_id(), view.transient)
    if activate: focus(view.id)
    else: _update()


func focused() -> bool:
    return _focused


func app_focused() -> bool:
    var view := frame(active)
    return _focused and view != null and view.slot >= 0


func has_visible_clients() -> bool:
    for view: Frame in _open.values():
        if view.slot >= 0 and view.is_visible_in_tree(): return true
    return false


func release_focus() -> void:
    _cancel_interaction()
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
        # Reveal the target column before opening from the projected screen.
        if _scroll:
            _stop_scroll()
            _draw_strip(_arrangement.desk(workspace).strip.offset)
        view.expand_from(origin)


func focus(id: String) -> bool:
    var view := frame(id)
    if not view: return false
    if view.slot >= 0:
        view = host.focus_target(view)
        if view.minimized and not host.suspend(view.slot, false): return false
    if active != view.id or not _focused:
        _cancel_interaction()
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
    _cancel_interaction()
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


func minimize(id: String, focus_next := true) -> void:
    var view := frame(id)
    if not view or view.minimized: return
    if view.slot >= 0 and not host.suspend(view.slot, true): return
    view.minimized = true
    if id == active and not focus_next:
        active = ""
        if _focused: release_focus()
        else: _update()
    elif id == active: _select_front()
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
    if _drag == view: _cancel_interaction()
    _arrangement.forget(view.workspace, view.get_instance_id())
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
    _cancel_interaction()
    if move:
        var view := frame(active)
        if not view: return
        var previous := _arrangement.desk(workspace)
        if view.transient:
            for other: Frame in _open.values():
                if other.slot >= 0 and host.focus_target(other) == view:
                    previous.unplace(other.get_instance_id())
                    other.workspace = index
        previous.unplace(view.get_instance_id())
        view.workspace = index
        workspace = index
        _update()
    else:
        workspace = index
        _select_front()


func set_layout_mode(mode: String, tidy := true) -> void:
    if not _arrangement.policy or mode not in LAYOUT_MODES or mode == layout_mode: return
    _cancel_interaction()
    _arrangement.desk(workspace).select(mode)
    if tidy and tiled: _arrangement.policy.clear_exceptions(_members())
    for view: Frame in _open.values():
        if view.workspace == workspace: view.maximized = false
    _update()
    layout_changed.emit(workspace, mode, _arrangement.desk(workspace).ratio)


func restore_layout_modes(saved: Dictionary, split_ratios := {}) -> void:
    if not _arrangement.policy: return
    for page in range(1, WORKSPACE_COUNT + 1):
        var mode: Variant = saved.get(page)
        var ratio: Variant = split_ratios.get(page)
        var current := _arrangement.desk(page)
        if (ratio is float or ratio is int) and is_finite(float(ratio)):
            var minimum := 0. if mode == "dwindle" else .2
            current.ratio = clampf(ratio, minimum, 1. - minimum)
            current.splits.root_ratio = current.ratio
        if mode in LAYOUT_MODES: current.select(mode)
    if _stack: _reflow()


func set_tiled(value: bool) -> void:
    set_layout_mode(_arrangement.desk(workspace).last_tiled if value else "floating")


func is_tiled(view: Frame) -> bool:
    return not view.transient and _arrangement.is_tile(view.get_instance_id(), tiled)


func resizing(view: Frame) -> bool:
    return (_drag == view and _edges != Vector2.ZERO) \
        or (_tile_resize_button != MOUSE_BUTTON_NONE and view.visible and is_tiled(view))


func _members() -> Array[int]:
    var members: Array[int] = []
    for id: int in _arrangement.order:
        var view := instance_from_id(id) as Frame
        if view.workspace == workspace and not view.transient: members.append(id)
    return members


func _update() -> void:
    _reflow()
    changed.emit()


func _reflow() -> void:
    _cancel_tile_resize()
    var current := _arrangement.desk(workspace)
    var area := room()
    var density := _density()
    var visible: Array[Frame] = []
    var live: Array[int] = []
    var shown: Array[int] = []
    for id: int in _arrangement.order:
        var view := instance_from_id(id) as Frame
        if view.workspace == workspace and not view.transient: live.append(id)
        if view.workspace != workspace or view.minimized or view.in_world:
            view.finish_expansion()
            view.hide()
        else:
            visible.append(view)
            if not view.transient: shown.append(id)
    var selected := frame(active)
    var slots := _arrangement.project(workspace, area, live, shown,
        selected.get_instance_id() if selected else -1, density)
    var scroll: bool = current.mode == "niri" and current.strip != null
    _clip.clip_contents = scroll
    _clip.position = area.position if scroll else Vector2.ZERO
    _clip.size = area.size if scroll else _canvas.size
    _stack.position = -_clip.position
    _strip_frames.clear()
    for view: Frame in visible:
        if _anchored.has(view.id): view.floating = _tool_rect(view.id, _anchored[view.id])
        var id := view.get_instance_id()
        if scroll and slots.has(id) and not view.maximized:
            _strip_frames[id] = slots[id]
            continue
        var bounds := area
        if not view.maximized:
            if slots.has(id):
                bounds = slots[id]
            else:
                var snap := Arrangement.snap_area(area, current.snaps[id], density) if current.snaps.has(id) else Rect2()
                bounds = snap if snap.has_area() else _fit(view.floating, area)
        view.present(bounds, _focused and active == view.id)
    # An explicit floating window or modal always stays above the strip/tree.
    if tiled:
        for view: Frame in _stack.get_children():
            if view in visible and (not slots.has(view.get_instance_id()) or view.maximized): view.move_to_front()
    _stop_scroll()
    if scroll:
        if _scroll_workspace != workspace: _scroll_offset = current.strip.offset
        _scroll_workspace = workspace
        _scroll_offset = current.strip.clamp_offset(_scroll_offset)
        _draw_strip(_scroll_offset)
        if not is_equal_approx(_scroll_offset, current.strip.offset):
            _scroll = U.motion(_stack, _draw_strip, _scroll_offset, current.strip.offset, .2)
            if _scroll: _scroll.finished.connect(_stop_scroll)
    else:
        _scroll_workspace = 0
        _scroll_offset = 0.
    _draw_dividers(current, density, selected and selected.maximized)


func _stop_scroll() -> void:
    if not _scroll: return
    _scroll.kill()
    _scroll = null


func _draw_strip(offset: float) -> void:
    _scroll_offset = offset
    var area := _clip.get_global_rect()
    var shift := Vector2(roundf(offset) / _density().x, 0.)
    for id: int in _strip_frames:
        var view := instance_from_id(id) as Frame
        if not view: continue
        var bounds: Rect2 = _strip_frames[id]
        bounds.position -= shift
        if bounds.intersects(area):
            view.present(bounds, _focused and active == view.id)
        else:
            view.finish_expansion()
            view.hide()


func _draw_dividers(current: Arrangement.DeskLayout, density: Vector2, maximized: bool) -> void:
    if maximized and _arrangement.policy: _arrangement.policy.hide_dividers()
    var count := 0 if maximized else current.bars.size()
    for i in count:
        if i == _dividers.size():
            var control := Control.new()
            control.name = "TileDivider%d" % i
            control.tooltip_text = L10n.text("Drag to resize the split. Double-click to make it even.")
            control.gui_input.connect(_divider_input.bind(control))
            _canvas.add_child(control)
            _canvas.move_child(control, _clip.get_index())
            U.panel(control, U.PAPER, U.R_TRACK)
            _dividers.append(control)
        var node := _dividers[i]
        var bar := current.bars[i]
        var rect: Rect2 = bar.rect
        node.position = rect.position / density
        node.size = rect.size / density
        node.mouse_default_cursor_shape = Control.CURSOR_HSIZE if bar.axis == 0 else Control.CURSOR_VSIZE
        var grip := node.get_child(0) as Control
        var thickness := U.px(U.XXS)
        var length := U.px(U.ACTION)
        grip.size = (Vector2(thickness, length) if bar.axis == 0 else Vector2(length, thickness)).min(node.size)
        grip.position = (node.size - grip.size) * .5
        node.show()
    for i in range(count, _dividers.size()): _dividers[i].hide()


func _divider_input(event: InputEvent, node: Control) -> void:
    if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
        return
    if _tile_pointer(node.get_global_transform_with_canvas() * event.position, event): node.accept_event()


func _tile_pointer(point: Vector2, event: InputEventMouse) -> bool:
    var button := event as InputEventMouseButton
    var overlays: Array[Rect2] = []
    var action: Dictionary = _arrangement.policy.pointer(point * _density(),
        button.button_index if button else MOUSE_BUTTON_NONE, button != null and button.pressed,
        button != null and button.double_click, overlays)
    if action.get("capture", false): _tile_resize_button = button.button_index
    elif button and not button.pressed and button.button_index == _tile_resize_button:
        _tile_resize_button = MOUSE_BUTTON_NONE
        _guide.hide()
    return _apply_tile_action(action)


func _begin_tile_resize(view: Frame, point: Vector2) -> bool:
    if view.maximized or not is_tiled(view): return false
    var density := _density()
    if not _arrangement.policy.begin_size(view.get_instance_id(), point * density,
            Arrangement.scale_rect(view.get_global_rect(), density)): return false
    _tile_resize_button = MOUSE_BUTTON_RIGHT
    return true


func _cancel_tile_resize() -> void:
    if _tile_resize_button == MOUSE_BUTTON_NONE: return
    _tile_resize_button = MOUSE_BUTTON_NONE
    _arrangement.policy.cancel()
    _guide.hide()


func _fit(rect: Rect2, area := Rect2()) -> Rect2:
    if not area.has_area(): area = room()
    var extent := rect.size.max(Layout.tile_size()).min(area.size)
    return Rect2(rect.position.clamp(area.position, area.end - extent), extent)


func has_point_at(point: Vector2) -> bool:
    return _view_at(point) != null


func _view_at(point: Vector2) -> Frame:
    if _clip.clip_contents and not room().has_point(point): return null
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
    _drag_moved = false
    _drag_tiled = is_tiled(view) and not view.maximized


func _motion(point: Vector2) -> void:
    var delta := (point - _press).round()
    if not delta and not _drag_moved: return
    var current := _arrangement.desk(workspace)
    if _drag_tiled:
        _drag_moved = true
        var target := _drop_target(point)
        _preview(target.get_rect().intersection(room()) if target else Rect2())
        return
    var id := _drag.get_instance_id()
    _anchored.erase(_drag.id)
    if _drag.maximized or (not _edges and current.snaps.has(id)):
        var anchor := (_press - _origin.position) / _origin.size.max(Vector2.ONE)
        _origin = _drag.floating
        _origin.position = (_press - anchor * _origin.size).round()
        if _drag.maximized and is_tiled(_drag): _arrangement.policy.set_floating(id, true)
        _drag.maximized = false
        current.snaps.erase(id)
    elif _edges:
        current.snaps.erase(id)
    _drag_moved = true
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
    if not _edges: _preview(Arrangement.snap_preview(room(), point, _density()))


func _drop_target(point: Vector2) -> Frame:
    var frames: Dictionary[int, Rect2] = {}
    for i in range(_stack.get_child_count() - 1, -1, -1):
        var view := _stack.get_child(i) as Frame
        if view.visible and not view.transient: frames[view.get_instance_id()] = view.get_global_rect()
    var id: int = _arrangement.policy.drop_target(_drag.get_instance_id(), point,
        room() if _clip.clip_contents else Rect2(), frames)
    return instance_from_id(id) as Frame if id >= 0 else null


func _preview(bounds: Rect2) -> void:
    _guide.visible = bounds.has_area()
    if not _guide.visible: return
    _guide.position = bounds.position
    _guide.size = bounds.size


func _end_drag(point: Vector2) -> void:
    _motion(point)
    var view := _drag
    var target := _drop_target(point) if _drag_tiled else null
    var bounds := _guide.get_rect() if _guide.visible else Rect2()
    var moved := _drag_moved
    _drag = null
    _guide.hide()
    if not moved: return
    if target:
        _apply_tile_action(_arrangement.policy.swap(view.get_instance_id(), target.get_instance_id(),
            _arrangement.order), view)
    elif not _drag_tiled:
        if bounds.has_area():
            var area := room()
            var edge := Vector2.ZERO
            for axis in 2:
                if bounds.size[axis] < area.size[axis] - 1.:
                    edge[axis] = -1. if bounds.get_center()[axis] < area.get_center()[axis] else 1.
            if edge.is_zero_approx(): view.maximized = true
            else: _arrangement.desk(workspace).snaps[view.get_instance_id()] = edge
        _reflow()


func _cancel_interaction() -> void:
    _drag = null
    _cancel_tile_resize()
    if _guide: _guide.hide()
    var current := _arrangement.desk(workspace)
    if current.strip and current.strip.panning():
        var view := _open.get(active) as Frame
        if current.strip.cancel_pan(view.get_instance_id() if view else -1):
            _draw_strip(current.strip.offset)


func _window_unfocused() -> void:
    _right_alt = false
    release_focus()


func _window_modifier(event: InputEventWithModifiers) -> bool:
    return not _right_alt and (event.meta_pressed or (event.ctrl_pressed and event.alt_pressed))


func _apply_tile_action(action: Dictionary, view: Frame = null) -> bool:
    if not action: return false
    if action.has("layout"):
        set_layout_mode(action.layout, action.tidy)
        return true
    if action.has("focus"):
        var target := instance_from_id(action.focus) as Frame
        return target != null and _available(target) and focus(target.id)
    var current := _arrangement.desk(workspace)
    if action.has("guide"): _preview(Arrangement.scale_rect(action.guide, Vector2.ONE / _density()))
    if action.has("ratio"): current.ratio = action.ratio
    var release: bool = action.get("release", false)
    if view and (release or action.get("unzoom", false)): view.maximized = false
    if view and release: current.snaps.erase(view.get_instance_id())
    if view and action.has("move"):
        _anchored.erase(view.id)
        var bounds := view.get_rect()
        if release: bounds = view.floating
        bounds.position += action.move / _density()
        view.floating = _fit(bounds)
    if action.has("reflow") or release or action.has("move"): _reflow()
    if action.has("ratio"): layout_changed.emit(workspace, current.mode, current.ratio)
    return true


func _direction(step: Vector2, moving: bool) -> void:
    var view := frame(active)
    if not view or not _arrangement.policy: return
    var id := view.get_instance_id()
    var bounds: Dictionary[int, Rect2] = {}
    if not moving and _arrangement.policy.needs_bounds(id):
        var density := _density()
        for other: Frame in _open.values():
            if other.visible: bounds[other.get_instance_id()] = Arrangement.scale_rect(other.get_global_rect(), density)
    var hidden: Array[int] = []
    var release := view.maximized or _arrangement.desk(workspace).snaps.has(id)
    _apply_tile_action(_arrangement.policy.direction(id, step, moving, release, bounds, hidden,
        _arrangement.order), view)


func _layout_key(event: InputEventKey, key: Key) -> bool:
    if key == KEY_ALT and event.location == KEY_LOCATION_RIGHT: _right_alt = event.pressed
    if not _window_modifier(event): return false
    if key not in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_T, KEY_J, KEY_L]: return false
    if not event.pressed or event.echo: return true
    var view := frame(active)
    if key == KEY_L:
        set_layout_mode(LAYOUT_MODES[(LAYOUT_MODES.find(layout_mode) + 1) % LAYOUT_MODES.size()])
    elif key == KEY_T or key == KEY_J:
        if not view or view.transient or not _arrangement.policy: return true
        var id := view.get_instance_id()
        if key == KEY_T:
            _apply_tile_action(_arrangement.policy.toggle_float(id, tiled, _members()), view)
        else:
            _apply_tile_action(_arrangement.policy.prepare_flip(id, view.maximized), view)
            _apply_tile_action(_arrangement.policy.flip(id), view)
    else:
        var directions := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
        _direction(directions[key], event.shift_pressed)
    return true


func _scroll_input(event: InputEventMouse) -> bool:
    var current := _arrangement.desk(workspace)
    if current.mode != "niri" or not current.strip: return false
    var strip := current.strip
    if event is InputEventMouseMotion:
        if not strip.panning(): return false
        _draw_strip(strip.pan_to(event.position.x, _density().x))
        return true
    if not event is InputEventMouseButton: return false
    var hovered := get_viewport().gui_get_hovered_control()
    if not strip.panning() and hovered and not _stack.is_ancestor_of(hovered): return false
    var view := _open.get(active) as Frame
    if view and view.maximized: return false
    var action := strip.button(event, _window_modifier(event), _density(), _scroll_offset,
        view.get_instance_id() if view else -1)
    if not action or (action.get("background_only", false) and _view_at(event.position)): return false
    if action.has("capture"): _stop_scroll()
    elif action.has("focus"):
        var target := instance_from_id(action.focus) as Frame
        if target: focus(target.id)
    elif action.has("reflow"): _reflow()
    elif action.has("direction"):
        if view and is_tiled(view):
            _direction(action.direction, false)
        else:
            var nearest: int = strip.nearest_visible(-1)
            var next: int = strip.neighbor(nearest, action.direction)
            var target := instance_from_id(next if next >= 0 else nearest) as Frame
            if target: focus(target.id)
    return true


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
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        if _layout_key(event, event.keycode if event.keycode else code): return true
        # Key repeats from a previous focus must never type into another client.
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
        elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed: _end_drag(event.position)
        return true
    if _tile_resize_button != MOUSE_BUTTON_NONE:
        _tile_pointer(event.position, event)
        return true
    if _scroll_input(event) or host.captured(event): return true
    if event is InputEventMouseButton and event.pressed:
        var hovered := get_viewport().gui_get_hovered_control()
        if hovered and not _stack.is_ancestor_of(hovered): return false
        var view := _view_at(event.position)
        if view:
            if active != view.id or not _focused: focus(view.id)
            if active != view.id: return true # Native modal redirected the press.
            if event.button_index == MOUSE_BUTTON_RIGHT and _window_modifier(event):
                if _begin_tile_resize(view, event.position): return true
    # Let Godot dispatch to the topmost client, toolbar or HUD control.
    return false
