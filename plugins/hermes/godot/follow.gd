extends RefCounted
## Walk to a waypoint or approach the player using the crew's routes.
const Config := preload("res://config/game_config.gd")
const Courtesy := preload("res://world/courtesy.gd")
const RADIUS := .315
const TALK_DISTANCE := 1.2

var _points := PackedVector2Array()
var _requested := Vector2.INF
var _retry := 0.
var _generation := 0
var _pending := false


func reset() -> void:
    _generation += 1
    _pending = false
    _points.clear()
    _requested = Vector2.INF
    _retry = 0.


func advance(app, id: String, actor: Node3D, delta: float) -> bool:
    var stage = app.stage
    var player: Vector2 = app.db.player
    var at := Vector2(actor.position.x, actor.position.z)
    var distance := at.distance_to(player)
    var in_reach: bool = distance < 1.66 and app.db.native.in_reach(app.db.area, player, id, at)
    var dt := minf(delta, .066)
    if in_reach:
        if _points or _pending:
            app.modules.crew.cancel_visitor_path(id)
            reset()
        actor.set_walking(0.)
        _turn(actor, player - at, dt)
        return true
    var speed: float = stage.walking_speed(distance > 4.) * .9
    _walk(app, id, actor, player, dt, speed, true)
    return false


func move_to(app, id: String, actor: Node3D, target: Vector2, delta: float) -> void:
    _walk(app, id, actor, target, minf(delta, .066), app.stage.walking_speed(false) * .67, false)


func _walk(app, id: String, actor: Node3D, target: Vector2, dt: float, speed: float, approach: bool) -> void:
    var stage = app.stage
    var at := Courtesy._position(actor)
    if not target.is_finite() or (not approach and at.distance_squared_to(target) < .0144):
        actor.set_walking(0.)
        return
    _retry -= dt
    if not _pending and _retry <= 0. and (_points.is_empty() or _requested.distance_to(target) > .8):
        var destination := _spot(stage, id, at, target) if approach else target
        _retry = .55
        if destination.is_finite():
            _pending = true
            _requested = target
            app.modules.crew.request_visitor_path(id, at, destination, RADIUS, _received.bind(_generation))
    while _points and at.distance_squared_to(_points[0]) < .0036: _points.remove_at(0)
    if _points.is_empty():
        actor.set_walking(0.)
        return
    speed *= Config.number("world.crew", "worker_movement_speed", 1., .65, 1.5)
    var step := (_points[0] - at).limit_length(speed * dt)
    var moved: Vector2 = stage._try_move(at, step, RADIUS)
    moved = Courtesy._shorten(at, moved, app.db.player, .85)
    if not approach:
        for other: Dictionary in stage.interactive_characters.values():
            if other.actor != actor and other.actor.visible:
                moved = Courtesy._shorten(at, moved, Courtesy._position(other.actor), .72)
    if moved.distance_squared_to(at) < .000001: _points.clear()
    actor.position = Vector3(moved.x, stage.altitude(moved), moved.y)
    _turn(actor, moved - at, dt)
    actor.set_walking(clampf(moved.distance_to(at) / maxf(.0001, dt * speed), 0., 1.))


func _received(points: PackedVector2Array, generation: int) -> void:
    if generation != _generation: return
    _pending = false
    _points = points


static func _spot(stage, id: String, at: Vector2, player: Vector2) -> Vector2:
    var away := (at - player).normalized() if at != player else Vector2.DOWN
    for angle: float in [0., PI / 3., -PI / 3., 2. * PI / 3., -2. * PI / 3., PI]:
        var spot := player + away.rotated(angle) * TALK_DISTANCE
        if stage.db.outdoors(stage.db.area) and not stage.bay.can_walk(spot): continue
        if stage.db.native.can_stand(stage.db.area, spot, RADIUS) \
                and stage.db.native.in_reach(stage.db.area, player, id, spot):
            return spot
    return Vector2.INF


static func _turn(actor: Node3D, towards: Vector2, dt: float) -> void:
    if towards.length_squared() > .0001:
        actor.rotation.y = lerp_angle(actor.rotation.y, atan2(towards.x, towards.y), 1. - exp(-12. * dt))
