extends RefCounted
## Disposable replies in the native `home` job's normalized response format.

const PLUGIN := "puffin.home_assistant"
const SITE := "puffin-home-sample"
const ADDRESS := "https://home-assistant.invalid"
const SAMPLE_INPUT := "puffin-demo-home"
const LINK_DEVICE := "light.pier"
const LEVEL_DEVICE := "light.desk"
const INITIAL := {
    LINK_DEVICE: {"entity":LINK_DEVICE, "name":"Pier lantern", "kind":"light", "state":"on",
        "level":100, "step":1, "adjustable":false},
    LEVEL_DEVICE: {"entity":LEVEL_DEVICE, "name":"Reading nook", "kind":"light", "state":"on",
        "level":60, "step":1, "adjustable":true},
    "light.salt": {"entity":"light.salt", "name":"Salt lamp", "kind":"light", "state":"unavailable",
        "level":0, "step":1, "adjustable":false},
    "fan.bay": {"entity":"fan.bay", "name":"Studio fan", "kind":"fan", "state":"on",
        "level":50, "step":25, "adjustable":true},
}

var _game: Node
var _generation := 0
var _paired := false
var _devices := INITIAL.duplicate(true)


func setup(game: Node) -> void:
    _game = game
    reset()


func reset(paired := false) -> bool:
    _generation += 1
    _paired = paired
    _devices = INITIAL.duplicate(true)
    if not is_instance_valid(_game): return false
    var panel: Node = _game.plugins.plugin(PLUGIN)
    if not is_instance_valid(panel): return false
    panel.transport = _request
    panel.clock_source = _clock
    panel._finished({"paired":false}, "status", "")
    if paired:
        panel._finished(_snapshot(), "status", "")
        if _game.db.objects.has("shore_light"):
            panel.links["shore_light"] = LEVEL_DEVICE
            panel._sync()
    return true


func _request(args: Dictionary, reply: Callable) -> void:
    # Normalize before deferring the callback. The pending reply has no input values.
    _deliver.call_deferred(_respond(args), reply, _generation)


func _deliver(data: Dictionary, reply: Callable, generation: int) -> void:
    if generation == _generation and reply.is_valid(): reply.call(data)


func _clock() -> String:
    return "14:23:00"


func _snapshot() -> Dictionary:
    return {"paired":true, "site":SITE, "url":ADDRESS, "devices":_devices.values().duplicate(true)}


func _respond(args: Dictionary) -> Dictionary:
    var op: String = args.get("op", "")
    match op:
        "status":
            return {"paired":true, "site":SITE, "url":ADDRESS} if _paired else {"paired":false}
        "pair":
            if args.get("url") != ADDRESS: return {"error":"Use the sample server address."}
            if args.get("token") != SAMPLE_INPUT: return {"error":"The sample token was rejected."}
            _paired = true
            return _snapshot()
        "forget":
            _paired = false
            return {"paired":false}
    if not _paired or args.get("site") != SITE: return {"error":"Choose a sample Home Assistant connection."}
    if op == "refresh": return _snapshot()
    if op not in ["read", "control"]: return {"error":"Unknown sample Home Assistant action."}
    var entity: String = args.get("entity", "")
    if not _devices.has(entity): return {"error":"That sample device is unavailable."}
    var device: Dictionary = _devices[entity]
    if op == "control":
        var problem := _control(device, args)
        if problem: return {"error":problem}
    return {"paired":true, "site":SITE, "device":device.duplicate(true)}


func _control(device: Dictionary, args: Dictionary) -> String:
    if device.state == "unavailable": return "That sample device is unavailable."
    match args.get("action"):
        "off":
            device.state = "off"
            device.level = 0
        "on":
            device.state = "on"
            device.level = 100
        "level":
            var level: Variant = args.get("level")
            if not device.adjustable or not level is int or level < device.step or level > 100 or level % device.step != 0:
                return "Choose a supported sample device level."
            device.state = "on"
            device.level = level
        _:
            return "Unknown sample device control."
    return ""
