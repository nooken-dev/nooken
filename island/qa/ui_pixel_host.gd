extends RefCounted
## Read the real Wayland panels without changing the host or recording its names.

const READS := {
    "wifi": ["status"], "bluetooth": ["status"], "controls": ["status", "summary"],
    "clock": ["status", "zones"], "accounts": ["status"], "tray": ["status"],
}

var _game: Node
var _generation := 0
var _answers := {}


func setup(app: Node) -> void:
    if not app.qa_path or DisplayServer.get_name() != "Wayland" or not app.feeds.nested:
        return
    _game = app
    _game.modules.options.system.transport = _read
    _game.modules.options.connections.request = _read


func reset() -> void:
    _generation += 1
    _answers.clear()


func wait_for(tree: SceneTree, keys: Array) -> String:
    if keys.is_empty(): return ""
    if not is_instance_valid(_game): return "Native Wayland host controls are unavailable."
    for key: Variant in keys:
        var parts := String(key).split("/")
        if parts.size() != 2 or parts[1] not in READS.get(parts[0], []):
            return "Unsupported host read %s." % key
    var deadline := Time.get_ticks_msec() + 12000
    while keys.any(func(key: String) -> bool: return not _answers.has(key)):
        if Time.get_ticks_msec() >= deadline:
            return "Host reads timed out: %s." % ", ".join(keys.filter(func(key: String) -> bool: return not _answers.has(key)))
        await tree.create_timer(.05).timeout
    for key: String in keys:
        if not _answers[key]: return "Host read %s returned an error." % key
    return ""


func _read(job: String, args: Dictionary, reply: Callable) -> void:
    var action: String = args.get("action", "")
    if action not in READS.get(job, []):
        reply.call_deferred({"error": "Host changes are disabled during UI capture."})
        return
    _game.service.request(job, args, _reply.bind(job, action, reply, _generation))


func _reply(data: Dictionary, job: String, action: String, reply: Callable, generation: int) -> void:
    if generation == _generation: _answers[job + "/" + action] = not data.has("error")
    match job:
        "wifi", "bluetooth":
            var rows: Array = data.get("networks" if job == "wifi" else "devices", [])
            for index in rows.size():
                rows[index].name = ("Network %02d" if job == "wifi" else "Accessory %02d") % (index + 1)
                rows[index].id = "00:00:00:00:00:%02X" % index
        "accounts":
            for index in data.get("users", []).size():
                var user: Dictionary = data.users[index]
                var current: bool = user.get("current", false)
                user.username = "local-user" if current else "user-%02d" % (index + 1)
                user.full_name = "Local account" if current else "Local account %02d" % (index + 1)
        "controls":
            _name_devices(data.get("outputs", []), "Audio output")
            _name_devices(data.get("inputs", []), "Audio input")
        "tray":
            for index in data.get("items", []).size():
                data.items[index].title = "Tray item %02d" % (index + 1)
    if reply.is_valid(): reply.call(data)


func _name_devices(devices: Array, label: String) -> void:
    for index in devices.size():
        devices[index].name = "%s %02d" % [label, index + 1]
