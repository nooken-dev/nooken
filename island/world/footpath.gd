extends Node3D
## Optional point-and-walk. The route supplies the same input as a joystick.
## Stage remains responsible for acceleration, collision, footsteps and poses.

signal blocked(message: String)

const Bay := preload("res://scenery/bay.gd")
const TARGET := preload("res://world/footpath.gdshader")
const CLOSE := .013
const RIPPLE := .34

var active := false
var target := Vector2.ZERO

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
var _pending_since := 0
var _cursor := MeshInstance3D.new()
var _ink := ShaderMaterial.new()
var _age := 0.
var _tail := 0.


func setup(stage) -> void:
    _stage = stage
    _db = stage.db
    _shore = _outline(stage.bay)
    _ink.shader = TARGET
    _cursor.material_override = _ink
    _cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _cursor.visible = false
    add_child(_cursor)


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


func click(mouse: Vector2) -> bool:
    return go(ground(mouse))


func go(at: Vector2) -> bool:
    if _stage.editing or _stage.free_cam or _db.hand:
        return false
    var previous: Vector2 = _stage.velocity
    cancel()
    _area = _db.area
    target = at
    var outside: bool = _db.outdoors(_area)
    if not at.is_finite() or (outside and not _stage.bay.can_walk(at)):
        blocked.emit("Choose a spot on land or the pier." if outside else "Choose a spot on the floor.")
        return false
    if not _db.native.can_stand(_area, at, _stage.RADIUS):
        if outside or at.abs().min(_db.dimensions(_area)) == at.abs():
            _place(at)
        _finish("Choose open ground.")
        return false
    _stage.stand()
    _place(at)
    active = true
    _retries = 0
    _request()
    if active and _route and previous.dot(_db.player.direction_to(_route[0])) > previous.length() * .8:
        _stage.velocity = previous
    return active


func _request() -> void:
    _route.clear()
    _step = 0
    _remaining = INF
    _stationary = 0.
    _revision = _db.revision
    _pending_since = Time.get_ticks_msec()
    _stage.velocity = Vector2.ZERO
    var coast := _shore if _db.outdoors(_area) else PackedVector2Array()
    _db.native.request_path(_area, _db.player, target, _stage.RADIUS, coast)
    _poll()


func _poll() -> void:
    var result: Variant = _db.native.poll_path()
    if result == null:
        if Time.get_ticks_msec() - _pending_since > 3000:
            _finish("No clear route to that spot.")
        return
    _route = result
    if _route.is_empty():
        _finish("No clear route to that spot.")


func _stop() -> void:
    if active:
        active = false
        _stage.velocity = Vector2.ZERO
        _db.native.cancel_path()
        _route.clear()


func cancel() -> void:
    _stop()
    _cursor.visible = false
    _tail = 0.


func _finish(reason := "") -> void:
    _stop()
    _tail = RIPPLE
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


func steer(dt: float, move: Vector2, running: bool) -> Vector2:
    if active and (_db.area != _area or _db.hand or _stage.editing or _stage.free_cam or _stage.sit):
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
    if _revision != _db.revision:
        _request()
    elif _route.is_empty():
        _poll()
    if _route.is_empty():
        return Vector2.ZERO

    var pos: Vector2 = _db.player
    var rate := 5.45 if running else 2.94
    var dist := pos.distance_to(_route[_step])
    var turn := _turn_speed(pos, rate)
    while _step + 1 < _route.size() and dist <= clampf(turn * dt * .7, .028, .085):
        _step += 1
        _remaining = INF
        dist = pos.distance_to(_route[_step])
        turn = _turn_speed(pos, rate)
    if dist < CLOSE:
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
        if _retries < 2:
            _retries += 1
            _request()
        else:
            _finish("No clear route to that spot.")
        return Vector2.ZERO

    var brake := 12. * dt
    var limit := sqrt(brake * brake + turn * turn + 48. * dist) - brake
    var speed := minf(rate, minf(limit, dist / maxf(dt, .00001)))
    return pos.direction_to(_route[_step]).rotated(_stage.yaw) * (speed / rate)


# A single, small decal mesh drapes over the shore. No per-frame geometry
# or viewport drawing. Hide it immediately when opening an app or moving.
func _place(at: Vector2) -> void:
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
    _cursor.mesh = mesh
    _cursor.visible = true
    _age = 0.
    _tail = 0.
    _ink.set_shader_parameter("blocked", false)
    _ink.set_shader_parameter("motion", Vector2.ZERO)


func _animate(dt: float) -> void:
    _age += dt
    _tail = maxf(0., _tail - dt)
    if not active and _tail <= 0.:
        _cursor.visible = false
        return
    _ink.set_shader_parameter("motion", Vector2(_age, 0. if active else 1. - _tail / RIPPLE))

