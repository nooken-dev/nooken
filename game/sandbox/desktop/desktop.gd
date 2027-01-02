extends Node
## A single canvas for tools and native clients, independent of
## island saves and menus. Each sandbox workspace keeps its window arrangement.
const U := preload("res://ui/paint.gd")
const HudMotion := preload("res://ui/hud_motion.gd")
const Config := preload("res://config/game_config.gd")
const Layout := preload("res://desktop/window_layout.gd")
const Frame := preload("res://sandbox/desktop/window_frame.gd")
const Arrangement := preload("res://sandbox/desktop/arrangement.gd")
const Host := preload("res://sandbox/desktop/host.gd")
const Shortcuts := preload("res://sandbox/desktop/shortcuts.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const TileModes := preload("res://desktop/window_tiles.gd")
const WORKSPACE_COUNT := 10
const LAYOUT_MODES := Arrangement.MODES
const SHORTCUT_TARGETS := {
    "launcher":"apps", "quick_find":"apps", "app_library":"apps", "all_apps":"apps",
    "keys":"shortcuts", "screens":"windows", "desktop_screens":"windows",
    "fullscreen":"fullscreen", "desktop_fullscreen":"fullscreen",
    "stats":"stats", "desktop_stats":"stats", "settings":"settings", "system_panel":"system",
    "sound":"sound", "power":"power", "clock":"clock", "wifi":"wifi", "bluetooth":"bluetooth",
}
const OVERLAY_SHORTCUTS := ["apps", "shortcuts", "fullscreen"]

signal changed
signal notice(message: String)
signal layout_changed(page: int, mode: String, ratio: float)
signal shortcut_requested(target: String)

class Divider extends Control:
    var target := Rect2()
    var _moving := false
    var _motion = ClassDB.instantiate(&"NookenWindowMotion") if ClassDB.class_exists(&"NookenWindowMotion") else null
    var _grip_size := Vector2.ZERO

    func place(bounds: Rect2, axis: int, now: int, seconds: float, preview: bool) -> void:
        var drawn := get_rect()
        if visible and seconds > 0. and _motion:
            if preview and _moving:
                # Update the live resize under the room's running offset.
                drawn = Rect2(drawn.position + bounds.position - target.position,
                    (drawn.size + bounds.size - target.size).max(Vector2.ZERO))
            elif bounds != target:
                _moving = _motion.begin_frame(drawn, bounds, now, seconds)
        else:
            _stop()
        target = bounds
        var thickness := U.px(U.XXS)
        var length := U.px(U.ACTION)
        _grip_size = Vector2(thickness, length) if axis == 0 else Vector2(length, thickness)
        mouse_default_cursor_shape = CURSOR_HSIZE if axis == 0 else CURSOR_VSIZE
        _paint(drawn if _moving else target)
        show()

    func sample(now: int, running: bool) -> void:
        if not _moving: return
        if running:
            _paint(_motion.frame_at(now, target))
        else:
            _stop()
            _paint(target)

    func conceal() -> void:
        _stop()
        hide()

    func _stop() -> void:
        if _moving: _motion.stop()
        _moving = false

    func _paint(bounds: Rect2) -> void:
        position = bounds.position
        size = bounds.size
        var grip := get_child(0) as Control
        grip.size = _grip_size.min(size)
        grip.position = (size - grip.size) * .5


# The scene resolves its HUD state before any projection of the new focus.
# The callback returns top and bottom insets plus scaled travel seconds.
var sync_room: Callable
var host := Host.new()
var shortcuts := Shortcuts.new()
var active := ""
var workspace := 1
var _previous_workspace := 0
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
var _dividers: Array[Divider] = []
var _tile_resize_button := MOUSE_BUTTON_NONE
var _tile_resize_pointer_offset := Vector2.ZERO
var _tile_resize_from_window := false
var _tile_resize_scroll_origin := 0.
var _tile_resize_clients: Dictionary[int, bool] = {}
var _strip_frames := {}
var _scroll_workspace := 0
var _scroll_offset := 0.
var _scroll_target := 0.
var _scrolling := false
var _scroll_motion = ClassDB.instantiate(&"NookenScrollMotion") if ClassDB.class_exists(&"NookenScrollMotion") else null
var _expansion_backdrop: Array[Frame] = []
var _insets := Vector2.ZERO
var _room_target := Rect2()
var _room_drawn := Rect2()
var _work_until := 0
var _work_motion = ClassDB.instantiate(&"NookenWindowMotion") if ClassDB.class_exists(&"NookenWindowMotion") else null
var _tools: Dictionary[String, Frame] = {}
var _anchored: Dictionary[String, Vector2] = {}
var _open: Dictionary[String, Frame] = {}
var _controls: ScrollContainer
var _held_keys: Dictionary[int, bool] = {}
var _drag: Frame
var _drag_button := MOUSE_BUTTON_NONE
var _drag_floating := Rect2()
var _drag_snapped := Vector2.ZERO
var _drag_anchor := Vector2.ZERO
var _drag_maximized := false
var _press := Vector2.ZERO
var _origin := Rect2()
var _edges := Vector2.ZERO
var _drag_moved := false
var _drag_tiled := false


func setup(profile := "", saved_bindings: Variant = {}, save_bindings := Callable()) -> void:
    add_child(shortcuts)
    shortcuts.setup(saved_bindings, save_bindings)
    set_process(false)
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
    _canvas.resized.connect(_viewport_resized)
    get_window().focus_exited.connect(_window_unfocused)
    Config.watch(self, ["desktop.layout", "ui.sizing"], _reflow)
    add_child(host)
    host.setup(self, profile)


# Standalone HUD changes can request a work area transition or an immediate placement.
func set_insets(top: float, bottom: float, seconds := -1.) -> void:
    var next := Vector2(top, bottom)
    if _insets != next:
        _insets = next
        if _canvas: _reflow(true, -1., seconds)
    elif seconds == 0. or U.reduced_motion:
        _snap_work_motion()


func moving_work_area() -> bool:
    return _work_until > 0


func _viewport_resized() -> void:
    _cancel_interaction()
    _reflow(false, -1., 0.)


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
    view.motion_finished.connect(_window_motion_finished.bind(view))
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
            "minimized":view.minimized, "maximized":view.maximized, "fullscreen":view.fullscreen})
    return result


func frame(id: String) -> Frame:
    return _open.get(id)


func launch(kind: String) -> bool:
    for view: Frame in _open.values():
        if view.kind == kind: return focus(view.id)
    if not _tools.has(kind): return host.launch(kind)
    var tool := _tools[kind]
    tool.prepare_open()
    tool.workspace = workspace
    _open[kind] = tool
    _arrangement.add(tool.get_instance_id())
    return focus(kind)


func attach(slot: int, kind: String, title: String, surface: Control, page: int, activate: bool) -> void:
    var view := Frame.new()
    _stack.add_child(view)
    view.setup(self, "app%d" % slot, kind, title, surface, slot)
    view.motion_finished.connect(_window_motion_finished.bind(view))
    view.workspace = page
    var info := host.feeds.info(slot)
    view.transient = info.has("parent")
    var dimensions := Vector2(info.get("width", 0), info.get("height", 0))
    if view.transient and dimensions.x > 0 and dimensions.y > 0:
        # A dialog should not split a tile or enlarge its buttons to fill it.
        var frame_size := view.decoration()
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


func motion_time() -> int:
    return host.feeds.frame_time_usec() if host.feeds else Time.get_ticks_usec()


func animating() -> bool:
    if is_processing(): return true
    for view: Frame in _open.values():
        if view.in_transition(): return true
    return false


func is_fullscreen() -> bool:
    var view := frame(active)
    return _focused and view != null and view.fullscreen and view.workspace == workspace


func has_visible_clients() -> bool:
    for view: Frame in _open.values():
        if view.slot >= 0 and view.is_visible_in_tree(): return true
    return false


func release_focus() -> void:
    _cancel_interaction()
    _held_keys.clear()
    if not _focused: return
    var previous := frame(active)
    if previous: previous.fullscreen = false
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
        if _scrolling:
            _stop_scroll()
            _draw_strip(_arrangement.desk(workspace).strip.offset)
        view.expand_from(origin)


func focus(id: String) -> bool:
    var view := frame(id)
    if not view: return false
    if view.slot >= 0:
        if not host.client_open(view.slot): return false
        view = host.focus_target(view)
    if not _restore_minimized(view): return false
    if active != view.id or not _focused:
        var previous := frame(active)
        if previous and previous != view:
            previous.fullscreen = false
            if previous.workspace == view.workspace: previous.maximized = false
        _cancel_interaction()
        _held_keys.clear()
        host.blur()
        var owner := get_viewport().gui_get_focus_owner()
        if owner: owner.release_focus()
    _visit(view.workspace)
    active = view.id
    _focused = true
    view.in_world = false
    view.move_to_front()
    if view.slot >= 0: host.select(view.slot)
    _update()
    return true


func cycle(step: int) -> bool:
    var ids: Array[int] = []
    for view: Frame in _open.values():
        if view.workspace == workspace and _available(view): ids.append(view.get_instance_id())
    if not ids: return false
    var view := frame(active)
    var selected := view.get_instance_id() if view else -1
    var next: int
    if shortcuts.commands:
        next = shortcuts.commands.cycle(ids, selected, step)
    else:
        var index := ids.find(selected)
        if index < 0: index = -1 if step > 0 else 0
        next = ids[posmod(index + step, ids.size())]
    var target := instance_from_id(next) as Frame
    return target != null and focus(target.id)


func _available(view: Frame) -> bool:
    # Skip blocked parents during automatic selection. Explicitly selecting
    # one still restores its modal, even if that modal was minimized.
    return view.slot < 0 or (host.client_open(view.slot) and host.focus_target(view) == view)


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
    if not can_minimize(view): return
    if view.slot >= 0 and not host.suspend(view.slot, true): return
    view.minimized = true
    view.prepare_open()
    view.fullscreen = false
    if id == active and not focus_next:
        active = ""
        if _focused: release_focus()
        else: _update()
    elif id == active: _select_front()
    else: _update()


func _restore_minimized(view: Frame) -> bool:
    if not view.minimized: return true
    if view.slot >= 0 and (not host.client_open(view.slot) or not host.suspend(view.slot, false)): return false
    view.minimized = false
    return true


func maximize(id: String) -> void:
    _toggle_expansion(id, false)


func _toggle_expansion(id: String, fullscreen: bool) -> void:
    var view := frame(id)
    if not view or not (_available(view) if fullscreen else can_maximize(view)): return
    var expanded := view.fullscreen if fullscreen else view.maximized
    _cancel_interaction()
    for other: Frame in _open.values():
        if other.workspace == view.workspace:
            other.maximized = false
            other.fullscreen = false
    view.maximized = not expanded and not fullscreen
    view.fullscreen = not expanded and fullscreen
    if active == id and _focused: _update()
    else: focus(id)


func _expanded(view: Frame) -> bool:
    return view != null and (view.maximized or view.fullscreen)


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
    _expansion_backdrop.erase(view)
    view.hide_frame()
    view.minimized = false
    view.maximized = false
    view.fullscreen = false
    if view.slot >= 0:
        _stack.remove_child(view)
        view.queue_free()
    if active == id: _select_front()
    else: _update()


func _visit(index: int) -> void:
    if workspace == index: return
    _previous_workspace = workspace
    workspace = index


func _cycle_workspace(step: int) -> void:
    var occupied: Array[int] = [workspace]
    for view: Frame in _open.values():
        if view.workspace not in occupied: occupied.append(view.workspace)
    occupied.sort()
    go(shortcuts.commands.cycle(occupied, workspace, step))


func go(index: int, move := false, follow := true) -> void:
    if index < 1 or index > WORKSPACE_COUNT or index == workspace: return
    var view := frame(active)
    if move and (not view or not _focused): return
    _cancel_interaction()
    if view: view.fullscreen = false
    if move:
        var previous := _arrangement.desk(workspace)
        if view.transient:
            for other: Frame in _open.values():
                if other != view and other.workspace == workspace and other.slot >= 0 \
                        and host.focus_target(other) == view:
                    previous.unplace(other.get_instance_id())
                    other.workspace = index
                    _enforce_tile_state(other)
        previous.unplace(view.get_instance_id())
        view.workspace = index
        view.maximized = false
        _enforce_tile_state(view)
        if follow:
            _visit(index)
            _update()
        else: _select_front()
    else:
        _visit(index)
        _select_front()


func set_layout_mode(mode: String, tidy := true) -> void:
    if not _arrangement.policy or mode not in LAYOUT_MODES or mode == layout_mode: return
    _cancel_interaction()
    _arrangement.desk(workspace).select(mode)
    if tidy and tiled: _arrangement.policy.clear_exceptions(_members())
    for view: Frame in _open.values():
        if view.workspace != workspace: continue
        view.maximized = false
        view.fullscreen = false
        _enforce_tile_state(view)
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
    if _stack:
        for view: Frame in _open.values(): _enforce_tile_state(view)
        _update()


func set_tiled(value: bool) -> void:
    set_layout_mode(_arrangement.desk(workspace).last_tiled if value else "floating")


func is_tiled(view: Frame) -> bool:
    return not view.transient and _arrangement.is_tile(view.get_instance_id(),
        _arrangement.desk(view.workspace).mode != "floating")


func can_minimize(view: Frame) -> bool:
    return can_maximize(view) and not view.minimized


func can_maximize(view: Frame) -> bool:
    return is_instance_valid(view) and frame(view.id) == view and not is_tiled(view) and _available(view)


func _enforce_tile_state(view: Frame) -> void:
    if is_tiled(view):
        view.maximized = false
        _restore_minimized(view)


func resizing(view: Frame) -> bool:
    return (_drag == view and _edges != Vector2.ZERO) \
        or (view.is_visible_in_tree() and _tile_resize_clients.has(view.get_instance_id()))


func _members() -> Array[int]:
    var members: Array[int] = []
    for id: int in _arrangement.order:
        var view := instance_from_id(id) as Frame
        if view.workspace == workspace and not view.transient: members.append(id)
    return members


func _update(animate := true, resize_offset := -1.) -> void:
    var seconds := -1.
    if sync_room.is_valid():
        var geometry: Vector3 = sync_room.call()
        var next := Vector2(geometry.x, geometry.y)
        if next != _insets:
            _insets = next
            seconds = geometry.z
    _reflow(animate, resize_offset, seconds)
    changed.emit()


func _reflow(animate := true, resize_offset := -1., room_seconds := -1.) -> void:
    # A new projection invalidates the native divider index held by a drag.
    _cancel_tile_resize()
    var current := _arrangement.desk(workspace)
    var area := room()
    var work_seconds := _place_room(area, room_seconds)
    var density := _density()
    var selected := frame(active)
    var expanded := _expanded(selected) and selected.workspace == workspace and not selected.in_world and not selected.minimized
    var fullscreen := expanded and selected.fullscreen
    var visible: Array[Frame] = []
    var live: Array[int] = []
    var shown: Array[int] = []
    for id: int in _arrangement.order:
        var view := instance_from_id(id) as Frame
        if view.workspace == workspace and not view.transient: live.append(id)
        if view.workspace != workspace or view.in_world:
            if view.visible: view.hide_frame()
        elif view.minimized:
            view.dismiss()
        else:
            visible.append(view)
            if not view.transient: shown.append(id)
    var slots := _arrangement.project(workspace, area, live, shown,
        selected.get_instance_id() if selected else -1, density)
    var scroll: bool = current.mode == "niri" and current.strip != null
    var clipped := scroll and not expanded
    _clip.clip_contents = clipped
    _draw_clip()
    if scroll:
        if _scroll_workspace != workspace:
            _stop_scroll()
            _scroll_offset = current.strip.offset
            _scroll_target = _scroll_offset
        _scroll_workspace = workspace
        if resize_offset >= 0.:
            current.strip.offset = resize_offset
            _scroll_offset = current.strip.offset
            if selected: current.strip.offset = current.strip.reveal(selected.get_instance_id())
        else:
            _scroll_offset = current.strip.clamp_offset(_scroll_offset)
    else:
        _scroll_workspace = 0
        _scroll_offset = 0.
        _scroll_target = 0.
    _strip_frames.clear()
    _expansion_backdrop.clear()
    var pan := _strip_pan()
    for view: Frame in visible:
        if expanded and view != selected:
            if view.visible:
                view.set_interactive(false)
                _expansion_backdrop.append(view)
            continue
        if _anchored.has(view.id): view.floating = _tool_rect(view.id, _anchored[view.id])
        var id := view.get_instance_id()
        var focused := _focused and active == view.id
        var settle := (animate or work_seconds > 0.) and not resizing(view) and view != _drag
        if fullscreen:
            view.present(get_viewport().get_visible_rect(), focused, settle)
        elif expanded:
            view.present(area, focused, settle, Vector2.ZERO, work_seconds)
        elif scroll and slots.has(id) and not view.maximized:
            var bounds: Rect2 = slots[id]
            _strip_frames[id] = bounds
            if view.visible or Rect2(bounds.position + pan, bounds.size).intersects(_room_drawn):
                view.present(bounds, focused, settle, pan, work_seconds)
        else:
            var bounds := area
            if not view.maximized:
                if slots.has(id): bounds = slots[id]
                else:
                    var snap := Arrangement.snap_area(area, current.snaps[id], density) if current.snaps.has(id) else Rect2()
                    bounds = snap if snap.has_area() else _fit(view.floating, area)
            view.present(bounds, focused, settle, Vector2.ZERO, work_seconds)
    if expanded:
        selected.move_to_front()
        if not selected.in_transition(): _hide_expansion_backdrop()
    elif tiled:
        # Floating exceptions and modal dialogs stay above the tiles.
        for view: Frame in _stack.get_children():
            if view in visible and (not slots.has(view.get_instance_id()) or view.maximized): view.move_to_front()
    if clipped:
        _draw_strip(_scroll_offset)
        if animate or resize_offset >= 0.: _animate_scroll(current.strip.offset)
        else:
            _stop_scroll()
            _scroll_target = current.strip.offset
            _draw_strip(_scroll_target)
    else: _stop_scroll()
    _draw_dividers(current.bars, density, expanded, work_seconds)


func _place_room(area: Rect2, seconds: float) -> float:
    var now := motion_time()
    if _room_target != area or seconds == 0.:
        _room_target = area
        if seconds > 0. and not U.reduced_motion and _work_motion \
                and _work_motion.begin_frame(_room_drawn, area, now, seconds):
            _work_until = now + roundi(seconds * 1000000.)
        else:
            if _work_motion: _work_motion.stop()
            _work_until = 0
            _room_drawn = area
        set_process(_scrolling or moving_work_area())
    if moving_work_area(): return _remaining_work_motion(now)
    return 0. if seconds >= 0. else -1.


func _remaining_work_motion(now: int) -> float:
    return maxf(0., float(_work_until - now) / 1000000.)


func _draw_clip() -> void:
    var clipped := _clip.clip_contents
    _clip.position = _room_drawn.position if clipped else Vector2.ZERO
    _clip.size = _room_drawn.size if clipped else _canvas.size
    _stack.position = -_clip.position


func _sample_work_motion(now: int, running: bool) -> void:
    _room_drawn = _work_motion.frame_at(now, _room_target) if running else _room_target
    if _clip.clip_contents: _draw_clip()
    for divider: Divider in _dividers: divider.sample(now, running)
    if not running:
        _work_until = 0
        _work_motion.stop()
    if _clip.clip_contents and not _scrolling and _tile_resize_button == MOUSE_BUTTON_NONE:
        _draw_strip(_scroll_offset)


func _snap_work_motion() -> void:
    if not moving_work_area(): return
    _sample_work_motion(motion_time(), false)
    for view: Frame in _open.values(): view.finish_work_area_motion()
    set_process(_scrolling)


func _hide_expansion_backdrop() -> void:
    for view: Frame in _expansion_backdrop:
        if is_instance_valid(view): view.hide_frame()
    _expansion_backdrop.clear()


func _window_motion_finished(view: Frame) -> void:
    if view.id == active and _expanded(view):
        _hide_expansion_backdrop()
    if _strip_frames.has(view.get_instance_id()) and not view.presented_frame().intersects(_clip.get_global_rect()):
        view.hide_frame()


func _stop_scroll() -> void:
    if not _scrolling: return
    _scroll_motion.stop()
    _scrolling = false
    set_process(moving_work_area())


func _animate_scroll(target: float) -> void:
    if target == _scroll_target and (_scrolling or _scroll_offset == target): return
    _scroll_target = target
    var seconds := Frame.transition_seconds(HudMotion.preferences(null))
    if _scroll_motion and _scroll_motion.begin_scroll(_scroll_offset, target, motion_time(), seconds):
        _scrolling = true
        set_process(true)
        return
    _stop_scroll()
    _draw_strip(target)


func _process(_delta: float) -> void:
    var now := motion_time()
    if moving_work_area():
        _sample_work_motion(now, not U.reduced_motion and now < _work_until)
    if _scrolling:
        var offset: float = _scroll_target if U.reduced_motion else _scroll_motion.offset_at(now)
        if offset == _scroll_target: _stop_scroll()
        _draw_strip(offset)
    set_process(_scrolling or moving_work_area())


func _strip_pan() -> Vector2:
    return Vector2(-roundf(_scroll_offset) / _density().x, 0.)


func _draw_strip(offset: float) -> void:
    _scroll_offset = offset
    var area := _clip.get_global_rect()
    var pan := _strip_pan()
    for id: int in _strip_frames:
        var view := instance_from_id(id) as Frame
        if not view: continue
        var bounds: Rect2 = _strip_frames[id]
        var exposed := Rect2(bounds.position + pan, bounds.size).intersects(area)
        if view.visible:
            view.pan_to(pan)
            if not view.in_transition() and not view.presented_frame().intersects(area): view.hide_frame()
        elif exposed:
            view.present(bounds, _focused and active == view.id, false, pan)


func _draw_dividers(bars: Array[Dictionary], density: Vector2, maximized := false,
        work_seconds := -1., preview := false) -> void:
    if maximized and _arrangement.policy: _arrangement.policy.hide_dividers()
    var count := 0 if maximized else bars.size()
    var now := motion_time()
    for i in count:
        if i == _dividers.size():
            var control := Divider.new()
            control.name = "TileDivider%d" % i
            control.tooltip_text = L10n.text("Drag to resize the split. Double-click to make it even.")
            control.gui_input.connect(_divider_input.bind(control))
            _canvas.add_child(control)
            _canvas.move_child(control, _clip.get_index())
            U.panel(control, U.PAPER, U.R_TRACK)
            control.hide()
            _dividers.append(control)
        var bar := bars[i]
        _dividers[i].place(Arrangement.scale_rect(bar.rect, Vector2.ONE / density), bar.axis, now, work_seconds, preview)
    for i in range(count, _dividers.size()): _dividers[i].conceal()


func _divider_input(event: InputEvent, node: Divider) -> void:
    if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
        return
    var point: Vector2 = node.get_global_transform_with_canvas() * event.position
    if _tile_pointer(point, event, node): node.accept_event()


func _tile_pointer(point: Vector2, event: InputEventMouse, divider: Divider = null) -> bool:
    var button := event as InputEventMouseButton
    var density := _density()
    var overlays: Array[Rect2] = []
    if _tile_resize_button != MOUSE_BUTTON_NONE:
        point += _tile_resize_pointer_offset
        if event is InputEventMouseMotion:
            var preview := _arrangement.resize_preview(point, density, _tile_resize_scroll_origin)
            if preview: _present_tile_resize(preview.frames, preview.bars, preview.get("offset", -1.))
            return true
        if not button or button.pressed or button.button_index != _tile_resize_button: return true
        var offset := -1.
        if layout_mode == "niri":
            offset = _arrangement.resize_preview(point, density, _tile_resize_scroll_origin).get("offset", -1.)
        # The shared policy uses the right button for modifier resize.
        var routed := MOUSE_BUTTON_RIGHT if _tile_resize_from_window else MOUSE_BUTTON_LEFT
        var commit: Dictionary = _arrangement.policy.pointer(point * density, routed, false, false, overlays)
        if commit.has("reflow"):
            _clear_tile_resize()
            return _apply_tile_action(commit, null, offset)
        _cancel_tile_resize()
        return true
    if not button: return false
    var shift := Vector2.ZERO
    if divider:
        # Hit the projected handle, then give it deltas from the displayed press.
        shift = _map_point(point, divider.get_global_rect(), divider.target) - point
    for view: Frame in _open.values():
        if view.accepts_input() and not is_tiled(view):
            var drawn := view.presented_frame()
            overlays.append(Arrangement.scale_rect(Rect2(drawn.position + shift, drawn.size), density))
    var action: Dictionary = _arrangement.policy.pointer((point + shift) * density,
        button.button_index, button.pressed, button.double_click, overlays)
    if action.get("capture", false):
        _tile_resize_button = button.button_index
        _tile_resize_pointer_offset = shift
        shortcuts.commands.capture(_tile_resize_button)
    return _apply_tile_action(action)


func _present_tile_resize(frames: Dictionary, bars: Array[Dictionary], offset: float) -> void:
    var scrolling := offset >= 0.
    if scrolling: _scroll_offset = offset
    var pan := _strip_pan() if scrolling else Vector2.ZERO
    var area := _clip.get_global_rect()
    var committed := _arrangement.desk(workspace).frames
    for id: int in frames:
        var view := instance_from_id(id) as Frame
        if not view or not _open.has(view.id) or view.workspace != workspace or view.minimized or view.in_world:
            continue
        var bounds: Rect2 = frames[id]
        var presented := Rect2(bounds.position + pan, bounds.size)
        if scrolling and not presented.intersects(area):
            if view.visible: view.hide_frame()
            continue
        var previous: Rect2 = committed[id]
        if _tile_resize_button != MOUSE_BUTTON_NONE and bounds.size != previous.size:
            _tile_resize_clients[id] = true
        if not view.visible or view.target_frame() != presented:
            view.resize_preview(bounds, _focused and active == view.id, pan, moving_work_area())
    _draw_dividers(bars, _density(), false, _remaining_work_motion(motion_time()), true)


func _map_point(point: Vector2, from: Rect2, to: Rect2) -> Vector2:
    return to.position + (point - from.position) * (to.size / from.size.max(Vector2.ONE))


func _begin_tile_resize(view: Frame, point: Vector2, button: MouseButton) -> bool:
    if _expanded(view) or not is_tiled(view): return false
    var density := _density()
    var shown := view.presented_frame()
    var native_point := _map_point(point, shown, view.target_frame()) \
        if moving_work_area() and layout_mode != "niri" else point
    if not _arrangement.policy.begin_size(view.get_instance_id(), native_point * density,
            Arrangement.scale_rect(shown, density)): return false
    _tile_resize_button = button
    _tile_resize_pointer_offset = native_point - point
    _tile_resize_from_window = true
    if layout_mode == "niri":
        _stop_scroll()
        _tile_resize_scroll_origin = _scroll_offset
    return true


func _clear_tile_resize() -> void:
    _tile_resize_button = MOUSE_BUTTON_NONE
    _tile_resize_pointer_offset = Vector2.ZERO
    _tile_resize_from_window = false
    _tile_resize_clients.clear()


func _cancel_tile_resize() -> void:
    if _tile_resize_button == MOUSE_BUTTON_NONE: return
    _clear_tile_resize()
    _arrangement.policy.cancel()
    var current := _arrangement.desk(workspace)
    var offset := _tile_resize_scroll_origin if current.mode == "niri" else -1.
    _present_tile_resize(current.frames, current.bars, offset)


func _fit(rect: Rect2, area := Rect2()) -> Rect2:
    if not area.has_area(): area = room()
    var extent := rect.size.max((Layout.tile_size() / _density()).ceil()).min(area.size)
    return Rect2(rect.position.clamp(area.position, area.end - extent), extent)


func has_point_at(point: Vector2) -> bool:
    return _view_at(point) != null


func _view_at(point: Vector2) -> Frame:
    if _clip.clip_contents and not _clip.get_global_rect().has_point(point): return null
    for i in range(_stack.get_child_count() - 1, -1, -1):
        var view := _stack.get_child(i) as Frame
        if view.accepts_input() and view.contains_point(point): return view
    return null


func begin_drag(view: Frame, point: Vector2, edges := Vector2.ZERO, button := MOUSE_BUTTON_LEFT) -> void:
    if view.fullscreen or not focus(view.id) or active != view.id: return
    _drag = view
    _drag_button = button
    _press = point
    _edges = edges
    _drag_moved = false
    _drag_tiled = is_tiled(view)
    _origin = view.presented_frame() if _drag_tiled else view.capture_frame()
    _drag_floating = view.floating
    _drag_snapped = _arrangement.desk(workspace).snaps.get(view.get_instance_id(), Vector2.ZERO)
    _drag_anchor = _anchored.get(view.id, Vector2.ZERO)
    _drag_maximized = view.maximized
    if shortcuts.commands: shortcuts.commands.capture(button)


func _motion(point: Vector2) -> void:
    var delta := (point - _press).round()
    if not delta and not _drag_moved: return
    var current := _arrangement.desk(workspace)
    if _drag_tiled:
        _drag_moved = true
        var target := _drop_target(point)
        var area := _clip.get_global_rect() if _clip.clip_contents else room()
        _preview(target.presented_frame().intersection(area) if target else Rect2())
        return
    var id := _drag.get_instance_id()
    _anchored.erase(_drag.id)
    var was_maximized := _drag.maximized
    if was_maximized or (not _edges and current.snaps.has(id)):
        var anchor := (_press - _origin.position) / _origin.size.max(Vector2.ONE)
        _origin = _drag.floating
        _origin.position = (_press - anchor * _origin.size).round()
        _drag.maximized = false
        current.snaps.erase(id)
    elif _edges:
        current.snaps.erase(id)
    _drag_moved = true
    var bounds := _origin
    if not _edges: bounds.position += delta
    else:
        var area := room()
        var minimum := (Layout.tile_size() / _density()).ceil().min(area.size)
        for axis in 2:
            if _edges[axis] < 0:
                var end := _origin.end[axis]
                bounds.position[axis] = clampf(_origin.position[axis] + delta[axis], area.position[axis], end - minimum[axis])
                bounds.size[axis] = end - bounds.position[axis]
            elif _edges[axis] > 0:
                bounds.size[axis] = clampf(_origin.size[axis] + delta[axis], minimum[axis], area.end[axis] - _origin.position[axis])
    _drag.floating = _fit(bounds)
    _drag.present(_drag.floating, true, false)
    if was_maximized: _update()
    if not _edges: _preview(Arrangement.snap_preview(room(), point, _density()))


func _drop_target(point: Vector2) -> Frame:
    var frames: Dictionary[int, Rect2] = {}
    for i in range(_stack.get_child_count() - 1, -1, -1):
        var view := _stack.get_child(i) as Frame
        if view.accepts_input() and not view.transient: frames[view.get_instance_id()] = view.presented_frame()
    var id: int = _arrangement.policy.drop_target(_drag.get_instance_id(), point,
        _clip.get_global_rect() if _clip.clip_contents else Rect2(), frames)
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
    _drag_button = MOUSE_BUTTON_NONE
    _guide.hide()
    if not moved:
        _reflow()
        return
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
            if edge.is_zero_approx():
                if can_maximize(view):
                    view.maximized = true
                    _update()
                    return
            else:
                _arrangement.desk(workspace).snaps[view.get_instance_id()] = edge
        _reflow()


func _cancel_interaction() -> void:
    var current := _arrangement.desk(workspace)
    if _drag and _drag_moved and not _drag_tiled:
        var id := _drag.get_instance_id()
        _drag.floating = _drag_floating
        _drag.maximized = _drag_maximized
        if _drag_snapped != Vector2.ZERO: current.snaps[id] = _drag_snapped
        if _drag_anchor != Vector2.ZERO: _anchored[_drag.id] = _drag_anchor
    _drag = null
    _drag_button = MOUSE_BUTTON_NONE
    _cancel_tile_resize()
    if _guide: _guide.hide()
    if current.strip and current.strip.panning():
        var view := frame(active)
        if current.strip.cancel_pan(view.get_instance_id() if view else -1):
            _draw_strip(current.strip.offset)


func _gesture_active() -> bool:
    var strip := _arrangement.desk(workspace).strip
    return _drag != null or _tile_resize_button != MOUSE_BUTTON_NONE or (strip != null and strip.panning())


func _window_unfocused() -> void:
    release_focus()
    if shortcuts.commands: shortcuts.commands.reset()


func _apply_tile_action(action: Dictionary, view: Frame = null, resize_offset := -1.) -> bool:
    if not action: return false
    if action.has("layout"):
        set_layout_mode(action.layout, action.tidy)
        return true
    if action.has("focus"):
        var target := instance_from_id(action.focus) as Frame
        return target != null and _available(target) and focus(target.id)
    var current := _arrangement.desk(workspace)
    var density := _density()
    if action.has("guide"): _preview(Arrangement.scale_rect(action.guide, Vector2.ONE / density))
    if action.has("ratio"): current.ratio = action.ratio
    var release: bool = action.get("release", false)
    var place := action.has("move") or action.has("size")
    var expand: bool = view != null and (release or action.get("unzoom", false))
    if expand:
        view.maximized = false
        view.fullscreen = false
        _enforce_tile_state(view)
    if view and release: current.snaps.erase(view.get_instance_id())
    if view and place:
        _anchored.erase(view.id)
        var bounds := view.floating if release else view.target_frame()
        bounds.position += action.get("move", Vector2.ZERO) / density
        if action.has("size"): bounds.size = Vector2(action.size) / density + view.decoration()
        view.floating = _fit(bounds)
    if action.has("reflow") or release or place:
        if expand: _update(action.get("reflow", true), resize_offset)
        else: _reflow(action.get("reflow", true), resize_offset)
    if action.has("ratio"): layout_changed.emit(workspace, current.mode, current.ratio)
    return true


func _resize_by(view: Frame, axis: int, pixels: float) -> void:
    if not view or not _arrangement.policy: return
    var id := view.get_instance_id()
    var current := _arrangement.desk(workspace)
    var policy = _arrangement.policy
    _apply_tile_action(policy.prepare_resize(id, _expanded(view), current.snaps.has(id)), view)
    var density := _density()
    var chrome := view.decoration()
    var requested := Vector2i(((view.target_frame().size - chrome) * density).round())
    var available := (room().size - chrome) * density
    _apply_tile_action(policy.resize_by(id, axis, pixels, requested, Vector2i.ZERO, available), view)


func _width_memory(view: Frame, save: bool) -> void:
    if not view or not _arrangement.policy: return
    var width := view.target_frame().size.x * _density().x
    var delta: Variant = _arrangement.policy.width_delta(view.get_instance_id(), width, save)
    if delta != null: _resize_by(view, Vector2.AXIS_X, delta)


func _direction(step: Vector2, moving: bool) -> void:
    var view := frame(active)
    if not view or not _arrangement.policy: return
    var id := view.get_instance_id()
    var bounds: Dictionary[int, Rect2] = {}
    if not moving and _arrangement.policy.needs_bounds(id):
        var density := _density()
        for other: Frame in _open.values():
            if other.accepts_input(): bounds[other.get_instance_id()] = Arrangement.scale_rect(other.presented_frame(), density)
    var hidden: Array[int] = []
    var release := _expanded(view) or _arrangement.desk(workspace).snaps.has(id)
    _apply_tile_action(_arrangement.policy.direction(id, step, moving, release, bounds, hidden,
        _arrangement.order), view)


func _flip(view: Frame) -> void:
    if not view or view.transient or not _arrangement.policy: return
    var id := view.get_instance_id()
    _apply_tile_action(_arrangement.policy.prepare_flip(id, _expanded(view)), view)
    if _apply_tile_action(_arrangement.policy.flip(id), view) and layout_mode == "dwindle":
        var next := _arrangement.desk(workspace).splits.next_axis
        if next >= 0:
            var split := L10n.text("side by side") if next == 0 else L10n.text("stacked")
            notice.emit(L10n.text("Next window") + "  ·  " + split)


func _float(view: Frame) -> void:
    if not view or view.transient or not _arrangement.policy: return
    _apply_tile_action(_arrangement.policy.toggle_float(view.get_instance_id(), tiled, _members()), view)


func _shortcut_launch(kind: String) -> void:
    if kind == "files": kind = Apps.file_manager()
    elif kind == "browser": kind = Apps.default_browser if Apps.default_browser else "firefox"
    if kind: launch(kind)


func _back(view: Frame) -> void:
    if _expanded(view):
        view.fullscreen = false
        view.maximized = false
        _update()
    else: release_focus()


func _execute_shortcut(command: Dictionary, repeat: bool) -> bool:
    if not command: return false
    var view := frame(active)
    match command.action:
        "consume": pass
        "page": go(command.page, command.moving, command.follow)
        "previous": go(_previous_workspace)
        "cycle_page": _cycle_workspace(command.step)
        "cycle_app": return repeat or cycle(command.step) or command.consume
        "tile": _direction(command.step, command.swap)
        "resize": _resize_by(view, command.axis, command.pixels)
        "width": _width_memory(view, command.save)
        "flip": _flip(view)
        "float": _float(view)
        "layout": set_layout_mode(shortcuts.commands.layout(TileModes.MODES, layout_mode, command.step), false)
        "launch": _shortcut_launch(command.kind)
        "back": _back(view)
        "fullscreen": _toggle_expansion(active, true)
        "maximize": maximize(active)
        "client_fullscreen": host.send_key(KEY_F11)
        "edit": host.edit(command.key)
        "minimize": minimize(active)
        "close": close_window(active)
        _: return false
    return true


func shortcut_ids() -> Array[String]:
    var ids: Array[String] = []
    var model := shortcuts.bindings
    for id: String in model.rows:
        if SHORTCUT_TARGETS.has(id) or id in ["drag", "size", "wheel_next", "wheel_prev", "escape"]:
            ids.append(id)
        elif model.rows[id].scope == "desktop" and shortcuts.commands:
            var command: Dictionary = shortcuts.commands.bound(id, model.rows[id].code, {
                "showing":true, "using":true,
            })
            if command and command.action != "work_focus": ids.append(id)
    return ids


func claim_key(event: InputEventKey) -> bool:
    if shortcuts.commands and event.pressed and not event.echo:
        var physical := event.physical_keycode if event.physical_keycode else event.keycode
        shortcuts.track_alt(event, physical)
        shortcuts.commands.claim(physical)
    return true


func command_key(event: InputEventKey, enabled := true, launcher_active := false) -> bool:
    var commands = shortcuts.commands
    if not commands: return false
    var physical := event.physical_keycode if event.physical_keycode else event.keycode
    shortcuts.track_alt(event, physical)
    if not event.pressed: return commands.release(physical)
    var claimed: bool = commands.claimed(physical)
    if event.echo and not claimed: return false
    if enabled and physical == KEY_ESCAPE and not event.get_modifiers_mask() and _gesture_active():
        if not event.echo:
            if _tile_resize_button != MOUSE_BUTTON_NONE:
                _cancel_tile_resize()
                if layout_mode == "niri": _animate_scroll(_arrangement.desk(workspace).strip.offset)
            else:
                _cancel_interaction()
                _reflow(false)
        return claim_key(event)
    if shortcuts.altgr(event): return claimed
    var id := shortcuts.lookup(event)
    var target: String = SHORTCUT_TARGETS.get(id, "")
    var model := shortcuts.bindings
    var owner := get_viewport().gui_get_focus_owner()
    var typing := owner is LineEdit or owner is TextEdit
    var busy: bool = _gesture_active() or host.capturing()
    if target in OVERLAY_SHORTCUTS and (not typing or event.get_modifiers_mask() or event.keycode >= KEY_SPECIAL):
        if model.rows[id].scope == "game" and app_focused(): return claimed
        if not busy and not event.echo: shortcut_requested.emit(target)
        return claim_key(event)
    if not enabled and not launcher_active: return claimed
    if busy: return claim_key(event) if event.meta_pressed else claimed
    if physical == KEY_META or (event.meta_pressed and physical in [KEY_SHIFT, KEY_CTRL, KEY_ALT]):
        return claim_key(event)
    if typing and not launcher_active: return claimed
    if not id:
        if enabled and _focused and physical == KEY_ESCAPE and not event.get_modifiers_mask():
            if not event.echo: _back(frame(active))
            return claim_key(event)
        return claim_key(event) if event.meta_pressed else claimed
    var row: Dictionary = model.rows[id]
    if row.scope not in ["desktop", "game"] or (row.scope == "game" and app_focused()):
        return claimed
    if launcher_active and typing and not event.get_modifiers_mask(): return claimed
    if target:
        if not event.echo: shortcut_requested.emit(target)
        return claim_key(event)
    if id == "escape":
        if not event.echo: host.send_key(KEY_ESCAPE)
        return claim_key(event)
    if event.echo and commands.suppress_bound_repeat(physical, row.code): return true
    var command: Dictionary = commands.bound(id, row.code, {
        "showing":true, "using":_focused, "repeat":event.echo,
    })
    if launcher_active and not enabled:
        if not command or command.action not in ["page", "previous", "cycle_page", "launch"]:
            return claimed
        if not event.echo: shortcut_requested.emit("dismiss")
    if _execute_shortcut(command, event.echo): return claim_key(event)
    return claim_key(event) if event.meta_pressed else claimed


func _scroll_input(event: InputEventMouse) -> bool:
    var current := _arrangement.desk(workspace)
    if current.mode != "niri" or not current.strip: return false
    var strip := current.strip
    if event is InputEventMouseMotion:
        if not strip.panning(): return false
        _draw_strip(strip.pan_to(event.position.x, _density().x))
        return true
    if not event is InputEventMouseButton: return false
    if not strip.panning() and _over_overlay(event.position): return false
    var view := _open.get(active) as Frame
    if _expanded(view): return false
    var action := strip.button(event, shortcuts.modifier(event), _density(), _scroll_offset,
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


func _over_overlay(point: Vector2) -> bool:
    var hovered := get_viewport().gui_get_hovered_control()
    return hovered != null and not _stack.is_ancestor_of(hovered) and hovered.get_global_rect().has_point(point)


func _window_pointer(button: InputEventMouseButton, route: String) -> bool:
    if _over_overlay(button.position): return false
    var view := _view_at(button.position)
    if not view: return false
    shortcuts.commands.capture(button.button_index)
    if not _focused or active != view.id: focus(view.id)
    if active != view.id or view.fullscreen: return true
    if route == "Move":
        begin_drag(view, button.position, Vector2.ZERO, button.button_index)
    elif is_tiled(view):
        _begin_tile_resize(view, button.position, button.button_index)
    else:
        var edge: Vector2 = shortcuts.commands.resize_edge(view.presented_frame(), button.position)
        begin_drag(view, button.position, edge, button.button_index)
    return true


func handle(event: InputEvent, enabled := true, launcher_active := false) -> bool:
    if event is InputEventKey:
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        # Key repeats from a previous focus must never type into another client.
        if event.echo and not _held_keys.has(code): return true
        if event.pressed: _held_keys[code] = true
        else: _held_keys.erase(code)
        if not enabled or not _focused: return false
        if active == "controls" and _scroll_controls(event): return true
        return host.key(event)
    if not event is InputEventMouse: return false
    var button := event as InputEventMouseButton
    var route := "Ignore"
    if button and not button.pressed:
        route = shortcuts.pointer(button, enabled, launcher_active, _gesture_active())
    if _drag:
        if event is InputEventMouseMotion: _motion(event.position)
        elif button and button.button_index == _drag_button and not button.pressed: _end_drag(event.position)
        return true
    if _tile_resize_button != MOUSE_BUTTON_NONE:
        _tile_pointer(event.position, event)
        return true
    if route == "Release": return true
    if enabled:
        var strip := _arrangement.desk(workspace).strip
        if strip and strip.panning(): return _scroll_input(event)
        if host.captured(event): return true
    if button and button.pressed and (enabled or launcher_active):
        route = shortcuts.pointer(button, enabled, launcher_active, false)
    match route:
        "PreviousPage":
            if launcher_active and not enabled: shortcut_requested.emit("dismiss")
            _cycle_workspace(-1)
            return true
        "NextPage":
            if launcher_active and not enabled: shortcut_requested.emit("dismiss")
            _cycle_workspace(1)
            return true
        "Consume": return true
        "Move", "Resize":
            if _window_pointer(button, route): return true
    if not enabled: return false
    if _scroll_input(event): return true
    if button and button.pressed:
        if _over_overlay(event.position): return false
        var view := _view_at(event.position)
        if view and (active != view.id or not _focused):
            focus(view.id)
            if active != view.id: return true # Native modal redirected the press.
    # Let Godot dispatch to the topmost client, toolbar or HUD control.
    return false
