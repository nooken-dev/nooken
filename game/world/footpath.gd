extends Node3D
## Click to walk, or hold and draw a trail. Both steer like a joystick.
## Stage remains responsible for acceleration, collision, footsteps and poses.

signal blocked(message: String)
signal route_started(destination: Vector2)
signal route_ended(arrived: bool)
signal walking_path_drawn(points: PackedVector2Array)

const Config := preload("res://config/game_config.gd")
const Bay := preload("res://world/scenery/bay.gd")
const TARGET := preload("res://world/footpath.gdshader")
const Trail := preload("res://world/walk_trail.gd")
const WalkGrid := preload("res://world/walk_grid.gd")
const CLOSE := .013
const DRAG_PIXELS := 8.
const SPACING := .19
const MAX_TRAIL_METRES := 160.
const MAX_STROKE_POINTS := 256
const STROKE_SPACING_PIXELS := 2.

var active := false
var crossing := false
var target := Vector2.ZERO
var carried := ""

var _stage
var _db
var _area := ""
var _revision := 0
var _shore := PackedVector2Array()
var _route := PackedVector2Array()
var _step := 0
var _remaining := INF
var _stationary := 0.
var _retries := 0
var _pending_since := -1
var held := false
var _drawing := false
var _leg_start := Vector2.ZERO
var _stroke_left := MAX_TRAIL_METRES
var _down := Vector2.ZERO
var _mouse := Vector2.ZERO
var _stroke_points := PackedVector2Array()
var _sample_spacing := STROKE_SPACING_PIXELS
var _tip := Vector2.ZERO
var _queue: Array[Vector2] = []
var _origin := Vector2.ZERO
var _trail := Trail.new()
var _dirty := false
var _marker := Vector2.INF
var _subject := ""
var _action := Callable()
var _hand := ""
var _aim := Vector2.INF
var _seat_slot := -1
var _seat_entry := Vector2.INF
var _elapsed := 0.
var _arrived := false
var _cursor := MeshInstance3D.new()
var _flat_cursor := PlaneMesh.new()
var _ink := ShaderMaterial.new()
var _age := 0.
var _tail := 0.
var _ripple_time := .34
# Places with a walk map plan on this grid; the native planner can't see their walls.
var _grid := WalkGrid.new()
# A smaller grid, built on demand, finds the nearest reachable spot elsewhere.
var _reach := WalkGrid.new()
var _grid_from := Vector2.INF
var _grid_to := Vector2.INF
# The click can't be reached: the walk ends at the nearest spot and the marker says so.
var short := false


func setup(stage) -> void:
    _stage = stage
    _db = stage.db
    _shore = _outline(stage.bay)
    _ink.shader = TARGET
    _cursor.material_override = _ink
    _cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _cursor.visible = false
    add_child(_trail)
    add_child(_cursor)
    _configure_marker()
    Config.watch(self,["world.walking_guide"],_configure_marker)


func _configure_marker() -> void:
    _flat_cursor.size = Vector2.ONE * Config.number("world.walking_guide","marker_diameter",1.02,.2,3.)
    _ink.set_shader_parameter("marker_outline",Config.vector3("world.walking_guide","marker_outline",Vector3(.011,.235,.201)).clamp(Vector3.ZERO,Vector3.ONE))
    _ink.set_shader_parameter("blocked_outline",Config.vector3("world.walking_guide","blocked_outline",Vector3(.75,.105,.043)).clamp(Vector3.ZERO,Vector3.ONE))
    _ink.set_shader_parameter("marker_inlay",Config.vector3("world.walking_guide","marker_inlay",Vector3(1.45,1.35,1.01)).clamp(Vector3.ZERO,Vector3.ONE*2.))

func prepare_draw() -> Node3D:
    var sample := Node3D.new()
    sample.name = "StartupPath"
    add_child(sample)
    var at: Vector2 = _db.player + Vector2(.38,.84)
    var marker := MeshInstance3D.new()
    marker.material_override = _ink
    marker.mesh = _flat_cursor
    marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    marker.position = Vector3(at.x,_stage.altitude(at)+.024,at.y)
    sample.add_child(marker)
    var trail := Trail.new()
    sample.add_child(trail)
    trail.rebuild(_stage,_db.player,PackedVector2Array([at]))
    return sample


## Slice the two real triangles per beach section at the walking limit.
## The land shader, player and planner therefore agree at curved inlets.
static func _outline(bay: Bay) -> PackedVector2Array:
    var coast := PackedVector2Array()
    var t := inverse_lerp(Bay.LAND_Y[10], Bay.LAND_Y[11], -.641)
    for i in Bay.SLICES:
        var j := (i + 1) % Bay.SLICES
        var a := bay._directions[i] * bay._radii[i][10]
        coast.append(a.lerp(bay._directions[i] * bay._radii[i][11], t))
        coast.append(a.lerp(bay._directions[j] * bay._radii[j][11], t))

    # Two rounded approach posts and the inset, T-shaped landing match
    # Bay.can_walk. The deck is already inset by one body radius.
    var pad := Bay.POST_CLEARANCE
    for x in [-Bay.RAIL_X, Bay.RAIL_X]:
        var cut := PackedVector2Array()
        cut.append(Vector2(x - pad, 32.))
        for i in 33:
            var a := PI + i * PI / 32.
            cut.append(Vector2(x, Bay.FIRST_POST_Z) + Vector2.from_angle(a) * pad)
        cut.append(Vector2(x + pad, 32.))
        coast = Geometry2D.clip_polygons(coast, cut)[0]
    var lane := Bay.RAIL_X - pad
    var outer := 2.252 - pad
    var edge := 29. - Bay.BODY_RADIUS
    var turn := 26.082 + pad
    var deck := PackedVector2Array([Vector2(-lane, 19.8), Vector2(lane, 19.8),
        Vector2(lane, turn), Vector2(outer, turn), Vector2(outer, edge),
        Vector2(-outer, edge), Vector2(-outer, turn), Vector2(-lane, turn)])
    return Geometry2D.merge_polygons(coast, deck)[0]


## Find the first intersection at the actual floor level. In particular,
## clicks on the sloping beach and the lower jetty must land where pointed.
func ground(mouse: Vector2) -> Vector2:
    if _stage.surface:
        var hit: Variant = _stage.point(mouse)
        return Vector2(hit.x,hit.z) if hit != null else Vector2.INF
    var eye: Vector3 = _stage.camera.project_ray_origin(mouse)
    var ray: Vector3 = _stage.camera.project_ray_normal(mouse)
    if ray.y > -.01:
        return Vector2.INF
    var xz := Vector2(eye.x, eye.z)
    var slope := Vector2(ray.x, ray.z)
    if not _db.outdoors(_db.area):
        return xz + slope * ((.014 - eye.y) / ray.y)
    var start := maxf(0., (.23 - eye.y) / ray.y)
    var end := minf(100., (-.705 - eye.y) / ray.y)
    var high := start
    while high < end:
        var low := high
        high = minf(high + .115, end)
        if eye.y + high * ray.y > _stage.altitude(xz + high * slope):
            continue
        for i in 9:
            var mid := (low + high) * .5
            if eye.y + mid * ray.y > _stage.altitude(xz + mid * slope):
                low = mid
            else:
                high = mid
        return xz + high * slope
    return Vector2.INF


func press(mouse: Vector2) -> void:
    if not go(ground(mouse)): return
    held = true
    _down = mouse
    _mouse = mouse
    _tip = target


# Only sample real pointer movement. The follow camera can slide quite far
# under a stationary mouse, especially when the player pauses mid-stroke.
func drag(mouse: Vector2) -> void:
    if not held or mouse == _mouse: return
    if not _drawing:
        if mouse.distance_to(_down) < DRAG_PIXELS: return
        _drawing = true
        _dirty = true
        _leg_start = _db.player
        _stroke_left = Config.number("world.walking_guide", "max_trail_metres", MAX_TRAIL_METRES, 1., MAX_TRAIL_METRES)
        _stroke_points.append(Vector2.ZERO)
        _sample_spacing = STROKE_SPACING_PIXELS
    _mouse = mouse
    _sample_stroke()
    var room := _limit_stroke()
    if not held: return
    var at := ground(mouse)
    if not at.is_finite() or (_db.outdoors(_area) and not _stage.bay.can_walk(at)): return
    if not _db.native.can_stand(_area,at,_stage.RADIUS): return
    var distance := target.distance_to(at)
    if distance >= room:
        # Commit the last fraction of a sample just like a mouse release.
        _tip = target.move_toward(at,room)
        _append(_tip)
        _end_drag(true)
    else:
        _tip = at
        if distance >= SPACING: _append(_tip)


# Charge each completed leg once. Walking, trimming the ribbon or replanning
# from a new position must never give the same drag more drawing distance.
func _advance_stroke(at: Vector2) -> void:
    _stroke_left = maxf(0., _stroke_left - _leg_start.distance_to(at))
    _leg_start = at


# Include queued samples and detours. Use the start of the current leg,
# not the moving player, so a full stroke ends at a fixed point.
func _limit_stroke() -> float:
    var room := _stroke_left
    var last := _leg_start
    var planned := _route.size() - _step
    for i in planned + _queue.size():
        var point := _route[_step+i] if i < planned else _queue[i-planned]
        var length := last.distance_to(point)
        if length >= room - .0001:
            target = last.move_toward(point,room)
            _tip = target
            if _pending_since >= 0 and i <= planned:
                _db.native.cancel_path()
                _pending_since = -1
            if i < planned:
                _route.resize(_step+i+1)
                _route[-1] = target
                _queue.clear()
                _dirty = true
            else:
                _queue.resize(i-planned+1)
                _queue[-1] = target
            _end_drag(true)
            return 0.
        room = maxf(0.,room-length)
        last = point
    return room


func _append(at: Vector2) -> void:
    _queue.append(at)
    target = at


# Sample in canvas pixels relative to the press. Replanning and camera
# motion can change the walking route while the pointer is stationary.
func _sample_stroke(final := false) -> void:
    var point := (_mouse - _down).round()
    var distance := _stroke_points[-1].distance_to(point)
    if distance == 0. or (not final and distance < _sample_spacing): return
    if _stroke_points.size() == MAX_STROKE_POINTS:
        var reduced := PackedVector2Array()
        for i in range(0, _stroke_points.size(), 2):
            reduced.append(_stroke_points[i])
        _stroke_points = reduced
        _sample_spacing *= 2.
    _stroke_points.append(point)


func _end_drag(completed: bool) -> void:
    if not held: return
    held = false
    if completed and _drawing:
        _sample_stroke(true)
        var points := _stroke_points
        _stroke_points = PackedVector2Array()
        walking_path_drawn.emit(points)
    else:
        _stroke_points.clear()


func release(mouse := Vector2.INF, completed := true) -> void:
    if not held: return
    if mouse.is_finite(): drag(mouse)
    if _drawing and target.distance_to(_tip) > CLOSE: _append(_tip)
    _end_drag(completed)


func approaching() -> bool:
    return not _subject.is_empty()


func reserves_seat(id: String, slot: int) -> bool:
    return _subject == id and _seat_slot == slot


func carry(id: String) -> void:
    carried = id
    if _stage.nodes.has(id):
        _stage.carried_by_builder[id] = true
        _stage.nodes[id].visible = false
    _stage._hold()
    _stage.player.gesture("pickup")


func _position(id: String, point: Vector2) -> Vector2:
    if id == "@drop" or id.begins_with("@drop:"):
        return point
    if id == "@exit":
        return Vector2(0., _db.dimensions(_db.area).y) if not _db.outdoors(_db.area) else Vector2.INF
    var pos: Vector3
    if id.begins_with("@"):
        var guest: Dictionary = _stage.visitors.get(id.substr(1), {})
        if not guest or not guest.actor.visible or not guest.passing.selectable():
            return Vector2.INF
        pos = guest.actor.position
    elif _stage.boxes.has(id):
        pos = _stage.boxes[id].center
    else:
        return Vector2.INF
    return Vector2(pos.x, pos.z)


func _face(at: Vector2) -> void:
    var delta: Vector2 = at - _db.player
    if delta.length_squared() > .001 and not _stage.sit:
        _db.heading = atan2(delta.x, delta.y)
        _stage.player.rotation.y = _db.heading


## Menu actions and direct clicks use the same test, including line of sight.
## Leave the menu in place for immediate actions such as taking a second file.
## A seating action receives the chosen slot after arrival.
func interact(id: String, action: Callable, leave_menu: Callable, point := Vector2.INF, preferred_seat := -1) -> void:
    cancel()
    var at := _position(id, point)
    if not at.is_finite():
        blocked.emit(L10n.text("Visit that location first."))
        return
    var slot := -1
    var entry := Vector2.INF
    if preferred_seat >= 0:
        slot = _stage.free_seat_slot(id, preferred_seat)
        if slot < 0:
            blocked.emit(L10n.text("There’s no free seat here."))
            return
        entry = _stage.seat_entry(id, slot)
        action = action.bind(slot)
    if _db.native.in_reach(_db.area, _db.player, id, at) and (not entry.is_finite() or entry.distance_squared_to(_db.player) < .01):
        if slot < 0: _face(at)
        action.call()
        return
    if leave_menu.is_valid():
        leave_menu.call()
    _stage.stand()
    _area = _db.area
    _subject = id
    _action = action
    _seat_slot = slot
    _seat_entry = entry
    _hand = _db.hand
    _aim = at
    _elapsed = 0.
    _retries = 0
    active = true
    route_started.emit(at)
    _request()


## Dispatch only after the final collision sweep. An action can rebuild the
## scene, open a menu or immediately start another leg of a delivery.
func perform() -> void:
    if not _arrived:
        return
    var at := _position(_subject, _aim)
    if not at.is_finite() or _db.area != _area or _hand != _db.hand:
        cancel()
        return
    if not _db.native.in_reach(_area, _db.player, _subject, at):
        _aim = at
        _retry()
        return
    var action := _action
    var seating := _seat_slot >= 0
    _finish()
    if not seating: _face(at)
    if action.is_valid():
        action.call()


func go(at: Vector2, from_map := false) -> bool:
    # A pin is an explicit walk even while carrying something. Ground
    # clicks while carrying still belong to placement.
    if _stage.editing or _stage.free_cam or (_db.hand and not from_map):
        return false
    var previous: Vector2 = _stage.velocity
    cancel()
    _area = _db.area
    _hand = _db.hand
    target = at
    var outside: bool = _db.outdoors(_area)
    if not at.is_finite() or (outside and not _stage.bay.can_walk(at)):
        blocked.emit(L10n.text("Choose a spot on land or the pier.") if outside else L10n.text("Choose a spot on the floor."))
        return false
    # Past a room's walls or a place's edge is off the floor, not out of reach.
    if not outside and at.abs().min(_db.dimensions(_area)) != at.abs():
        _finish(L10n.text("Choose a spot on the floor."))
        return false
    _grid.prepare(_stage, _area)
    _stage.stand()
    _place(at)
    active = true
    route_started.emit(at)
    _retries = 0
    _request()
    if active and _route and previous.dot(_db.player.direction_to(_route[0])) > previous.length() * .8:
        _stage.velocity = previous
    return active


func _request() -> void:
    # Recheck the unwalked bends in order after an edit or a stalled step.
    # _queue includes the leg in flight, so a replan cannot lose its goal.
    if _drawing:
        _advance_stroke(_db.player)
        var remaining: Array[Vector2] = []
        for i in range(_step, _route.size()):
            var point := _route[i]
            if _db.native.can_stand(_area, point, _stage.RADIUS): remaining.append(point)
        remaining.append_array(_queue)
        _queue = remaining
        if not _queue:
            _finish(L10n.text("No clear route to that spot."))
            return
        target = _queue.back()
        _dirty = true
    elif not approaching():
        _queue.assign([target])
    _origin = _db.player
    _trail.clear()
    _route.clear()
    _arrived = false
    _step = 0
    _remaining = INF
    _stationary = 0.
    _revision = _db.revision
    _pending_since = -1
    _stage.velocity = Vector2.ZERO
    crossing = _stage.surface != null and not _drawing and not approaching() and _stage.surface.clear_crossing(_origin,target)
    if crossing:
        _queue.clear()
        _route.append(target)
        return
    if approaching():
        _aim = _position(_subject, _aim)
        if not _aim.is_finite():
            _finish(L10n.text("That’s no longer here."))
            return
        target = _aim
        var coast := _shore if _db.outdoors(_area) else PackedVector2Array()
        if _seat_entry.is_finite():
            _seat_entry = _stage.seat_entry(_subject, _seat_slot)
        if _seat_entry.is_finite():
            _db.native.request_path(_area, _db.player, _seat_entry, _stage.RADIUS, coast)
        else:
            _db.native.request_approach(_area, _db.player, _subject, _aim, _stage.RADIUS, coast)
        _pending_since = Time.get_ticks_msec()
    _poll()


func _gridded() -> bool:
    return _grid.area == _area and _grid.has_map()


# A grid leg is answered once the place's map has loaded, usually at once.
func _grid_poll() -> Variant:
    if not _grid.sync(): return null
    var plan: Dictionary = _grid.plan(_grid_from, _grid_to)
    _grid_to = Vector2.INF
    if not plan.reached and _drawing: return PackedVector2Array()
    if not plan.reached and not plan.points.is_empty():
        _fall_short(plan.points[-1])
    return plan.points


# The click can't be reached: walk as close as the grid allows and mark the click.
func _fall_short(at: Vector2) -> void:
    if not short:
        short = true
        blocked.emit(L10n.text("That spot can’t be reached, so you’ll stop as close as you can."))
    target = at
    _ink.set_shader_parameter("blocked", true)


# Where the native planner finds no route to a click, find the nearest spot it can.
func _nearest_reachable() -> bool:
    if short or _drawing or approaching(): return false
    _reach.prepare_window(_stage, _area, _db.player, target)
    var plan: Dictionary = _reach.plan(_db.player, target)
    if plan.points.is_empty(): return false
    var end: Vector2 = plan.points[-1]
    if plan.reached or end.distance_to(_db.player) < .25 or not _db.native.can_stand(_area, end, _stage.RADIUS):
        return false
    _fall_short(end)
    _queue.assign([end])
    return true


func _poll() -> void:
    # The native planner answers clear segments immediately. Leave blocked
    # ones on its worker and continue walking the already validated prefix.
    for i in 6:
        if _pending_since < 0:
            if not _queue: return
            var start: Vector2 = _route[-1] if _route else _db.player
            var coast := _shore if _db.outdoors(_area) else PackedVector2Array()
            if _gridded():
                _grid_from = start
                _grid_to = _queue.front()
            else:
                _db.native.request_path(_area, start, _queue.front(), _stage.RADIUS, coast)
            _pending_since = Time.get_ticks_msec()
        var result: Variant = _grid_poll() if _grid_to.is_finite() else _db.native.poll_path()
        if result == null:
            if Time.get_ticks_msec() - _pending_since > 3000:
                _finish(L10n.text("No clear route to that spot."))
            return
        _pending_since = -1
        if not approaching(): _queue.pop_front()
        if result.is_empty():
            if _seat_entry.is_finite():
                # A clear front edge can still be cut off by a wall. Keep the
                # usual reachable side of the seat available in that layout.
                _seat_entry = Vector2.INF
                _request()
                return
            if _drawing and _queue: continue
            if _drawing and _route:
                target = _route[-1]
                _tip = target
                return
            if _nearest_reachable(): continue
            _finish(L10n.text("No clear route to that spot."))
            return
        if approaching() and _gridded() and _grid.sync():
            # The native approach knows the piece but not the place's walls.
            var plan: Dictionary = _grid.plan(_db.player, result[-1])
            if plan.reached: result = plan.points
        _route.append_array(result)
        if approaching():
            target = _route[-1]
            _place(target)
            return
        _dirty = _drawing
        if _drawing: _limit_stroke()


func _stop() -> void:
    crossing = false
    held = false
    _drawing = false
    _stroke_points.clear()
    _queue.clear()
    _pending_since = -1
    _grid_to = Vector2.INF
    short = false
    _dirty = false
    _trail.clear()
    if carried:
        _stage.carried_by_builder.erase(carried)
        if _stage.nodes.has(carried):
            _stage.nodes[carried].visible = true
        carried = ""
        _stage._hold()
    _subject = ""
    _action = Callable()
    _seat_slot = -1
    _seat_entry = Vector2.INF
    _arrived = false
    if active:
        active = false
        _stage.velocity = Vector2.ZERO
        _db.native.cancel_path()
        _route.clear()


func cancel() -> void:
    if active: route_ended.emit(false)
    _stop()
    _cursor.visible = false
    _tail = 0.


func _finish(reason := "") -> void:
    if active and not reason: route_ended.emit(true)
    _stop()
    _ripple_time = Config.number("world.walking_guide","arrival_ripple_seconds",.34,.05,3.)
    _tail = _ripple_time
    if reason:
        _ink.set_shader_parameter("blocked", true)
        blocked.emit(reason)


func _exit_tree() -> void:
    if active and is_instance_valid(_db) and is_instance_valid(_db.native):
        _db.native.cancel_path()


## Brake ahead of a bend. Tight turns can stay smooth without exceeding
## the spare margin around a corner, even while Shift is held.
func _turn_speed(pos: Vector2, rate: float) -> float:
    if _step + 1 == _route.size():
        return 0.
    var here := _route[_step]
    var theta := absf((here - pos).angle_to(_route[_step + 1] - here))
    return lerpf(rate, 1.22, smoothstep(.025, 1.22, theta))


func _follow_stroke(dt: float, pos: Vector2) -> void:
    if _step >= 32:
        _trail.trim(_step)
        _origin = _route[_step-1]
        _route = _route.slice(_step)
        _step = 0
        _dirty = true
    if _dirty:
        _trail.rebuild(_stage,_origin,_route)
        _dirty = false
    var pointer := _route[-1]
    if held and not _queue and _tip.distance_to(pointer) < SPACING: pointer = _tip
    var tip := _trail.advance(dt,pos,_step,_origin,_route,pointer)
    if tip.distance_squared_to(_marker) > .0001:
        _place(tip,true)


# Slow for a tight turn or the final stop even when a close series of
# samples separates the player from it. Straight samples are not stops.
func _stroke_speed(pos: Vector2, rate: float, dist: float) -> float:
    var speed := _turn_speed(pos,rate)
    var ahead := 0.
    var brake_distance := rate*rate/48. + rate*.066
    for i in range(_step+1,_route.size()):
        ahead += _route[i-1].distance_to(_route[i])
        if dist+ahead > brake_distance: break
        var turn := 0.
        if i+1 < _route.size():
            var theta := absf((_route[i]-_route[i-1]).angle_to(_route[i+1]-_route[i]))
            turn = lerpf(rate,1.22,smoothstep(.025,1.22,theta))
        speed = minf(speed,sqrt(turn*turn+48.*ahead))
    return speed


func _retry() -> void:
    if _retries < 2:
        _retries += 1
        _request()
    else:
        _finish(L10n.text("No clear route to that spot."))


func steer(dt: float, move: Vector2, running: bool) -> Vector2:
    _grid.prepare(_stage, _db.area)
    if active and (_db.area != _area or _db.hand != _hand or _stage.editing or _stage.free_cam or _stage.sit):
        cancel()
    if active and move:
        var prior: Vector2 = _stage.velocity
        cancel()
        if prior.dot(move.rotated(-_stage.yaw).normalized()) > prior.length() * .8:
            _stage.velocity = prior
    if _cursor.visible:
        _animate(dt)
    if not active:
        return move
    if approaching():
        _elapsed += dt
        if _elapsed > 25.:
            _finish(L10n.text("No clear route to that spot."))
            return Vector2.ZERO
        if _subject.begins_with("@") and _subject != "@exit" and not _subject.begins_with("@drop"):
            var at := _position(_subject, _aim)
            if not at.is_finite():
                _finish(L10n.text("They’ve moved on."))
                return Vector2.ZERO
            if _db.native.in_reach(_area, _db.player, _subject, at):
                _arrived = true
                _stage.velocity = Vector2.ZERO
                return Vector2.ZERO
            if at.distance_squared_to(_aim) > .45 * .45:
                _request()
                return Vector2.ZERO
    if _revision != _db.revision:
        _request()
    elif _pending_since >= 0 or _queue:
        _poll()
    if _route.is_empty():
        return Vector2.ZERO

    var pos: Vector2 = _db.player
    if _drawing: _follow_stroke(dt,pos)
    var rate: float = _stage.walking_speed(running)
    var dist := pos.distance_to(_route[_step])
    var arc := Vector2.ZERO
    if crossing:
        arc = _stage.surface.bearing(pos,target)
        dist = arc.length()
    var turn := _turn_speed(pos, rate)
    while _step + 1 < _route.size():
        var corner := clampf(turn * dt * .7, .028, .085)
        if _drawing: corner = clampf(turn*(dt+.015), .055, .36)
        if dist > corner: break
        if _drawing: _advance_stroke(_route[_step])
        _step += 1
        _remaining = INF
        _retries = 0
        dist = pos.distance_to(_route[_step])
        turn = _turn_speed(pos, rate)
    if dist < CLOSE:
        if held or _queue:
            # Caught up with the pencil. A later motion can extend the
            # same stroke, even if the button has been down for a while.
            _stage.velocity = Vector2.ZERO
        elif approaching():
            _arrived = true
            _stage.velocity = Vector2.ZERO
        else:
            _finish()
        return Vector2.ZERO

    if dist < _remaining - .002:
        _remaining = dist
        _stationary = 0.
    else:
        _stationary += dt
    # A door can still be sliding, or a grazing step may have been
    # redirected by walk(). Replan from the real position if needed.
    if _stationary > .48:
        _retry()
        return Vector2.ZERO

    if _drawing: turn = _stroke_speed(pos,rate,dist)
    var brake := 12. * dt
    var limit := sqrt(brake * brake + turn * turn + 48. * dist) - brake
    var speed := minf(rate, minf(limit, dist / maxf(dt, .00001)))
    var direction := arc.normalized() if crossing else pos.direction_to(_route[_step])
    if _drawing and _step+1 < _route.size():
        var next := _route[_step].direction_to(_route[_step+1])
        if direction.dot(next) > .2:
            direction = direction.slerp(next,.38 * (1.-smoothstep(.04,.24,dist)))
    return direction.rotated(_stage.yaw) * (speed / rate)


# Translate the same compass over level ground. Only curved banks, steps
# and streams need the denser mesh that drapes over the terrain.
func _level(at: Vector2, height: float) -> bool:
    if not _db.outdoors(_area): return true
    for y in range(-1,2):
        for x in range(-1,2):
            if _stage.altitude(at + Vector2(x,y)*.51) != height: return false
    return true


func _place(at: Vector2, sliding := false) -> void:
    _marker = at
    var height: float = _stage.altitude(at)
    if _level(at,height):
        _cursor.transform = _stage.project_pose(Transform3D(Basis.IDENTITY,Vector3(at.x,height+.024,at.y)))
        if _cursor.mesh != _flat_cursor: _cursor.mesh = _flat_cursor
    else:
        _cursor.transform = Transform3D.IDENTITY
        _cursor.mesh = _drape(at)
    _cursor.visible = true
    if sliding: return
    _age = 0.
    _tail = 0.
    _ink.set_shader_parameter("blocked", false)
    _ink.set_shader_parameter("motion", Vector2.ZERO)


func _drape(at: Vector2) -> ArrayMesh:
    const N := 10
    var mesh := ArrayMesh.new()
    var arrays := []
    var vertices := PackedVector3Array()
    var tex := PackedVector2Array()
    var triangles := PackedInt32Array()
    for y in N + 1:
        for x in N + 1:
            var uv := Vector2(x, y) / N
            var p := at + (uv - Vector2.ONE * .5) * 1.02
            tex.append(uv)
            vertices.append(Vector3(p.x, _stage.altitude(p) + .024, p.y))
            if x > 0 and y > 0:
                var i := vertices.size() - 1
                triangles.append_array([i - N - 2, i, i - 1, i - N - 2, i - N - 1, i])
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_TEX_UV] = tex
    arrays[Mesh.ARRAY_INDEX] = triangles
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    return mesh


func _animate(dt: float) -> void:
    _age += dt
    _tail = maxf(0., _tail - dt)
    if not active and _tail <= 0.:
        _cursor.visible = false
        return
    _ink.set_shader_parameter("motion", Vector2(_age, 0. if active else 1. - _tail / _ripple_time))

