extends RefCounted
## Each live delegated session gets its own character and route.
const Character := preload("res://plugins/external/hermes/character/hermes.tscn")
const Follow := preload("res://plugins/external/hermes/follow.gd")
const Props := preload("res://world/props.gd")
const Courtesy := preload("res://world/courtesy.gd")
const Config := preload("res://config/game_config.gd")
const BOUNDS := AABB(Vector3(-.38, 0., -.29), Vector3(.76, 1.55, .58))

class Visitor:
    var actor: Node3D
    var walk := Follow.new()
    var angle := 0.
    var home := Vector2.INF
    var goal := Vector2.INF
    var wait := 0.
    var until := 0.

var visitors: Dictionary[String, Visitor] = {}
var _next := 0


func sync(app, root: Node3D, main: Node3D, sessions: Dictionary, open: Callable) -> void:
    for id: String in visitors.keys():
        if not sessions.has(id): _remove(app, id)
    for id: String in sessions:
        if not visitors.has(id):
            var visit := Visitor.new()
            visit.actor = Character.instantiate()
            visit.actor.name = "HermesSubagent%d" % _next
            visit.actor.scale *= .94
            Props.shade(visit.actor, .85, .65)
            root.add_child(visit.actor)
            visit.angle = fposmod(float(_next) * 2.399963, TAU)
            _next += 1
            visitors[id] = visit
            _place(app, id, main)
            app.stage.interactive_characters[_target(id)] = {"actor": visit.actor, "bounds": BOUNDS,
                "label": "Open Hermes dashboard · Subagent", "open": open}
        var visit := visitors[id]
        visit.actor.set_activity("idle" if sessions[id].done else "working")
        visit.until = sessions[id].until if sessions[id].done else 0.


func place(app, main: Node3D, changed_area: bool) -> void:
    for id: String in visitors:
        var visit := visitors[id]
        var at := Courtesy._position(visit.actor)
        if changed_area or not visit.actor.visible or not _available(app, visit.actor, at):
            _place(app, id, main)
        else:
            visit.actor.position.y = app.stage.altitude(at)
            visit.walk.reset()
            app.modules.crew.cancel_visitor_path(_target(id))


func motion(reduced: bool, gesture_speed: float) -> void:
    for visit: Visitor in visitors.values():
        visit.actor.gesture_speed = gesture_speed
        visit.actor.set_reduced_motion(reduced)
        if reduced and visit.until: Props.alpha(visit.actor, 0.)


func advance(app, main: Node3D, delta: float, moving: bool, reduced: bool) -> void:
    if visitors.is_empty(): return
    var now := Time.get_unix_time_from_system()
    for id: String in visitors:
        var visit := visitors[id]
        if visit.until and not reduced:
            Props.alpha(visit.actor, 1. - smoothstep(0., .46, visit.until - now))
        if not moving:
            visit.actor.set_walking(0.)
            continue
        visit.wait -= minf(delta, .066)
        if visit.wait <= 0.:
            if not visit.actor.visible: _place(app, id, main)
            visit.angle += 1.24
            visit.goal = _spot(app, visit.actor, visit.home, visit.angle, 1.52)
            visit.wait = 2.6 * Config.number("world.crew", "outing_pause_scale", 1., .25, 4.)
            visit.walk.reset()
            app.modules.crew.cancel_visitor_path(_target(id))
        if visit.actor.visible: visit.walk.move_to(app, _target(id), visit.actor, visit.goal, delta)


func clear(app) -> void:
    for id: String in visitors.keys(): _remove(app, id)


func _remove(app, id: String) -> void:
    app.modules.crew.cancel_visitor_path(_target(id))
    app.stage.interactive_characters.erase(_target(id))
    visitors[id].actor.queue_free()
    visitors.erase(id)


func _place(app, id: String, main: Node3D) -> void:
    var visit := visitors[id]
    var player: Vector2 = app.db.player
    var at := Courtesy._position(main)
    if not main.visible or player.distance_to(at) > 4.: at = player
    var point := _spot(app, visit.actor, at, visit.angle, 1.65)
    visit.actor.visible = point.is_finite()
    if visit.actor.visible:
        visit.actor.position = Vector3(point.x, app.stage.altitude(point), point.y)
        visit.home = point
    visit.wait = 0. if visit.actor.visible else .7
    visit.goal = Vector2.INF
    visit.walk.reset()


static func _target(id: String) -> String:
    return "@hermes-subagent-" + id


static func _spot(app, actor: Node3D, around: Vector2, angle: float, radius: float) -> Vector2:
    if not around.is_finite(): return Vector2.INF
    for i in 18:
        var point := around + Vector2.from_angle(angle + i * TAU / 9.) * (radius + floori(i / 9.) * .68)
        if _available(app, actor, point): return point
    return Vector2.INF


static func _available(app, actor: Node3D, point: Vector2) -> bool:
    if point.distance_squared_to(app.db.player) < 1. or not app.db.native.can_stand(app.db.area, point, Follow.RADIUS): return false
    if app.db.outdoors(app.db.area) and not app.stage.bay.can_walk(point): return false
    for item: Dictionary in app.stage.interactive_characters.values():
        if item.actor != actor and item.actor.visible and point.distance_squared_to(Courtesy._position(item.actor)) < .85:
            return false
    return true
