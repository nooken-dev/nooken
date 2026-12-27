extends RefCounted
## Provide local sample replies in the CLI format consumed by the Tailscale client.

const ID := "nooken.tailscale"
const PREFS := {"accept-dns":true, "accept-routes":true, "shields-up":false,
    "ssh":false, "exit-node-allow-lan-access":false, "advertise-exit-node":false,
    "auto-update":true, "exit-node":"", "hostname":"harbor"}
const HOME := {"ID":"harbor", "HostName":"Harbor", "DNSName":"harbor.example.invalid.",
    "OS":"linux", "TailscaleIPs":["192.0.2.5", "2001:db8::5"], "Online":true}
const PEERS := {
    "boathouse":{"ID":"boathouse", "HostName":"Boathouse", "DNSName":"boathouse.example.invalid.",
        "OS":"linux", "TailscaleIPs":["2001:db8::6"], "Online":true, "ExitNodeOption":true},
    "lighthouse":{"ID":"lighthouse", "HostName":"Lighthouse", "DNSName":"lighthouse.example.invalid.",
        "OS":"iOS", "TailscaleIPs":["192.0.2.7"], "Online":false},
}

var _manager: Node
var _client: Node
var _pending := {}
var _sequence := 0
var _running := true
var _preferences := PREFS.duplicate()


func setup(manager: Node) -> void:
    _manager = manager
    manager.changed.connect(_bind)
    _bind()


func reset() -> void:
    _pending.clear()
    _running = true
    _preferences = PREFS.duplicate()
    if is_instance_valid(_client):
        _client.use_preview_service(self)
        _client.refresh()


func _bind() -> void:
    var plugin: Node = _manager.plugin(ID)
    if not plugin or plugin.client == _client: return
    _client = plugin.client
    reset()


func request(job: String, params: Dictionary, reply: Callable) -> int:
    _sequence += 1
    var id := _sequence
    _pending[id] = reply
    _finish.call_deferred(id, job, params.get("args", PackedStringArray()))
    return id


func cancel(id: int) -> void:
    _pending.erase(id)


func _finish(id: int, job: String, args: PackedStringArray) -> void:
    if not _pending.has(id): return
    var reply: Callable = _pending[id]
    _pending.erase(id)
    var result := _respond(args) if job == "tailscale_cli" else {"error":"Unknown preview request."}
    if reply.is_valid(): reply.call(result)


func _respond(args: PackedStringArray) -> Dictionary:
    if args == PackedStringArray(["status", "--json"]):
        var local := HOME.duplicate()
        local.HostName = _preferences.hostname if _preferences.hostname else HOME.HostName
        local.Online = _running
        var exit := "boathouse" if _preferences["exit-node"] else ""
        return _json({"BackendState":"Running" if _running else "Stopped", "Self":local, "Peer":PEERS,
            "CurrentTailnet":{"Name":"example.invalid"}, "ExitNodeStatus":{"ID":exit}})
    if args == PackedStringArray(["get", "--json"]):
        return _json(_preferences)
    if args == PackedStringArray(["down"]) or args == PackedStringArray(["up", "--timeout=5s"]):
        _running = args[0] == "up"
        return _json({})
    if args.size() == 2 and args[0] == "set" and args[1].begins_with("--") and "=" in args[1]:
        var parts := args[1].trim_prefix("--").split("=", true, 1)
        if _preferences.has(parts[0]):
            _preferences[parts[0]] = parts[1] == "true" if PREFS[parts[0]] is bool else parts[1]
            return _json({})
    return {"code":1, "out":"", "err":"This action requires the installed game."}


func _json(data: Dictionary) -> Dictionary:
    return {"code":0, "out":JSON.stringify(data), "err":""}
