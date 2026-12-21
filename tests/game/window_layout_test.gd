extends SceneTree
## Standalone headless geometry checks. No game state or live applications.
const Layout = preload("res://desktop/window_layout.gd")
const ROOM := Rect2(11, 15, 1581, 879)
var checks := 0
var failures := 0


func _check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        printerr("FAIL ", label)
        failures += 1


func _initialize() -> void:
    var ids: Array[int] = [7, 2, 5]
    _check(Layout.tiles(ROOM, []).is_empty(), "Empty desktop")
    _check(Layout.tiles(Rect2(), ids).is_empty(), "No visible area")
    _check(Layout.tiles(ROOM, [7]) == {7: ROOM}, "One app fills the workspace")
    var pair := Layout.tiles(ROOM, [7, 2])
    _check(pair[7] == Rect2(11, 15, 786, 879) and pair[2] == Rect2(807, 15, 785, 879),
        "Odd pixels divide exactly with a ten-pixel gutter")
    var triple := Layout.tiles(ROOM, ids)
    _check(triple[7] == pair[7] and triple[2] == Rect2(807, 15, 785, 435)
        and triple[5] == Rect2(807, 460, 785, 434), "Third app splits the second pane")
    var portrait := Rect2(0, 0, 900, 1230)
    _check(Layout.split_axis(portrait, 3) == Vector2.AXIS_Y
        and Layout.tiles(portrait, ids)[7] == Rect2(0, 0, 900, 610), "Portrait stacks vertically")
    var ultra := Rect2(0, 0, 3821, 1490)
    var columns := Layout.tiles(ultra, ids)
    _check(Layout.split_axis(ultra, 3) == -1 and columns[2] == Rect2(1277, 0, 1267, 1490),
        "Three equal columns on ultrawide")
    var tall := Rect2(24, 45, 975, 1751)
    var stack := Layout.tiles(tall, ids)
    _check(Layout.split_axis(tall, 3) == -1 and stack[2] == Rect2(24, 632, 975, 577),
        "Three stacked apps on a tall portrait display")
    _check(Layout.tiles(ROOM, ids, 10., NAN) == triple, "Invalid saved split uses equal halves")
    _check(Layout.split_axis(ROOM, 1) == -1 and Layout.split_axis(ROOM, 4) == -1,
        "No handle on a single app or a balanced grid")
    _grid_checks()
    _split_checks()
    _snap_checks()
    _stress()
    print("Window layout checks ", checks, " failures ", failures)
    quit(1 if failures else 0)


func _grid_checks() -> void:
    var ids: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
    for room in [Rect2(0, 0, 980, 540), ROOM, Rect2(0, 0, 3820, 1480), Rect2(0, 0, 1040, 1820)]:
        for count in range(4, 11):
            var panes := Layout.tiles(room, ids.slice(0, count), 10.)
            var readable := true
            for tile: Rect2 in panes.values():
                readable = readable and tile.size.x >= 208 and tile.size.y >= 134
            _check(readable, "Enough room for the controls on a %d-pane desktop" % count)
    _check(Layout.tiles(ROOM, ids, -30.) == Layout.tiles(ROOM, ids, 0.),
        "Negative spacing never overlaps adjacent windows")
    var panes := Layout.tiles(Rect2(0, 0, 1500, 770), ids.slice(0, 9))
    _check(panes[3].position.x == 0. and panes[3].position.y > 0.,
        "Keep a regular three-by-three grid near a widescreen aspect ratio")


func _split_checks() -> void:
    for room in [ROOM, Rect2(-30, 25, 815, 1066)]:
        for count in [2, 3]:
            var axis := Layout.split_axis(room, count)
            var ids: Array[int] = [7, 2, 5]
            ids.resize(count)
            var at: Vector2 = room.position + room.size * .68
            var ratio := Layout.split_ratio(room, count, at, 13.)
            var panes := Layout.tiles(room, ids, 13., ratio)
            _check(absf(panes[7].end[axis] + 6.5 - at[axis]) <= .51,
                "Divider follows the pointer")
            _check(panes[2].position[axis] - panes[7].end[axis] == 13., "Divider width stays fixed")
            for outside in [-100., 100.]:
                panes = Layout.tiles(room, ids, 13., outside)
                _check(panes[7].size[axis] >= 120 and panes[2].size[axis] >= 120,
                    "Drag past an edge leaves both panes reachable")


func _snap_checks() -> void:
    for x in [0, 1]:
        var at_x := ROOM.position.x if x == 0 else ROOM.end.x
        var half: Rect2 = Layout.tiles(ROOM, [0, 1])[x]
        _check(Layout.snap(ROOM, Vector2(at_x, ROOM.get_center().y)) == half,
            "Left and right snap zones match the tiled layout")
        for y in [0, 1]:
            var at_y := ROOM.position.y if y == 0 else ROOM.end.y
            var quarter: Rect2 = Layout.tiles(ROOM, [0, 1, 2, 3])[2 * y + x]
            _check(Layout.snap(ROOM, Vector2(at_x, at_y)) == quarter, "Corner takes priority")
    _check(Layout.snap(ROOM, Vector2(700, 5)) == ROOM, "Maximize from the top margin")
    _check(Layout.snap(ROOM, Vector2(700, 890)) == Rect2(11, 460, 1581, 434),
        "Lower edge fills the lower half")
    for p in [ROOM.get_center(), Vector2(-80, 30), Vector2(1170, 944), Vector2(36, 75)]:
        _check(Layout.snap(ROOM, p) == Rect2(), "No preview outside the edge zone")
    _check(Layout.snap(ROOM, Vector2(23, 45), 15., 8.) == Layout.tiles(ROOM, [0, 1], 8.)[0],
        "Custom edge threshold and gap")
    _check(Layout.snap(Rect2(), Vector2.ZERO) == Rect2(), "No snap into an empty workspace")


func _stress() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 38624
    var ids: Array[int] = [1, 9, 7, 0, 4, 8, 3, 2, 6, 5]
    for i in 2000:
        var room := Rect2(rng.randf_range(-2400., 180.), rng.randf_range(-1200., 175.),
            rng.randf_range(750., 4800.), rng.randf_range(520., 2380.))
        var first := room.position.ceil()
        var last := room.end.floor()
        var order := ids.slice(0, 1 + i % 10)
        var gap := rng.randi_range(0, 19)
        var result := Layout.tiles(room, order, gap, rng.randf_range(-.1, 1.1))
        var valid := result.keys() == order
        var covered: Rect2 = result[order[0]]
        var area := 0.
        for id in order:
            var tile: Rect2 = result[id]
            valid = valid and tile.has_area() and room.encloses(tile)
            valid = valid and tile.position.round() == tile.position and tile.size.round() == tile.size
            for other in order:
                if other == id: break
                valid = valid and not tile.grow(gap).intersects(result[other])
            area += tile.get_area()
            covered = covered.merge(tile)
        valid = valid and covered == Rect2(first, last - first)
        if gap == 0: valid = valid and area == covered.get_area()
        _check(valid, "Pane coverage and separation at sample %d" % i)
