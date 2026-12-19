extends RefCounted
## Work in physical pixels so the live surface, preview and hit test agree.
## The caller removes the shelf and outer margins from the available room.
const Config = preload("res://config/game_config.gd")
const X := Vector2.AXIS_X
const Y := Vector2.AXIS_Y
const MIN_FRAME := Vector2(208, 134)


static func margin() -> float:
    return Config.number("desktop.layout", "margin_px", 10., 0., 64.)


static func tile_size() -> Vector2:
    return Config.vector2("desktop.layout", "preferred_tile_size_px", MIN_FRAME).clamp(Vector2(160, 96), Vector2(640, 480))


static func _pixels(room: Rect2) -> Rect2:
    var first := room.position.ceil()
    return Rect2(first, room.end.floor() - first)


# Index of the draggable primary divider, or -1 for an even grid.
static func split_axis(room: Rect2, count: int) -> int:
    room = _pixels(room)
    if not room.has_area() or count not in [2, 3]:
        return -1
    var aspect := room.size.x / room.size.y
    if count == 3 and (aspect >= 2.2 or aspect <= .64):
        return -1
    return X if aspect >= 1. else Y


# A large gap must never consume the last pixels of a tiny pane.
static func _gap(length: float, count: int, gap: float) -> float:
    return clampf(roundf(gap), 0., floorf(length / (count * 2 - 1)))


static func _weight(axis: int, space: float, ratio: float) -> float:
    var low := clampf(tile_size()[axis] / maxf(1., space), .2, .5)
    return clampf(ratio, low, 1. - low) if is_finite(ratio) else .5


# The pointer tracks the center of the gutter. The stored fraction measures
# only client frames and remains portable across window and monitor sizes.
static func split_ratio(room: Rect2, count: int, point: Vector2, gap: float = 10.) -> float:
    var axis := split_axis(room, count)
    if axis < 0: return .5
    room = _pixels(room)
    gap = _gap(room.size[axis], 2, gap)
    var space := maxf(room.size[axis] - gap, 1.)
    return _weight(axis, space, (point[axis] - room.position[axis] - gap * .5) / space)


# Round boundaries rather than widths to spend every remaining pixel once.
static func _part(room: Rect2, axis: int, index: int, count: int, gap: float, ratio := .5) -> Rect2:
    gap = _gap(room.size[axis], count, gap)
    var free := room.size[axis] - (count - 1) * gap
    var start := roundf(free * index / count)
    var end := roundf(free * (index + 1) / count)
    if count == 2:
        var split := roundf(free * _weight(axis, free, ratio))
        if index == 0: end = split
        else: start = split
    room.position[axis] += start + index * gap
    room.size[axis] = end - start
    return room


static func tiles(room: Rect2, ids: Array[int], gap: float = 10., ratio: float = .5) -> Dictionary:
    room = _pixels(room)
    var count := ids.size()
    if not room.has_area() or count == 0: return {}
    if count == 1: return {ids[0]: room}
    var result := {}
    var axis := split_axis(room, count)
    if axis >= 0:
        result[ids[0]] = _part(room, axis, 0, 2, gap, ratio)
        var rest := _part(room, axis, 1, 2, gap, ratio)
        for i in range(1, count):
            result[ids[i]] = _part(rest, 1 - axis, i - 1, count - 1, gap)
        return result

    # A wide work surface can fit three apps abreast. For larger groups
    # target a landscape frame, keeping space for the title and controls.
    gap = maxf(0., roundf(gap))
    var ideal := sqrt(1.3 * count * room.size.y / room.size.x)
    var minimum := tile_size()
    var max_rows := clampi(floori((room.size.y + gap) / (minimum.y + gap)), 1, count)
    var max_cols := maxi(1, floori((room.size.x + gap) / (minimum.x + gap)))
    var min_rows := mini(max_rows, ceili(float(count) / max_cols))
    # Prefer a complete grid when two arrangements fit almost equally well.
    var rows := min_rows
    var best := INF
    for n in range(min_rows, max_rows + 1):
        var cost := absf(ideal - n) + (.16 if count % n else 0.)
        if cost < best:
            rows = n
            best = cost
    if count == 3: rows = 1 if room.size.x > room.size.y else 3
    var slot := 0
    for y in rows:
        var band := _part(room, Y, y, rows, gap)
        var cols := ceili(float(count - slot) / (rows - y))
        for x in cols:
            result[ids[slot]] = _part(band, X, x, cols, gap)
            slot += 1
    return result


# Include the narrow outer game margin so a fast drag to the viewport edge
# still snaps. Corners outrank the top edge's maximize gesture.
static func snap(room: Rect2, point: Vector2, distance: float = 24., gap: float = 10.) -> Rect2:
    room = _pixels(room)
    if not room.has_area() or distance < 0.: return Rect2()
    var delta := (point - room.position).abs().min((point - room.end).abs())
    if not room.grow(distance).encloses(Rect2(point, Vector2.ZERO)): return Rect2()
    var side := 0 if point.x < room.get_center().x else 1
    var edge := 0 if point.y < room.get_center().y else 1
    if delta.x <= distance:
        var half := _part(room, X, side, 2, gap)
        return _part(half, Y, edge, 2, gap) if delta.y <= distance else half
    if delta.y <= distance:
        return room if edge == 0 else _part(room, Y, 1, 2, gap)
    return Rect2()
