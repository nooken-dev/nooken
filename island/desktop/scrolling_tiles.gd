extends RefCounted
## One horizontal strip per workspace. Frames use work-area pixels before
## applying the viewport offset. A column keeps its width as windows open.
const Layout = preload("res://desktop/window_layout.gd")

var columns: Array[Dictionary] = []
var frames := {}
var offset := 0.
var _room := Rect2()
var _gap := 0.
var _end := 0.
var _focused := -1
var _heights := {}


func layout(room: Rect2, ids: Array[int], shown: Array[int], focused: int, gap: float) -> Dictionary:
    var anchor: Rect2 = frames.get(_focused,Rect2())
    _sync(ids)
    _room = Layout._pixels(room)
    _gap = roundf(gap)
    frames = {}
    _end = _room.position.x
    for column in columns:
        var rows: Array = column.ids.filter(func(id): return id in shown)
        if rows.is_empty(): continue
        var width := fit_width(column.width * _width_base())
        _layout_column(rows,Rect2(Vector2(_end,_room.position.y),Vector2(width,_room.size.y)))
        _end += width + _gap
    _end -= _gap
    # Keep the previous column at the same screen position when a column
    # before it changes. Then scroll only as far as the new focus requires.
    if anchor.has_area() and frames.has(_focused):
        offset += frames[_focused].position.x - anchor.position.x
    offset = clamp_offset(offset)
    if frames.has(focused):
        offset = reveal(focused)
        _focused = focused
    return frames


func _sync(ids: Array[int]) -> void:
    for column in columns.duplicate():
        for id: int in column.ids.duplicate():
            if id not in ids: remove(id)
    var after := _column(_focused)
    if after < 0: after = columns.size() - 1
    for id in ids:
        if _column(id) >= 0: continue
        after += 1
        columns.insert(after,{"ids":[id],"width":.5})


func _layout_column(rows: Array, area: Rect2) -> void:
    var gap := Layout._gap(area.size.y,rows.size(),_gap)
    var free := area.size.y - (rows.size() - 1) * gap
    var minimum := _min_height(free,rows.size())
    var flex := free - rows.size() * minimum
    var total := 0.
    for id: int in rows: total += _heights.get(id,1.)
    var at := 0.
    var weight := 0.
    for i in rows.size():
        var id: int = rows[i]
        weight += _heights.get(id,1.)
        var next := roundf((i + 1) * minimum + flex * weight / total)
        frames[id] = Rect2(area.position + Vector2(0.,at + i * gap),
            Vector2(area.size.x,next - at))
        at = next


func _min_height(free: float, count: int) -> float:
    return minf(Layout.tile_size().y,floorf(free / count * .5))


func _width_base() -> float:
    return maxf(1.,_room.size.x - _gap)


func fit_width(width: float) -> float:
    return clampf(roundf(width),minf(Layout.tile_size().x,_room.size.x),_room.size.x)


func clamp_offset(value: float) -> float:
    return clampf(value,0.,maxf(0.,_end - _room.end.x))


func reveal(id: int) -> float:
    var frame: Rect2 = frames[id]
    return clamp_offset(clampf(offset,frame.end.x - _room.end.x,frame.position.x - _room.position.x))


func nearest_visible(id: int, candidates: Array[int] = []) -> int:
    # Prefer a fully visible column, then the one that needs least scrolling.
    var origin: Rect2 = frames.get(id,_room)
    var best := Vector2(INF,INF)
    var closest := -1
    for other: int in frames:
        if candidates and other not in candidates: continue
        var frame: Rect2 = frames[other]
        var distance := Vector2(absf(reveal(other) - offset),origin.get_center().distance_squared_to(frame.get_center()))
        if distance.x < best.x or (distance.x == best.x and distance.y < best.y):
            best = distance
            closest = other
    return closest


func _column(id: int) -> int:
    for i in columns.size():
        if id in columns[i].ids: return i
    return -1


func remove(id: int) -> void:
    var index := _column(id)
    if index < 0: return
    columns[index].ids.erase(id)
    if columns[index].ids.is_empty(): columns.remove_at(index)
    _heights.erase(id)


func neighbor(id: int, step: Vector2) -> int:
    var index := _column(id)
    if index < 0 or not frames.has(id): return -1
    if step.x == 0.:
        var rows: Array = columns[index].ids.filter(func(other): return frames.has(other))
        var at := rows.find(id) + signi(int(step.y))
        return rows[at] if at >= 0 and at < rows.size() else -1
    var source_y: float = frames[id].get_center().y
    var direction := signi(int(step.x))
    for i in range(index + direction,columns.size() if direction > 0 else -1,direction):
        var closest := -1
        var distance := INF
        for other: int in columns[i].ids:
            if not frames.has(other): continue
            var frame: Rect2 = frames[other]
            var delta := absf(source_y - frame.get_center().y)
            if delta < distance:
                distance = delta
                closest = other
        if closest >= 0: return closest
    return -1


func move_column(id: int, other: int) -> void:
    var first := _column(id)
    var second := _column(other)
    var column := columns[first]
    columns[first] = columns[second]
    columns[second] = column


func swap(id: int, other: int) -> void:
    var first: Array = columns[_column(id)].ids
    var second: Array = columns[_column(other)].ids
    var a := first.find(id)
    var b := second.find(other)
    first[a] = other
    second[b] = id


func toggle_stack(id: int) -> bool:
    if not frames.has(id): return false
    var index := _column(id)
    var column := columns[index]
    if column.ids.size() > 1:
        column.ids.erase(id)
        columns.insert(index + 1,{"ids":[id],"width":column.width})
    else:
        var other := neighbor(id,Vector2.LEFT)
        if other < 0: other = neighbor(id,Vector2.RIGHT)
        if other < 0: return false
        columns[_column(other)].ids.append(id)
        columns.remove_at(index)
    _heights.erase(id)
    return true


func resize(id: int, axis: int, amount: float) -> bool:
    if not frames.has(id): return false
    var column := columns[_column(id)]
    var frame: Rect2 = frames[id]
    if axis == Vector2.AXIS_X:
        column.width = fit_width(frame.size.x + amount) / _width_base()
        return true
    var rows: Array = column.ids.filter(func(other): return frames.has(other))
    if rows.size() < 2: return false
    var gap := Layout._gap(_room.size.y,rows.size(),_gap)
    var free := _room.size.y - gap * (rows.size() - 1)
    var minimum := _min_height(free,rows.size())
    var flex := free - rows.size() * minimum
    if flex <= 2.: return false
    var other_weight := 0.
    for other: int in rows:
        if other != id: other_weight += _heights.get(other,1.)
    var height := clampf(frame.size.y + amount - minimum,1.,flex - 1.)
    _heights[id] = other_weight * height / (flex - height)
    return true
