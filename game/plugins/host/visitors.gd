extends RefCounted
## Render named, package-owned visitors using the island crew.
const Assets := preload("res://plugins/host/assets.gd")
const VisitorActor := preload("res://plugins/host/visitor_actor.gd")
const Visual := preload("res://world/people/playable_model.gd")
const STATES := {"ready": "ready", "thinking": "think", "working": "tool", "replying": "reply", "attention": "question"}
const MAX_PER_PLUGIN := 4
const MAX_TOTAL := 12

var app
var _art: Dictionary[String, PackedScene] = {}
var _places: Dictionary[String, Dictionary] = {}


func prepare(id: String, bytes: PackedByteArray) -> String:
    var decoded := Assets.visitor_model(bytes)
    if decoded.has("error"): return decoded.error
    var model := Visual.pack(decoded.scene, decoded.bounds)
    if not model: return L10n.text("Couldn’t prepare this visitor character.")
    model.set_meta(&"visitor_size", decoded.bounds.size)
    _art[id] = model
    return ""


func update(id: String, definition: Dictionary, entries: Variant, activate: Callable) -> void:
    if not entries is Array or not app.modules.has("crew"): return
    var crew = app.modules.crew
    var previous: Dictionary = _places.get(id, {})
    var next := {}
    for entry: Variant in entries.slice(0, MAX_PER_PLUGIN):
        if not entry is Dictionary: continue
        var key: Variant = entry.get("id")
        var state: Variant = entry.get("state")
        if not key is String or not key.is_valid_ascii_identifier() or key.length() > 40 \
                or not state is String or not STATES.has(state) or next.has(key): continue
        var name := "%s:%s" % [id, key]
        var work = crew.by_visitor.get(name)
        if not work:
            if _count(crew) >= MAX_TOTAL: continue
            var spawn: Vector2 = app.stage.free_spot(app.db.area, app.db.player + Vector2(1.5, 1.2))
            var actor := VisitorActor.new()
            actor.artwork = _art[id]
            actor.rig_scale = definition.scale_percent / 100.
            work = crew.add_guest(name, actor, definition.name, app.db.area, spawn, activate, entry.get("helper") == true)
        work.interaction_label = definition.label
        if work.live != STATES[state] or work.dismissed: work.push(STATES[state])
        next[key] = name
    for key: String in previous:
        if not next.has(key): crew.remove_guest(previous[key])
    _places[id] = next


func forget(id: String) -> void:
    if app.modules.has("crew"):
        var prefix := id + ":"
        for name: String in app.modules.crew.by_visitor.keys():
            if name.begins_with(prefix): app.modules.crew.remove_guest(name, true)
    _places.erase(id)
    _art.erase(id)


func _count(crew) -> int:
    var total := 0
    for name: String in crew.by_visitor:
        if _art.has(name.get_slice(":", 0)): total += 1
    return total
