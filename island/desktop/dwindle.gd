extends RefCounted
## One persistent split tree per desk. All geometry is in physical pixels.
## Call layout after a mutation. Only the visible branches get dividers.
const X := Vector2.AXIS_X
const Y := Vector2.AXIS_Y
const Layout = preload("res://desktop/window_layout.gd")
const DRAG_ROOM := 8.


class Pane:
    var slot: int
    var id := -1
    var axis := 0
    var ratio := .5
    var automatic := true
    var first: Pane
    var second: Pane
    var units := Vector2.ZERO

    func _init(window: int) -> void:
        slot = window


var dividers: Array[Dictionary] = []
var next_axis := -1
var _root: Pane
var _leaves := {}
var _splits := {}
var _frames := {}
var _focused := -1
var _serial := 0
var _seed := .5

# Save the preferred fraction, independent of temporary minimum sizes or a
# hidden root branch. A new pair starts with the last saved root fraction.
var root_ratio: float:
    get: return _root.ratio if _root and _root.slot < 0 else _seed
    set(value):
        _seed = clampf(value, 0., 1.) if is_finite(value) else .5
        if _root and _root.slot < 0:
            _root.ratio = _seed
            _root.automatic = _seed == .5


func clear() -> void:
    _root = null
    _leaves.clear()
    _splits.clear()
    _frames = {}
    dividers = []
    _focused = -1
    _seed = .5
    next_axis = -1


func focus(slot: int) -> void:
    if _leaves.has(slot): _focused = slot


func remove(slot: int) -> bool:
    if not _leaves.has(slot): return false
    var live := _leaves.duplicate()
    live.erase(slot)
    _prune(live)
    _frames = {}
    dividers = []
    return true


func _prune(live: Dictionary) -> void:
    _seed = root_ratio
    _root = _keep(_root, live)
    if not _leaves.has(_focused): _focused = -1


func _keep(node: Pane, live: Dictionary) -> Pane:
    if not node: return null
    if node.slot >= 0:
        if live.has(node.slot): return node
        _leaves.erase(node.slot)
        return null
    node.first = _keep(node.first, live)
    node.second = _keep(node.second, live)
    if node.first and node.second: return node
    _splits.erase(node.id)
    return node.first if node.first else node.second


static func _long_axis(area: Rect2) -> int:
    return X if area.size.x >= area.size.y else Y


func _insert(slot: int, target: int, room: Rect2, gap: float, hidden: Array) -> void:
    var leaf := Pane.new(slot)
    if not _root:
        _root = leaf
    else:
        # Turn the old leaf into the split. Its parent and every other
        # divider retain their identities, even when the window list changes.
        var node: Pane = _leaves[target]
        _serial += 1
        node.id = _serial
        node.slot = -1
        var visible := _frames.has(target) and slot not in hidden
        var forced := visible and next_axis in [X, Y]
        node.axis = next_axis if forced else _long_axis(_frames.get(target, room))
        node.ratio = _seed if node == _root else .5
        node.automatic = node.ratio == .5
        node.first = Pane.new(target)
        node.second = leaf
        _leaves[target] = node.first
        _splits[node.id] = node
        if visible and not forced: _fit_axis(node, room.size, gap, hidden)
        if visible: next_axis = -1
    _leaves[slot] = leaf


# Prefer the long axis unless that would needlessly squeeze the controls.
# Check the full tree because an ancestor can give the new pair more space.
func _fit_axis(node: Pane, size: Vector2, gap: float, hidden: Array) -> void:
    var capacity := (size + Vector2.ONE * gap) / (Layout.tile_size() + Vector2.ONE * gap)
    var need := _measure(_root, hidden) / capacity
    if need[node.axis] <= 1.: return
    node.axis = 1 - node.axis
    var alternate := _measure(_root, hidden) / capacity
    if maxf(need.x, need.y) <= maxf(alternate.x, alternate.y):
        node.axis = 1 - node.axis


# ids lists all live slots. Hidden slots retain their place in the tree.
# If focus has already moved to a newly launched window, split the previous
# focus. Batch launches continue from the most recently inserted pane.
func layout(room: Rect2, ids: Array, focused: int = -1, gap: float = 10., hidden: Array = []) -> Dictionary:
    var live := {}
    for slot in ids:
        if slot is int and slot >= 0: live[slot] = true
    for slot in hidden:
        if _leaves.has(slot): live[slot] = true
    _prune(live)
    var origin := room.position.ceil()
    room = Rect2(origin, room.end.floor() - origin)
    gap = maxf(0., roundf(gap)) if is_finite(gap) else 0.
    if not room.is_finite() or not room.has_area():
        _frames = {}
        dividers = []
        return _frames
    var anchor := focused if _leaves.has(focused) else _focused
    for slot: int in live:
        if _leaves.has(slot): continue
        _project(room, gap, hidden)
        if _root and not _frames.has(anchor):
            if _frames.has(_focused): anchor = _focused
            elif _frames: anchor = _frames.keys().back()
            else: anchor = _leaves.keys().back()
        _insert(slot, anchor, room, gap, hidden)
        if slot not in hidden: anchor = slot
    _project(room, gap, hidden)
    if _frames.has(focused): _focused = focused
    elif _frames.has(anchor): _focused = anchor
    elif _frames: _focused = _frames.keys().back()
    return _frames


# Count the minimum number of panes side by side on each axis. A split
# adds its children's requirements along the cut and shares the other axis.
func _measure(node: Pane, hidden: Array) -> Vector2:
    if node.slot >= 0:
        node.units = Vector2.ZERO if node.slot in hidden else Vector2.ONE
    else:
        var a := _measure(node.first, hidden)
        var b := _measure(node.second, hidden)
        node.units = a.max(b)
        node.units[node.axis] = a[node.axis] + b[node.axis]
    return node.units


func _project(room: Rect2, gap: float, hidden: Array) -> void:
    _frames = {}
    dividers = []
    if not _root: return
    var count := _measure(_root, hidden)
    if count == Vector2.ZERO: return
    var space := Vector2.ONE * gap
    var minimum := Layout.tile_size()
    var unit := minimum
    for axis in 2:
        # Share a shortage across the entire tree instead of crushing
        # the deepest pair. Even very large gaps leave pixels for panes.
        space[axis] = minf(gap, floorf(room.size[axis] / (4. * count[axis] - 1.)))
        var free := room.size[axis] - (count[axis] - 1.) * space[axis]
        var share := free / count[axis]
        if share < 1.: return
        if share < minimum[axis]:
            # Leave some travel for drag/keyboard controls as the viewport
            # shrinks, reserving about 80% of a fair share for every leaf.
            var slack := minf(minimum[axis] - share, share * .2)
            unit[axis] = maxf(1., floorf(share - slack))
    _place(_root, room, space, unit)


func _place(node: Pane, area: Rect2, gap: Vector2, unit: Vector2) -> void:
    if node.slot >= 0:
        _frames[node.slot] = area
        return
    if node.first.units == Vector2.ZERO:
        _place(node.second, area, gap, unit)
        return
    if node.second.units == Vector2.ZERO:
        _place(node.first, area, gap, unit)
        return
    var axis := node.axis
    var gutter := gap[axis]
    var free := area.size[axis] - gutter
    var stride := unit[axis] + gutter
    var low := node.first.units[axis] * stride - gutter
    var high := free - (node.second.units[axis] * stride - gutter)
    var target := free * node.ratio
    if node.automatic:
        # Share spare pixels down to the deepest pair before giving extra
        # space to a large outer pane. Under pressure all panes share the
        # shortage. A manual drag can still use the full range above.
        var share := (area.size[axis] + gutter) / node.units[axis]
        var reserve := minf(share, Layout.tile_size()[axis] + gutter + DRAG_ROOM)
        target = clampf(target, node.first.units[axis] * reserve - gutter,
            area.size[axis] - node.second.units[axis] * reserve)
    var cut := clampf(roundf(target), low, high)
    var a := area
    var b := area
    var bar := area
    a.size[axis] = cut
    bar.position[axis] = a.end[axis]
    bar.size[axis] = gutter
    b.position[axis] = bar.end[axis]
    b.size[axis] = free - cut
    dividers.append({"id": node.id, "axis": axis, "rect": bar, "area": area,
        "ratio": cut / free, "min": low / free, "max": high / free})
    _place(node.first, a, gap, unit)
    _place(node.second, b, gap, unit)


func _divider(id: int) -> Dictionary:
    if _splits.has(id):
        for bar in dividers:
            if bar.id == id: return bar
    return {}


func drag(id: int, point: Vector2) -> bool:
    var bar := _divider(id)
    if not bar or not point.is_finite(): return false
    var axis: int = bar.axis
    var gap: float = bar.rect.size[axis]
    var free: float = bar.area.size[axis] - gap
    var offset: float = point[axis] - bar.area.position[axis] - gap * .5
    var ratio := clampf(offset / free, bar.min, bar.max)
    var node: Pane = _splits[id]
    # Pressing a constrained divider without moving it should never replace
    # the preferred ratio with the current viewport's temporary limit.
    var previous: float = bar.ratio if node.automatic else clampf(node.ratio, bar.min, bar.max)
    if roundf(free * ratio) == roundf(free * previous):
        return false
    node.ratio = ratio
    node.automatic = false
    return true


func reset(id: int) -> bool:
    if not _divider(id): return false
    var node: Pane = _splits[id]
    if node.automatic: return false
    node.ratio = .5
    node.automatic = true
    return true


func toggle_split(slot: int) -> bool:
    if not _frames.has(slot): return false
    # Dividers are emitted parent first. Search backwards for the closest
    # visible ancestor, skipping any branches collapsed by a minimize.
    for i in range(dividers.size() - 1, -1, -1):
        var bar := dividers[i]
        if bar.area.encloses(_frames[slot]):
            var node: Pane = _splits[bar.id]
            node.axis = 1 - node.axis
            return true
    next_axis = 1 - (next_axis if next_axis in [X, Y] else _long_axis(_frames[slot]))
    return true


# Move the requested edge. On an outside edge, move the opposite divider
# in the same direction. Positive pixels follow direction, negative reverse it.
func resize(slot: int, direction: Vector2, pixels: float) -> bool:
    if not direction.is_finite() or direction == Vector2.ZERO: return false
    var axis := direction.abs().max_axis_index()
    return _resize(slot, axis, pixels, signf(direction[axis]))


# With no explicit edge, grow or shrink the selected window regardless of
# which side of its closest divider it occupies.
func resize_by(slot: int, axis: int, pixels: float) -> bool:
    return _resize(slot, axis, pixels, 0.)


func _resize(slot: int, axis: int, pixels: float, edge: float) -> bool:
    if not _frames.has(slot) or axis not in [X, Y] or not is_finite(pixels) or pixels == 0.:
        return false
    var area: Rect2 = _frames[slot]
    var chosen := {}
    for i in range(dividers.size() - 1, -1, -1):
        var bar := dividers[i]
        if bar.axis != axis or not bar.area.encloses(area): continue
        var side := 1. if bar.rect.position[axis] >= area.end[axis] else -1.
        if not chosen: chosen = bar
        if edge == 0. or side == edge:
            edge = side
            chosen = bar
            break
    if not chosen: return false
    var point: Vector2 = chosen.rect.get_center()
    point[axis] += pixels * edge
    return drag(chosen.id, point)


func swap(a: int, b: int) -> bool:
    if a == b or not _frames.has(a) or not _frames.has(b): return false
    var first: Pane = _leaves[a]
    var second: Pane = _leaves[b]
    first.slot = b
    second.slot = a
    _leaves[a] = second
    _leaves[b] = first
    return true


func swap_direction(slot: int, direction: Vector2) -> bool:
    return swap(slot, neighbor(slot, direction))


func neighbor(slot: int, direction: Vector2) -> int:
    return neighbor_in(_frames, slot, direction)


# Also works on floating frames. Prefer candidates sharing a projected edge,
# then the nearest gap. Break ties by center distance and reading order.
func neighbor_in(frames: Dictionary, slot: int, direction: Vector2) -> int:
    if not frames.has(slot) or not direction.is_finite() or direction == Vector2.ZERO: return -1
    var here: Rect2 = frames[slot]
    if not here.has_area() or not here.is_finite(): return -1
    var axis := direction.abs().max_axis_index()
    var cross := 1 - axis
    var step := signf(direction[axis])
    var best := []
    var found := -1
    for other: int in frames:
        if other == slot: continue
        var there: Rect2 = frames[other]
        if not there.has_area() or not there.is_finite(): continue
        var delta := there.get_center() - here.get_center()
        if delta[axis] * step <= 0.: continue
        var aligned := here.position[cross] < there.end[cross] and there.position[cross] < here.end[cross]
        var gap := there.position[axis] - here.end[axis] if step > 0. else here.position[axis] - there.end[axis]
        var rank := [0 if aligned else 1, maxf(0., gap) if aligned else 0.,
            delta.length_squared(), there.position[cross], other]
        if not best or rank < best:
            best = rank
            found = other
    return found
