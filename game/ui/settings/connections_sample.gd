extends RefCounted
## Local sample transport shared by the offline guide and native captures.
## Only these rows can change. A sample password is checked and discarded.

const INITIAL := {
    "wifi": {"available":true, "powered":true, "message":"Sample networks and saved connections", "networks":[
        {"id":"puffin-bay", "name":"Puffin Bay", "connected":true, "saved":true,
            "secure":true, "security":"WPA2", "signal":91},
        {"id":"harbor-landing", "name":"Harbor landing", "secure":true, "security":"WPA2", "signal":82},
        {"id":"lighthouse", "name":"Lighthouse", "signal":58},
        {"id":"studio-guest", "name":"Studio guest", "saved":true, "in_range":false,
            "secure":true, "security":"WPA2"},
    ]},
    "bluetooth": {"available":true, "powered":true, "message":"Sample paired and nearby accessories", "devices":[
        {"id":"02:00:00:00:00:01", "name":"Cove headphones", "connected":true, "paired":true},
        {"id":"02:00:00:00:00:02", "name":"Kitt’s keyboard", "paired":true},
        {"id":"02:00:00:00:00:03", "name":"Pebble speaker"},
        {"id":"02:00:00:00:00:04", "name":"Bay controller"},
    ]},
}

var _radios := INITIAL.duplicate(true)
var _generation := 0


func reset() -> void:
    _radios = INITIAL.duplicate(true)
    _generation += 1


func request(kind: String, args: Dictionary, reply: Callable, _progress := Callable()) -> void:
    # Sample accessories pair without a code, so no prompt is ever shown.
    _complete.call_deferred(kind, args, reply, _generation)


func _complete(kind: String, args: Dictionary, reply: Callable, generation: int) -> void:
    if not reply.is_valid(): return
    # Between capture cases a pending reply should reflect the fresh snapshot.
    var current := args if generation == _generation else {"action":"status"}
    reply.call(_operate(kind, current))


func _operate(kind: String, args: Dictionary) -> Dictionary:
    if not _radios.has(kind): return {"error":L10n.text("That sample radio is unavailable.")}
    var radio: Dictionary = _radios[kind]
    var entries: Array = radio.networks if kind == "wifi" else radio.devices
    match args.get("action"):
        "status", "scan":
            pass
        "power":
            var enabled: Variant = args.get("enabled")
            if not enabled is bool: return {"error":L10n.text("Choose a sample radio power state.")}
            radio.powered = enabled
            if not enabled:
                for entry: Dictionary in entries: entry.connected = false
        "answer":
            return {"ok":true}
        "connect", "pair", "disconnect", "forget":
            if not radio.powered: return {"error":L10n.text("The sample radio is off.")}
            var problem := _change_entry(kind, entries, args)
            if problem: return {"error":problem}
        _:
            return {"error":L10n.text("That sample radio action is unavailable.")}
    return radio.duplicate(true)


func _change_entry(kind: String, entries: Array, args: Dictionary) -> String:
    var id: Variant = args.get("id")
    var index := entries.find_custom(func(row: Dictionary) -> bool: return row.id == id)
    if index < 0: return L10n.text("That sample connection is no longer listed.")
    var entry: Dictionary = entries[index]
    var wifi := kind == "wifi"
    var known_key := "saved" if wifi else "paired"
    match args.action:
        "connect":
            if wifi:
                if not entry.get("in_range", true): return L10n.text("That sample network is out of range.")
                if entry.get("secure", false) and not entry.get("saved", false) and args.get("password") != "puffin-demo":
                    return L10n.text("Try the sample Wi-Fi password puffin-demo.")
                for row: Dictionary in entries: row.connected = false
            elif not entry.get("paired", false):
                return L10n.text("Pair with this sample accessory before connecting.")
            entry[known_key] = true
            entry.connected = true
        "pair":
            if wifi: return L10n.text("Pairing is available for sample Bluetooth accessories.")
            if entry.id == "02:00:00:00:00:04": return L10n.text("The sample controller rejected pairing.")
            entry.paired = true
            entry.connected = true
        "disconnect":
            entry.connected = false
        "forget":
            if wifi and not entry.get("in_range", true): entries.remove_at(index)
            else:
                entry[known_key] = false
                entry.connected = false
    return ""
