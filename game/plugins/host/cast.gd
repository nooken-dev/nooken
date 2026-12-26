extends Node3D
## Characters you aren't playing stay in the world, idle where you left them.
## The save keeps one spot per character in settings.cast:
## {base: {"kind": kind or outfit, "area", "x", "z", "yaw"}}. A spot whose kind
## belongs to a disabled plugin is kept, so the character returns with it.
const Actor := preload("res://world/people/actor.gd")
const RADIUS := .42

var _app
var _bodies := {}


func setup(app) -> void:
    _app = app
    name = "AddonCast"
    _app.stage.add_child(self)


func spots() -> Dictionary:
    var saved: Variant = _app.db.settings.get("cast")
    if not saved is Dictionary:
        saved = {}
        _app.db.settings.cast = saved
    return saved


## Leave `base` standing where the player is now.
func leave(base: String, kind: String) -> void:
    var at: Vector2 = _app.db.player
    spots()[base] = {"kind": kind, "area": _app.db.area, "x": at.x, "z": at.y, "yaw": _app.db.heading}


func put(base: String, kind: String, at: Vector2, yaw: float) -> void:
    spots()[base] = {"kind": kind, "area": _app.db.area, "x": at.x, "z": at.y, "yaw": yaw}


func body(base: String) -> Node3D:
    return _bodies.get(base)


## Idle spots of other characters in the current area, for keeping new spots apart.
func taken() -> Array[Vector2]:
    var points: Array[Vector2] = []
    for entry: Dictionary in spots().values():
        if entry.get("area") == _app.db.area: points.append(Vector2(entry.x, entry.z))
    return points


## Match the idle bodies to the saved spots. `playing` is the base being played.
## A stand-in keeps the played character's own spot but still hides its idle body.
func refresh(playing: String, stand_in := false) -> void:
    if not _app: return
    if not stand_in: spots().erase(playing)
    for base: String in _bodies.keys():
        var entry: Dictionary = spots().get(base, {})
        if entry.is_empty() or not Actor.has_kind(entry.kind) or _bodies[base].kind != entry.kind:
            _drop(base)
    for base: String in spots():
        var entry: Dictionary = spots()[base]
        if not _valid(entry) or not Actor.has_kind(entry.kind): continue
        if not _bodies.has(base): _bodies[base] = _make(entry.kind)
        var actor = _bodies[base]
        var at := Vector2(entry.x, entry.z)
        actor.visible = entry.area == _app.db.area and base != playing
        if actor.visible:
            actor.position = Vector3(at.x, _app.stage.altitude(at), at.y)
            actor.rotation.y = entry.yaw


func _valid(entry: Dictionary) -> bool:
    return (entry.get("kind") is String and entry.get("area") is String and (entry.get("x") is float or entry.get("x") is int)
        and (entry.get("z") is float or entry.get("z") is int) and (entry.get("yaw") is float or entry.get("yaw") is int))


func _make(kind: String) -> Node3D:
    var actor := Actor.new()
    actor.name = "Idle_" + kind.validate_node_name()
    add_child(actor)
    actor.setup(kind)
    actor.floor_height = _app.stage.altitude
    actor.flat_floor_height = _app.stage.shared_altitude
    return actor


func _drop(base: String) -> void:
    var actor = _bodies[base]
    _bodies.erase(base)
    remove_child(actor)
    actor.queue_free()


func _process(delta: float) -> void:
    for actor in _bodies.values():
        if actor.visible: actor.pose(0., "", delta)
