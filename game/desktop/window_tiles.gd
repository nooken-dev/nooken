extends RefCounted
## Each workspace keeps its split tree and scrolling strip. A temporary
## float or minimize keeps its place until the session really ends.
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
var _floating := {}
var frames := {}
var _bars: Array[Dictionary] = []
var _controls: Array[Control] = []
var _drag := {}
var _button := MOUSE_BUTTON_LEFT
var _offset := Vector2.ZERO
var _widths := {}


func setup(manager) -> void:
    space = manager


static func saved_mode(data: Dictionary, fallback := "dwindle") -> String:
    var named = data.get("layout","")
    if named in MODES: return named
    if data.has("tiled"): return "tiled" if data.tiled else "floating"
    return fallback


func select(owner: String, ratio: float) -> void:
    if not _trees.has(owner):
        var fresh := SplitTree.new()
        fresh.root_ratio = ratio
        _trees[owner] = fresh
        _strips[owner] = Scroll.new()
    tree = _trees[owner]
    strip = _strips[owner]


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
    _floating.erase(id)
    _widths.erase(id)


func is_floated(id: int) -> bool:
    return _floating.has(id)


func is_tile(id: int) -> bool:
    return space.tiled and not is_floated(id)


func float_window(id: int) -> void:
    _floating[id] = true


func retile(id: int) -> void:
    _floating.erase(id)


func clear_exceptions() -> void:
    for id in space.pages.members(): retile(id)


func calculate(slots: Array[int]) -> Dictionary:
    hide_dividers()
    var visible: Array[int] = []
    var hidden: Array[int] = []
    var all_ids: Array[int] = space.pages.members()
    for id in all_ids:
        if id in slots and is_tile(id): visible.append(id)
        else: hidden.append(id)
    var area: Rect2 = space.room()
    var gap: float = space.tile_gap()
    if space.layout_name == "dwindle":
        frames = tree.layout(area,all_ids,space.desk.selected,gap,hidden)
        _bars = tree.dividers
        space.ratio = tree.root_ratio
    elif space.layout_name == "niri":
        frames = strip.layout(area,all_ids,visible,space.desk.selected,gap)
    elif space.layout_name == "tiled":
        frames = Layout.tiles(area,visible,gap,space.ratio)
        var axis := Layout.split_axis(area,visible.size())
        if axis >= 0:
            var rect := area
            rect.position[axis] = frames[visible[0]].end[axis]
            rect.size[axis] = gap
            _bars = [{"id":0,"axis":axis,"rect":rect,"area":area,"count":visible.size()}]
    else:
        frames = {}
    return frames


func hide_dividers() -> void:
    for bar in _controls: bar.hide()
    _bars = []
    cancel()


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
    _drag = {}
    space._split = false


func _save() -> void:
    if space.layout_name == "dwindle": space.ratio = tree.root_ratio
    space._save_layout()
    space.reflow()


func _ratio(bar: Dictionary, point: Vector2) -> float:
    if bar.id == 0: return Layout.split_ratio(bar.area,bar.count,point,space.tile_gap())
    var axis: int = bar.axis
    var free: float = bar.area.size[axis] - bar.rect.size[axis]
    return clampf((point[axis]-bar.area.position[axis]-bar.rect.size[axis]*.5)/free,bar.min,bar.max)


func _preview(bar: Dictionary, point: Vector2) -> void:
    var rect: Rect2 = bar.rect
    var axis: int = bar.axis
    var free: float = bar.area.size[axis]-rect.size[axis]
    rect.position[axis] = bar.area.position[axis] + roundf(_ratio(bar,point)*free)
    space._guide_at(rect)


func begin_size(id: int, point: Vector2) -> bool:
    # Modifier + right drag works anywhere inside an application. Select
    # the nearest edge of this pane without sending a click into the app.
    if not frames.has(id) or space.zoomed >= 0: return false
    if space.layout_name == "niri":
        var frame: Rect2 = space.views[id].bounds
        var side := -1. if point.x < frame.get_center().x else 1.
        _drag = {"column":id,"frame":frame,"start":point.x,"side":side}
        _button = MOUSE_BUTTON_RIGHT
        space._split = true
        return true
    var best := INF
    var next := {}
    for bar in _bars:
        if not bar.area.encloses(frames[id]): continue
        var distance := absf(point[bar.axis]-bar.rect.get_center()[bar.axis])
        if distance < best:
            best = distance
            next = bar
    if not next: return false
    _drag = next
    _offset = next.rect.get_center()-point
    _button = MOUSE_BUTTON_RIGHT
    space._split = true
    return true


func pointer(event: InputEventMouse) -> bool:
    if space.zoomed >= 0 or space.desk.flat._drag: return false
    var point: Vector2 = event.position*space.density()
    if _drag.has("column"):
        _resize_column(event,point.x)
        return true
    if not _bars: return false
    if _drag:
        point += _offset
        if event is InputEventMouseButton and event.button_index == _button and not event.pressed:
            if _drag.id == 0: space.ratio = _ratio(_drag,point)
            else: tree.drag(_drag.id,point)
            _save()
        else: _preview(_drag,point)
        return true
    for bar in _bars:
        if not bar.rect.has_point(point): continue
        for id: int in _floating:
            if space.views.has(id) and space.views[id].visible and space.views[id].bounds.has_point(point):
                return false
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
            if event.double_click:
                if bar.id == 0: space.ratio = .5
                else: tree.reset(bar.id)
                _save()
            else:
                _drag = bar
                _button = MOUSE_BUTTON_LEFT
                _offset = bar.rect.get_center()-point
                space._split = true
        return true
    return false


func _resize_column(event: InputEventMouse, x: float) -> void:
    var frame: Rect2 = _drag.frame
    var width := strip.fit_width(frame.size.x + (x - _drag.start) * _drag.side)
    if event is InputEventMouseButton and event.button_index == _button and not event.pressed:
        strip.resize(_drag.column,Vector2.AXIS_X,width - frame.size.x)
        space.reflow()
    else:
        frame.size.x = width
        space._guide_at(frame.intersection(space.room()))


func swap(id: int, other: int) -> bool:
    if other < 0 or other == id or not frames.has(id) or not frames.has(other): return false
    if space.layout_name == "dwindle":
        if not tree.swap(id,other): return false
    elif space.layout_name == "niri":
        strip.swap(id,other)
    else:
        var first: int = space._order.find(id)
        var second: int = space._order.find(other)
        if first < 0 or second < 0: return false
        space._order[first] = other
        space._order[second] = id
    space.reflow(false,true)
    return true


func direction(step: Vector2, move: bool) -> bool:
    var id: int = space.desk.selected
    if not space.showing: return false
    if move and not is_tile(id):
        var view = _free_view(id)
        if not view: return false
        return view.place_floating(view.bounds.position+step*64.,Vector2i.ZERO,true)
    if space.layout_name == "niri" and frames.has(id):
        var neighbor := strip.neighbor(id,step)
        if neighbor < 0: return false
        if not move:
            space.desk.focus_screen(neighbor)
        elif step.x != 0.:
            space.zoomed = -1
            strip.move_column(id,neighbor)
            space.reflow()
        else:
            space.zoomed = -1
            return swap(id,neighbor)
        return true
    # Navigation from a maximized pane uses the underlying layout.
    var map := {} if space.layout_name == "niri" else frames.duplicate()
    if not move:
        for other in space.pages.members(false):
            if not map.has(other) and space.views.has(other) and (space.layout_name != "niri" or space.views[other].visible):
                map[other] = space.views[other].bounds
    var next := tree.neighbor_in(map,id,step)
    if next < 0: return false
    if move:
        space.zoomed = -1
        return swap(id,next)
    space.desk.focus_screen(next)
    return true


func _free_view(id: int):
    if not space.views.has(id): return null
    if space.zoomed >= 0 or space._snaps.has(id):
        space.zoomed = -1
        space.unsnap(id)
        space.reflow()
    return space.views[id]


func toggle_float(id: int) -> void:
    if not space.tiled:
        # Super+T is a one-window action even in the all-floating layout.
        for other in space.pages.members():
            if other!=id: _floating[other] = true
        retile(id)
        space.set_layout("dwindle",false)
        return
    space.zoomed = -1
    if _floating.has(id):
        _floating.erase(id)
    else:
        _floating[id] = true
        space.unsnap(id)
    space.reflow()


func flip(id: int) -> bool:
    if space.layout_name == "niri":
        if not strip.toggle_stack(id): return false
        space.zoomed = -1
        space.reflow()
        return true
    if space.layout_name != "dwindle": space.set_layout("dwindle")
    if not is_tile(id): toggle_float(id)
    if space.zoomed >= 0:
        space.zoomed = -1
        space.reflow()
    if not tree.toggle_split(id): return false
    space.reflow()
    return true


func resize_by(id: int, axis: int, amount: float) -> bool:
    if not space.views.has(id): return false
    if space.zoomed >= 0:
        space.zoomed = -1
        space.reflow()
    if not is_tile(id):
        var view = _free_view(id)
        var pixels: Vector2i = view._requested if view._requested != Vector2i.ZERO else view._full
        if pixels == Vector2i.ZERO: return false
        pixels[axis] = clampi(pixels[axis]+roundi(amount),128,roundi(space.room().size[axis]))
        return view.place_floating(view.bounds.position,pixels)
    if space.layout_name == "niri":
        if not strip.resize(id,axis,amount): return false
        space.reflow()
        return true
    if space.layout_name == "dwindle":
        if not tree.resize_by(id,axis,amount): return false
    else:
        if not _bars or _bars[0].axis != axis: return false
        var bar := _bars[0]
        var point: Vector2 = bar.rect.get_center()
        point[axis] += amount if frames[id].get_center()[axis] < point[axis] else -amount
        space.ratio = _ratio(bar,point)
    _save()
    return true


func width_memory(id: int, remember: bool) -> void:
    var width: float = space.views[id].bounds.size.x
    if remember:
        _widths[id] = width
    elif _widths.has(id):
        resize_by(id,0,_widths[id]-width)
