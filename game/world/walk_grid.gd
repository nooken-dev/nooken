extends RefCounted
## A walking grid built from the same things that stop feet: a place's walk map
## (Stage.walkable) and placed pieces (the native can_stand test). Footpath plans
## with it where the native planner can't see the walls, that is in a place with a
## walk map, and anywhere to find the nearest spot a click can be reached from.
## The walk map is read once per place on a worker thread. Placed pieces are
## re-tested only where they were and where they are now after a Builder change.

const Config := preload("res://config/game_config.gd")

var area := ""
## True once the grid can answer plan(). A place's map may still be loading.
var ready := false

var _stage
var _db
var _map: Image
var _half := Vector2.ZERO
var _radius := .366
var _clearance := .08
var _pitch := Vector2.ONE * .25
var _origin := Vector2.ZERO
var _region := Rect2i()
var _base := PackedByteArray()
var _open := PackedByteArray()
var _astar := AStarGrid2D.new()
var _pieces := {}
var _revision := -1
var _task := -1
var _loaded := PackedByteArray()
var _loaded_region := Rect2i()


## The walk map of a plugin place, or null where walking has none (the island and rooms).
static func walk_map(db, where: String) -> Image:
    if db.outdoors(where): return null
    var place: Variant = db.location_areas.get(where, {}).get("provider")
    if not place or not place.has_method("walk_map_image"): return null
    return place.walk_map_image()


## Start building the grid for a place with a walk map. Cheap when nothing changed.
func prepare(stage, where: String) -> void:
    var map := walk_map(stage.db, where)
    if where == area and map == _map and (ready or _task >= 0 or not map): return
    _reset()
    _stage = stage
    _db = stage.db
    area = where
    _map = map
    if not map: return
    var place: Variant = _db.location_areas[where].provider
    _half = place.walk_half()
    _radius = stage.RADIUS
    _clearance = Config.number("world.walking_guide", "grid_clearance_metres", .08, 0., .5)
    _pitch = _half * 2. / Vector2(map.get_width(), map.get_height())
    _origin = -_half + _pitch * .5
    var bytes := map.get_data()
    var size := Vector2i(map.get_width(), map.get_height())
    var reach := Vector2(_radius + _clearance, _radius + _clearance) / _pitch
    _task = WorkerThreadPool.add_task(_read_map.bind(bytes, size, reach), false, "Walk map grid")


## Build a grid around `from` and `to` from the native collision test. Used where the
## area has no walk map, to find where a click that can't be reached can be approached.
func prepare_window(stage, where: String, from: Vector2, to: Vector2) -> void:
    _reset()
    _stage = stage
    _db = stage.db
    area = where
    _radius = stage.RADIUS
    _clearance = Config.number("world.walking_guide", "grid_clearance_metres", .08, 0., .5)
    var cell := Config.number("world.walking_guide", "grid_cell_metres", .25, .1, 1.)
    var margin := Config.number("world.walking_guide", "search_margin_metres", 10., 2., 40.)
    _pitch = Vector2.ONE * cell
    var low := from.min(to) - Vector2.ONE * margin
    var high := from.max(to) + Vector2.ONE * margin
    var limits: Vector2 = Vector2(44., 44.) if _db.outdoors(where) else _db.dimensions(where)
    low = low.max(-limits)
    high = high.min(limits)
    _origin = low
    _region = Rect2i(Vector2i.ZERO, Vector2i(((high - low) / cell).ceil()) + Vector2i.ONE)
    _base.resize(_region.size.x * _region.size.y)
    _base.fill(0)
    for y in _region.size.y:
        for x in _region.size.x:
            var at := _world(Vector2i(x, y))
            if _walkable(at) and _db.native.can_stand(where, at, _radius + _clearance):
                _base[y * _region.size.x + x] = 1
    _open = _base.duplicate()
    _setup_astar()
    _revision = _db.revision
    ready = true


func _walkable(at: Vector2) -> bool:
    if _stage.has_method("walkable"): return _stage.walkable(area, at)
    return not _db.outdoors(area) or _stage.bay.can_walk(at)


func _reset() -> void:
    if _task >= 0:
        WorkerThreadPool.wait_for_task_completion(_task)
        _task = -1
    ready = false
    area = ""
    _map = null
    _pieces.clear()
    _revision = -1
    _base = PackedByteArray()
    _open = PackedByteArray()


# On a worker thread: which map pixels have open floor at the pixel and one body
# radius (plus clearance) to each side, exactly as Stage.walkable samples it.
func _read_map(bytes: PackedByteArray, size: Vector2i, reach: Vector2) -> void:
    var right := floori(.5 + reach.x)
    var left := floori(.5 - reach.x)
    var down := floori(.5 + reach.y)
    var up := floori(.5 - reach.y)
    var open := PackedByteArray()
    open.resize(size.x * size.y)
    var low := size
    var high := Vector2i(-1, -1)
    for y in range(maxi(0, -up), mini(size.y, size.y - down)):
        var row := y * size.x
        var above := (y + up) * size.x
        var below := (y + down) * size.x
        for x in range(maxi(0, -left), mini(size.x, size.x - right)):
            if bytes[row + x] < 128 or bytes[row + x + left] < 128 or bytes[row + x + right] < 128 \
                    or bytes[above + x] < 128 or bytes[below + x] < 128:
                continue
            open[row + x] = 1
            low = low.min(Vector2i(x, y))
            high = high.max(Vector2i(x, y))
    # Crop to the open floor, keeping a closed border so every neighbour exists.
    var region := Rect2i(low - Vector2i.ONE, high - low + Vector2i(3, 3)) if high.x >= 0 else Rect2i()
    var cropped := PackedByteArray()
    cropped.resize(region.size.x * region.size.y)
    for y in range(1, region.size.y - 1):
        var source := (region.position.y + y) * size.x + region.position.x
        for x in range(1, region.size.x - 1):
            cropped[y * region.size.x + x] = open[source + x]
    _loaded = cropped
    _loaded_region = region


## Finish a pending build and bring placed pieces up to date. False while still loading.
func sync() -> bool:
    if not _map and not ready: return false
    if _task >= 0:
        if not WorkerThreadPool.is_task_completed(_task): return false
        WorkerThreadPool.wait_for_task_completion(_task)
        _task = -1
        _origin += Vector2(_loaded_region.position) * _pitch
        _region = Rect2i(Vector2i.ZERO, _loaded_region.size)
        _base = _loaded
        _loaded = PackedByteArray()
        _open = _base.duplicate()
        _setup_astar()
        ready = true
    if _map and _revision != _db.revision:
        _revision = _db.revision
        _update_pieces()
    return ready


func _setup_astar() -> void:
    _astar = AStarGrid2D.new()
    _astar.region = _region
    _astar.cell_size = Vector2.ONE
    _astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
    _astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
    _astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
    _astar.update()
    var width := _region.size.x
    for y in _region.size.y:
        var start := -1
        for x in width + 1:
            var closed := x < width and _open[y * width + x] == 0
            if closed and start < 0:
                start = x
            elif not closed and start >= 0:
                _astar.fill_solid_region(Rect2i(start, y, x - start, 1), true)
                start = -1


# Re-test the cells under pieces that were added, moved or removed since the last look.
func _update_pieces() -> void:
    var now := {}
    for id: String in _db.objects:
        var o: Dictionary = _db.objects[id]
        if o.get("area", "") != area or o.get("holder", "") or o.get("on", ""): continue
        now[id] = [str(o), _footprint(id, o)]
    var dirty: Array[Rect2i] = []
    for id: String in _pieces:
        if not now.has(id) or now[id][0] != _pieces[id][0]: dirty.append(_pieces[id][1])
    for id: String in now:
        if not _pieces.has(id) or now[id][0] != _pieces[id][0]: dirty.append(now[id][1])
    _pieces = now
    for rect: Rect2i in dirty:
        rect = rect.intersection(_region)
        for y in range(rect.position.y, rect.end.y):
            for x in range(rect.position.x, rect.end.x):
                var i := y * _region.size.x + x
                var open: bool = _base[i] == 1 and _db.native.can_stand(area, _world(Vector2i(x, y)), _radius + _clearance)
                if open != (_open[i] == 1):
                    _open[i] = 1 if open else 0
                    _astar.set_point_solid(Vector2i(x, y), not open)


# The cells a piece may block: its drawn bounds, or a generous square before it is drawn.
func _footprint(id: String, o: Dictionary) -> Rect2i:
    var low := Vector2(float(o.get("x", 0.)), float(o.get("z", 0.)))
    var high := low
    var box: Dictionary = _stage.boxes.get(id, {}) if _stage else {}
    if box.has("box") and box.has("inv"):
        var frame: Transform3D = box.inv.affine_inverse()
        var aabb: AABB = box.box
        for i in 8:
            var corner: Vector3 = frame * aabb.get_endpoint(i)
            low = low.min(Vector2(corner.x, corner.z))
            high = high.max(Vector2(corner.x, corner.z))
    else:
        low -= Vector2.ONE * 3.
        high += Vector2.ONE * 3.
    var grow := Vector2.ONE * (_radius + _clearance + 1.) + _pitch
    var a := Vector2i(((low - grow - _origin) / _pitch).floor())
    var b := Vector2i(((high + grow - _origin) / _pitch).ceil())
    return Rect2i(a, b - a + Vector2i.ONE)


func _world(cell: Vector2i) -> Vector2:
    return _origin + Vector2(cell) * _pitch


func _cell(at: Vector2) -> Vector2i:
    return Vector2i(((at - _origin) / _pitch).round())


func is_open_at(at: Vector2) -> bool:
    var c := _cell(at)
    return _region.has_point(c) and _open[c.y * _region.size.x + c.x] == 1


# The open cell nearest to `cell`, searching outward ring by ring. INF-like (-1,-1) if none.
func _nearest_open(cell: Vector2i, rings := 24) -> Vector2i:
    var best := Vector2i(-1, -1)
    var distance := INF
    for r in rings + 1:
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if maxi(absi(dx), absi(dy)) != r: continue
                var c := cell + Vector2i(dx, dy)
                if not _region.has_point(c) or _open[c.y * _region.size.x + c.x] == 0: continue
                var d := Vector2(dx, dy).length_squared()
                if d < distance:
                    distance = d
                    best = c
        if best.x >= 0: return best
    return best


## Plan from `from` toward `to`. Returns {"points": corners after `from`, "reached": bool}.
## When `to` can't be reached the route ends at the nearest spot that can.
## No points means `from` itself is boxed in or the grid isn't ready.
func plan(from: Vector2, to: Vector2) -> Dictionary:
    var none := {"points": PackedVector2Array(), "reached": false}
    if not sync(): return none
    var start := _nearest_open(_cell(from), 6)
    if start.x < 0: return none
    var goal := _cell(to)
    var reached := _region.has_point(goal) and _open[goal.y * _region.size.x + goal.x] == 1
    if not reached:
        goal = _nearest_open(goal if _region.has_point(goal) else goal.clamp(_region.position, _region.end - Vector2i.ONE), 48)
        if goal.x < 0: goal = start
    var ids: Array[Vector2i] = _astar.get_id_path(start, goal, true)
    if ids.is_empty(): return none
    reached = reached and ids[-1] == _cell(to)
    var raw := PackedVector2Array([from])
    for c in ids: raw.append(_world(c))
    if reached: raw.append(to)
    var points := _round(_pull(raw))
    points.remove_at(0)
    if points.is_empty(): points.append(raw[-1])
    return {"points": points, "reached": reached}


# String-pull the grid steps into a few straight legs: from each corner keep the
# farthest step still in plain view, so the walk has no staircase zig-zag.
func _pull(raw: PackedVector2Array) -> PackedVector2Array:
    var out := PackedVector2Array([raw[0]])
    var i := 0
    while i < raw.size() - 1:
        var near := i + 1
        var far := raw.size() - 1
        if _clear(raw[i], raw[far]):
            near = far
        else:
            while near + 1 < far:
                var mid := (near + far) / 2
                if _clear(raw[i], raw[mid]): near = mid
                else: far = mid
        out.append(raw[near])
        i = near
    return out


# Round each bend: cut the corner along a short chord where that stays in open cells.
func _round(points: PackedVector2Array) -> PackedVector2Array:
    var cut := Config.number("world.walking_guide", "corner_round_metres", .4, 0., 1.5)
    if cut <= 0. or points.size() < 3: return points
    var out := PackedVector2Array([points[0]])
    for i in range(1, points.size() - 1):
        var a := points[i - 1]
        var b := points[i]
        var c := points[i + 1]
        var d := minf(cut, minf(a.distance_to(b), b.distance_to(c)) * .45)
        var p := b.move_toward(a, d)
        var q := b.move_toward(c, d)
        if d > .05 and _clear(p, q) and _clear(out[-1], p):
            out.append(p)
            out.append(b.lerp(p.lerp(q, .5), .5))
            out.append(q)
        else:
            out.append(b)
    out.append(points[-1])
    return out


# A straight leg is clear when every point along it lies in an open cell. The first
# and last half cell may lie outside one: the walker and an exact click can sit there.
func _clear(a: Vector2, b: Vector2) -> bool:
    var length := a.distance_to(b)
    var step := minf(_pitch.x, _pitch.y) * .3
    var skip := maxf(_pitch.x, _pitch.y) * .75
    var n := ceili(length / step)
    for k in range(1, n):
        var t := float(k) / n
        if t * length < skip or (1. - t) * length < skip: continue
        if not is_open_at(a.lerp(b, t)): return false
    return true


func has_map() -> bool:
    return _map != null
