extends RefCounted
## Each desk retains the same native tree and strip. The tile policy returns
## scene commands after releasing both models so reflow can safely re-enter it.
const SplitTree = preload("res://desktop/dwindle.gd")
const Scroll = preload("res://desktop/scrolling_tiles.gd")
const Layout = preload("res://desktop/window_layout.gd")
const U = preload("res://ui/paint.gd")
const MODES := ["dwindle","floating","tiled","niri"]

var space
var tree: SplitTree
var strip: Scroll
var _trees := {}
var _strips := {}
var _policy = ClassDB.instantiate(&"LandsideTiles")
var frames := {}
var _bars: Array[Dictionary] = []
var _controls: Array[Control] = []


func setup(manager) -> void:
    space = manager


static func saved_mode(data: Dictionary, fallback := "dwindle") -> String:
    return ClassDB.class_call_static(&"LandsideTiles", &"saved_mode", data, fallback)


func select(owner: String, ratio: float) -> void:
    if not _trees.has(owner):
        var fresh := SplitTree.new()
        fresh.root_ratio = ratio
        _trees[owner] = fresh
        _strips[owner] = Scroll.new()
    tree = _trees[owner]
    strip = _strips[owner]
    _policy.select(tree._tree, strip._strip)


func unplace(id: int, workspace_key: Variant = null) -> void:
    if workspace_key == null:
        for branch: SplitTree in _trees.values(): branch.remove(id)
        for scrolling: Scroll in _strips.values(): scrolling.remove(id)
    elif _trees.has(workspace_key):
        _trees[workspace_key].remove(id)
        _strips[workspace_key].remove(id)


func discard_workspace(workspace_key: String) -> void:
    _trees.erase(workspace_key)
    _strips.erase(workspace_key)


func remove(id: int) -> void:
    unplace(id)
    _policy.remove(id)


func is_floated(id: int) -> bool:
    return _policy.is_floated(id)


func is_tile(id: int) -> bool:
    return _policy.is_tile(id, space.tiled)


func float_window(id: int) -> void:
    _policy.set_floating(id, true)


func retile(id: int) -> void:
    _policy.set_floating(id, false)


func clear_exceptions() -> void:
    _policy.clear_exceptions(space.pages.members())


func calculate(slots: Array[int]) -> Dictionary:
    hide_dividers()
    var layout: Dictionary = _policy.calculate(
        space.layout_name, space.room(), space.pages.members(), slots,
        space.desk.selected, space.tile_gap(), Layout.tile_size(), space.ratio)
    frames = layout.frames
    _bars = layout.bars
    space.ratio = layout.ratio
    return frames


func hide_dividers() -> void:
    for bar in _controls: bar.hide()
    _bars = []
    _policy.hide_dividers()
    space._split = false


func draw_dividers() -> void:
    if space.zoomed >= 0: return
    var density: Vector2 = space.density()
    for i in _bars.size():
        if i >= _controls.size():
            var hit := Control.new()
            hit.name = "TileDivider" + (str(i+1) if i else "")
            space.add_child(hit)
            # A floating window can overlap a split. Keep its client and
            # title bar on top of both the painted grip and its hit target.
            space.move_child(hit,space.stack_clip.get_index())
            hit.tooltip_text = L10n.text("Drag to resize the split. Double-click to make it even.")
            U.panel(hit,U.PAPER,U.R_TRACK).mouse_filter = Control.MOUSE_FILTER_IGNORE
            _controls.append(hit)
        var node := _controls[i]
        var rect: Rect2 = _bars[i].rect
        var axis: int = _bars[i].axis
        node.position = rect.position / density
        node.size = rect.size / density
        node.mouse_default_cursor_shape = Control.CURSOR_HSIZE if axis == 0 else Control.CURSOR_VSIZE
        var grip := node.get_child(0) as Control
        grip.size = Vector2(4,44) if axis == 0 else Vector2(44,4)
        grip.position = ((node.size-grip.size)*.5).round()
        node.show()


func cancel() -> void:
    _policy.cancel()
    space._split = false


func begin_size(id: int, point: Vector2) -> bool:
    if space.zoomed >= 0 or not space.views.has(id): return false
    if not _policy.begin_size(id, point, space.views[id].presented_frame()): return false
    space._split = true
    return true


func pointer(event: InputEventMouse) -> bool:
    if space.zoomed >= 0 or space.desk.flat._drag: return false
    var point: Vector2 = event.position * space.density()
    if not space._split and (not _bars or not _policy.accepts(point)): return false
    var overlays: Array[Rect2] = []
    if not space._split:
        for id: int in _policy.floating_ids():
            var view = space.views.get(id)
            if view and view.visible: overlays.append(view.presented_frame())
    var button := event as InputEventMouseButton
    return _apply(-1, _policy.pointer(point, button.button_index if button else MOUSE_BUTTON_NONE,
        button and button.pressed, button and button.double_click, overlays))


func drop_target(id: int, point: Vector2) -> int:
    var frames: Dictionary[int, Rect2] = {}
    for index in range(space.stack.get_child_count() - 1, -1, -1):
        var view = space.stack.get_child(index)
        if view.visible: frames[view.id] = view.presented_frame()
    return _policy.drop_target(id, point, space.room() if space.stack_clip.clip_contents else Rect2(), frames)


func swap(id: int, other: int) -> bool:
    return _apply(id, _policy.swap(id, other, space._order))


func direction(step: Vector2, move: bool) -> bool:
    if not space.showing: return false
    var id: int = space.desk.selected
    var bounds: Dictionary[int,Rect2] = {}
    var hidden: Array[int] = []
    if not move and _policy.needs_bounds(id):
        for other in space.pages.members(false):
            var view = space.views.get(other)
            if not view: continue
            bounds[other] = view.bounds
            if not view.visible: hidden.append(other)
    var release: bool = space.zoomed >= 0 or space._snaps.has(id)
    return _apply(id, _policy.direction(id, step, move, release, bounds, hidden, space._order))


func toggle_float(id: int) -> void:
    _apply(id, _policy.toggle_float(id, space.tiled, space.pages.members()))


func flip(id: int) -> bool:
    _apply(id, _policy.prepare_flip(id, space.zoomed >= 0))
    return _apply(id, _policy.flip(id))


func resize_by(id: int, axis: int, amount: float) -> bool:
    if not space.views.has(id): return false
    _apply(id, _policy.prepare_resize(id, space.zoomed >= 0, space._snaps.has(id)))
    var view = space.views[id]
    return _apply(id, _policy.resize_by(id, axis, amount, view._requested, view._full, space.room().size))


func width_memory(id: int, remember: bool) -> void:
    var delta: Variant = _policy.width_delta(id, space.views[id].bounds.size.x, remember)
    if delta != null: resize_by(id, Vector2.AXIS_X, delta)


func _apply(id: int, command: Dictionary) -> bool:
    if not command: return false
    if command.has("capture"): space._split = true
    if command.has("guide"): space._guide_at(command.guide)
    if command.has("focus"): space.desk.focus_screen(command.focus)
    if command.has("layout"): space.set_layout(command.layout, command.tidy)
    if command.has("move") and not space.views.has(id): return false
    if command.get("unzoom_first", false):
        space.zoomed = -1
        space.reflow(false, true)
    if command.get("release", false):
        space.zoomed = -1
        space.unsnap(id)
        space.reflow(false, true)
    if command.has("move") or command.has("size"):
        var view = space.views[id]
        return view.place_floating(view.bounds.position + command.get("move", Vector2.ZERO),
            command.get("size", Vector2i.ZERO), true)
    if command.get("unzoom", false): space.zoomed = -1
    if command.has("ratio"):
        space.ratio = command.ratio
        space._save_layout()
    if command.has("reflow"): space.reflow(false, command.reflow)
    return true
