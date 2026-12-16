extends SceneTree
## Standalone geometry tests. No player data, monitors or native extension.
const Dwindle = preload("res://desktop/dwindle.gd")
const ROOM := Rect2(11, 15, 1581, 879)
const WIDE := Rect2(10, 20, 1210, 810)
const TINY := Rect2(0, 0, 160, 120)
const X := Vector2.AXIS_X
const Y := Vector2.AXIS_Y
var checks := 0
var failures := 0
var _complete := 0


func _check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        if failures < 20: printerr("FAIL ", label)
        failures += 1


func _initialize() -> void:
    _insertion()
    _structure()
    _dividers()
    _directions()
    _edges()
    _stress()
    _keyboard_resize()
    _check(_complete == 7, "Every suite reached its last assertion")
    print("Dwindle checks ", checks, " failures ", failures)
    quit(1 if failures else 0)


func _insertion() -> void:
    var tree := Dwindle.new()
    _check(tree.layout(ROOM, []).is_empty(), "Empty desk")
    _check(tree.layout(ROOM, [7]) == {7: ROOM}, "One pane fills the desk")
    var pair := tree.layout(ROOM, [7, 2], 2)
    _check(pair[7] == Rect2(11, 15, 786, 879) and pair[2] == Rect2(807, 15, 785, 879),
        "Split the longer physical axis and round the shared boundary once")
    var triple := tree.layout(ROOM, [7, 2, 5], 7)
    _check(triple[2] == pair[2] and triple[7] == Rect2(11, 15, 786, 435)
        and triple[5] == Rect2(11, 460, 786, 434), "New window splits the focused left pane")
    _check(tree.layout(ROOM, [5, 2, 7], 5) == triple,
        "Changing enumeration or focus never reorders existing panes")
    _complete += 1


func _structure() -> void:
    var tree := Dwindle.new()
    var other := Dwindle.new()
    var portrait := Rect2(0, 0, 700, 1240)
    tree.layout(portrait, [1, 4], 4)
    _check(tree.dividers[0].axis == Y, "A tall desk starts with stacked windows")
    tree.clear()
    tree.root_ratio = .6
    tree.layout(ROOM, [7])
    _check(tree.toggle_split(7) and tree.next_axis == Y, "Singleton arms the opposite axis")
    var pair := tree.layout(ROOM, [7, 2], 2)
    _check(tree.next_axis == -1 and pair[7].size == Vector2(1581, 521),
        "The first split consumes the override and uses the saved ratio")
    var root: Dictionary = tree.dividers[0]
    tree.focus(7)
    var three := tree.layout(ROOM, [7, 2, 5], 5)
    var inner: Dictionary = tree.dividers[1]
    _check(inner.axis == X and inner.area == pair[7] and three[2] == pair[2],
        "A newly focused launch splits the previously focused pane on its long axis")
    _check(tree.layout(ROOM, [7, 2, 5], 2, 10., [5]) == pair
        and tree.dividers.size() == 1 and tree.dividers[0].id == root.id,
        "Minimize collapses only the affected branch")
    _check(tree.layout(ROOM, [7, 2, 5], -1, 10., [2, 5]) == {7: ROOM}
        and tree.dividers.is_empty(), "A single visible leaf uses the entire room")
    _check(tree.layout(ROOM, [7, 2, 5], -1, 10., [7, 2, 5]).is_empty()
        and tree.dividers.is_empty(), "All minimized")
    _check(tree.layout(ROOM, [2, 5, 7]) == three and tree.dividers[1].id == inner.id,
        "Restore recovers exact branch positions and stable divider identities")
    _check(tree.toggle_split(7), "Flip the innermost split")
    var flipped := tree.layout(ROOM, [7, 2, 5])
    _check(tree.dividers[1].axis == Y and flipped[2] == three[2]
        and flipped[7].size.x == ROOM.size.x, "Flipping one branch leaves its sibling alone")
    _check(tree.remove(2) and not tree.remove(2), "A slot can be removed once")
    var promoted := tree.layout(ROOM, [7, 5])
    _check(tree.dividers.size() == 1 and tree.dividers[0].id == inner.id
        and promoted[7].size.y == 435 and is_equal_approx(tree.root_ratio, .5),
        "Removing the other subtree promotes the survivor with its own ratio")
    _check(not tree.drag(root.id, Vector2.ZERO), "A stale divider cannot resize its replacement")
    _check(tree.layout(ROOM, [5]) == {5: ROOM}, "Missing slots are pruned on reflow")
    other.layout(ROOM, [7, 2])
    _check(other.dividers[0].axis == X and other.root_ratio == .5,
        "Another desk may reuse the same slot numbers independently")
    _complete += 1


func _dividers() -> void:
    var tree := Dwindle.new()
    tree.root_ratio = .62
    var ids := [0, 1, 2]
    var tiles := tree.layout(WIDE, ids)
    var root: Dictionary = tree.dividers[0]
    var inner: Dictionary = tree.dividers[1]
    _check(tiles[0] == Rect2(10, 20, 744, 810) and root.rect == Rect2(754, 20, 10, 810)
        and inner.rect == Rect2(764, 420, 456, 10), "Each gap spans its own branch")
    _check(tree.drag(inner.id, Vector2(0, 585)), "Drag the horizontal divider by its center")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[1] == Rect2(764, 20, 456, 560) and tiles[2].size.y == 240
        and is_equal_approx(tree.root_ratio, .62), "Nested resize leaves the root unchanged")
    _check(tree.drag(root.id, Vector2(735, 0)), "Drag the vertical divider by its center")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[0].size.x == 720 and tiles[1].size == Vector2(480, 560)
        and is_equal_approx(tree.root_ratio, .6), "Root resize preserves the child ratio")
    var hidden := tree.layout(WIDE, ids, 1, 10., [0])
    _check(hidden[1].size == Vector2(1210, 560) and tree.dividers[0].id == inner.id,
        "Only a visible branch supplies a handle")
    _check(not tree.drag(root.id, Vector2.ZERO) and tree.drag(inner.id, Vector2(0, 225)),
        "A collapsed parent cannot be grabbed")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[0].size.x == 720 and tiles[1].size.y == 200,
        "Resizing during minimize changes the visible branch only")
    _check(tree.reset(inner.id), "Reset the selected divider")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[1].size.y == 400 and tiles[0].size.x == 720, "Reset leaves siblings alone")
    tree.next_axis = X
    ids.append(3)
    tree.layout(WIDE, ids, 0)
    _check(tree.drag(root.id, Vector2(-1000, 0)), "Clamp a drag beyond the left edge")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[0].size.x == 208 and tiles[3].size.x == 208
        and is_equal_approx(tree.dividers[0].min, 426. / 1200.),
        "Parent reserves minimum width for both descendant windows and their gap")
    tree.layout(Rect2(0, 0, 310, 180), ids)
    _check(tree.layout(WIDE, ids) == tiles, "A temporary shortage preserves preferred ratios")
    _check(not tree.drag(root.id, Vector2(INF, NAN)), "Ignore non-finite pointer coordinates")
    tree.root_ratio = NAN
    _check(tree.layout(WIDE, ids)[0].size.x == 295, "Invalid saved ratio uses equal halves")
    _complete += 1


func _directions() -> void:
    var tree := Dwindle.new()
    var ids := [0, 1, 2, 3]
    tree.layout(WIDE, [0, 1, 2])
    var grid := tree.layout(WIDE, ids, 0)
    _check(tree.neighbor(0, Vector2.RIGHT) == 1 and tree.neighbor(0, Vector2.DOWN) == 3
        and tree.neighbor(2, Vector2.LEFT) == 3 and tree.neighbor(2, Vector2.UP) == 1,
        "Cardinal directions use geometry rather than launch order")
    _check(tree.neighbor(0, Vector2.UP) == -1 and not tree.swap_direction(0, Vector2.LEFT),
        "Focus and swaps stop at an outer edge")
    _check(tree.swap_direction(0, Vector2.RIGHT), "Swap east")
    var moved := tree.layout(WIDE, ids)
    _check(moved[1] == grid[0] and moved[0] == grid[1] and moved[2] == grid[2]
        and moved[3] == grid[3], "Swap only the two leaf identities")
    _check(tree.swap(1, 0) and tree.layout(WIDE, ids) == grid, "Title drag swap is reversible")
    _check(tree.resize(0, Vector2.DOWN, 40.), "Resize the nearest divider")
    moved = tree.layout(WIDE, ids)
    _check(moved[0].size.y == 440 and moved[3].size.y == 360 and moved[1] == grid[1],
        "Keyboard resize adjusts the local split in physical pixels")
    _check(tree.resize(0, Vector2.LEFT, 20.), "An outer edge uses the opposite divider")
    moved = tree.layout(WIDE, ids)
    _check(moved[0].size == Vector2(580, 440) and moved[1].size.x == 620,
        "A matching ancestor is found through an orthogonal split")
    var loose := {4: Rect2(0, 0, 100, 100), 6: Rect2(110, 110, 40, 40),
        7: Rect2(180, 40, 120, 100), 9: Rect2(480, 0, 150, 160)}
    _check(tree.neighbor_in(loose, 4, Vector2.RIGHT) == 7,
        "Prefer an aligned floating window to a diagonal one")
    _check(tree.neighbor_in(loose, 4, Vector2.DOWN) == 6,
        "Floating navigation can also reach a diagonal neighbor")
    _check(tree.neighbor_in(loose, 99, Vector2.LEFT) == -1
        and tree.neighbor(1, Vector2.ZERO) == -1 and not tree.swap(1, 1)
        and not tree.resize(5, Vector2.DOWN, 15.), "Invalid operations are harmless")
    _complete += 1


func _edges() -> void:
    var tree := Dwindle.new()
    tree.next_axis = Y
    tree.layout(WIDE, [0], -1, 10., [0])
    tree.layout(WIDE, [0, 1], 1, 10., [0])
    _check(tree.next_axis == Y, "An invisible split cannot consume the user's next axis")
    tree.layout(WIDE, [0, 1, 2], 2, 10., [0])
    _check(tree.next_axis == -1 and tree.dividers[0].axis == Y,
        "The first visible split consumes the override")
    var old: int = tree.dividers[0].id
    tree.clear()
    var pair := tree.layout(WIDE, [0, 1, 1, -1])
    _check(pair.size() == 2 and not tree.drag(old, Vector2.ZERO),
        "Duplicate or invalid slots are ignored and old divider IDs stay invalid")
    tree.next_axis = X
    var row := tree.layout(WIDE, [0, 1, 2], 1)
    _check(tree.resize(1, Vector2.LEFT, 20.), "Move a divider above an inner split on the same axis")
    var changed := tree.layout(WIDE, [0, 1, 2])
    _check(changed[0].size.x == 580 and changed[1].size.x == 305 and changed[2].size.x == 305,
        "The requested left edge wins over the closest right divider")
    _check(tree.resize(1, Vector2.RIGHT, 20.), "Move the innermost boundary")
    changed = tree.layout(WIDE, [0, 1, 2])
    _check(changed[0].size.x == 580 and changed[1].size.x == 325 and changed[2].size.x == 285,
        "Right edge resize changes just the inner panes")
    _check(row[1].size.x == 295, "A later layout never mutates an earlier frame snapshot")
    _check(tree.layout(Rect2(), [0, 1, 2]).is_empty() and tree.dividers.is_empty(),
        "No stale handles when the host has no size")
    _check(tree.layout(WIDE, [0, 1, 2]) == changed, "Zero-sized host preserves the tree")
    tree.remove(1)
    _check(not tree.swap(1, 2), "A removed slot cannot be swapped before the next reflow")
    _complete += 1


func _valid(room: Rect2, visible: Array, frames: Dictionary, bars: Array) -> bool:
    var origin := room.position.ceil()
    var bounds := Rect2(origin, room.end.floor() - origin)
    if frames.size() != visible.size() or bars.size() != maxi(0, visible.size() - 1): return false
    var regions := []
    for slot: int in visible:
        if not frames.has(slot) or not frames[slot].has_area(): return false
        regions.append(frames[slot])
    var seen := {}
    for bar: Dictionary in bars:
        if seen.has(bar.id) or bar.axis not in [X, Y]: return false
        if not (0. < bar.min and bar.min <= bar.ratio and bar.ratio <= bar.max and bar.max < 1.): return false
        if not bar.area.encloses(bar.rect) or bar.area.size[1 - bar.axis] != bar.rect.size[1 - bar.axis]: return false
        seen[bar.id] = true
        if bar.rect.has_area(): regions.append(bar.rect)
    var covered := 0.
    for i in regions.size():
        var area: Rect2 = regions[i]
        if not bounds.encloses(area) or area.position.round() != area.position or area.size.round() != area.size:
            return false
        for j in i:
            if area.intersects(regions[j]): return false
        covered += area.get_area()
    return covered == (bounds.get_area() if visible else 0.)


func _stress() -> void:
    var tree := Dwindle.new()
    var ids: Array[int] = []
    var ten := tree.layout(Rect2(0, 0, 1580, 880), range(10), 9, 12.)
    var readable := ten.size() == 10
    for tile: Rect2 in ten.values():
        readable = readable and tile.size.x >= 208 and tile.size.y >= 134
    _check(readable, "An automatic split uses the other axis when this avoids shrinking controls")
    for axis in [X, Y]:
        tree.clear()
        ids.clear()
        for i in 10:
            ids.append(i)
            tree.next_axis = axis
            tree.layout(TINY, ids, i, 12.)
        var narrow := tree.layout(TINY, ids, 9, 10000.)
        _check(_valid(TINY, ids, narrow, tree.dividers), "Deep splits in a tiny viewport, axis %d" % axis)
    var rng := RandomNumberGenerator.new()
    rng.seed = 46056
    for i in 600:
        var area := Rect2(rng.randf_range(-400., 400.), rng.randf_range(-500., 500.),
            rng.randf_range(160., 3800.), rng.randf_range(120., 2160.))
        var gap := rng.randf_range(-4., 25.)
        var hidden: Array[int] = []
        var visible: Array[int] = []
        ids.clear()
        for slot in 10:
            if rng.randi_range(0, 4) == 0: continue
            ids.append(slot)
            if rng.randi_range(0, 3) == 0: hidden.append(slot)
            else: visible.append(slot)
        tree.next_axis = rng.randi_range(-1, 1)
        var active := -1 if not visible else visible[rng.randi_range(0, visible.size() - 1)]
        var frames := tree.layout(area, ids, active, gap, hidden)
        _check(_valid(area, visible, frames, tree.dividers), "Pixel coverage at sample %d" % i)
        if not tree.dividers: continue
        var bar: Dictionary = tree.dividers[rng.randi_range(0, tree.dividers.size() - 1)]
        match i % 4:
            0: tree.drag(bar.id, area.end + area.size)
            1: tree.drag(bar.id, area.position - area.size)
            2: tree.toggle_split(active)
            3: tree.swap_direction(active, Vector2.RIGHT)
        frames = tree.layout(area, ids, active, gap, hidden)
        _check(_valid(area, visible, frames, tree.dividers), "After mutation at sample %d" % i)
    _complete += 1


func _keyboard_resize() -> void:
    var tree := Dwindle.new()
    var ids := [1, 4, 8]
    var tiles := tree.layout(WIDE, ids)
    _check(tree.resize_by(4, X, 45.), "Grow a right pane by moving its left edge")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[4].size.x == 645 and tiles[1].size.x == 555, "Plus always expands the selected width")
    _check(tree.resize_by(1, X, 45.), "Grow a left pane by moving its right edge")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[1].size.x == 600 and tiles[4].size.x == 600, "Growth is independent of side")
    _check(tree.resize_by(8, Y, 35.), "Grow a bottom pane by moving its top edge")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[8].size.y == 435 and tiles[4].size.y == 365, "Plus increases selected height")
    _check(tree.resize_by(4, Y, -20.), "Shrink a top pane")
    tiles = tree.layout(WIDE, ids)
    _check(tiles[4].size.y == 345 and tiles[8].size.y == 455, "Minus decreases selected height")
    _check(tree.resize_by(8, Y, -55.) and tree.layout(WIDE, ids)[8].size.y == 400,
        "Minus shrinks a bottom pane too")
    _check(not tree.resize_by(1, Y, 20.) and not tree.resize_by(4, -1, 20.)
        and not tree.resize_by(1, X, 0.), "No resize without a suitable divider and a delta")
    tree.clear()
    ids.clear()
    var small := Rect2(0, 0, 980, 540)
    for i in 10:
        ids.append(i)
        tree.next_axis = X
        tiles = tree.layout(small, ids, i, 12.)
    var before: float = tiles[9].size.x
    _check(tree.resize_by(9, X, 5.) and tree.layout(small, ids, 9, 12.)[9].size.x == before + 5.,
        "Deep splits still resize when ten full minimum widths cannot fit")
    tree.clear()
    var close_fit := Rect2(0, 0, 2250, 600)
    ids.clear()
    for i in 10:
        ids.append(i)
        tree.next_axis = X
        tiles = tree.layout(close_fit, ids, i, 12.)
    before = tiles[9].size.x
    _check(tree.resize_by(9, X, 5.) and tree.layout(close_fit, ids, 9, 12.)[9].size.x == before + 5.,
        "A close fit shares spare pixels down to the deepest automatic split")
    var inner: int = tree.dividers.back().id
    _check(tree.drag(inner, Vector2.ZERO) and tree.layout(close_fit, ids, 9, 12.)[8].size.x == 208,
        "Manual resizing can spend the spare pixels up to the nominal minimum")
    _check(tree.reset(inner) and tree.layout(close_fit, ids, 9, 12.)[9].size.x == before,
        "Reset recovers the automatic share")
    _complete += 1
