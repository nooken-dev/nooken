extends RefCounted
## Addresses live in device preferences. A prop refers only to a durable ID.
signal changed
var db
var kinds: Array[String] = []
var sources: Dictionary[String, Dictionary] = {}


func setup(database) -> void:
    db = database
    if not db.devices.get("bindings") is Dictionary: db.devices.bindings = {}


func register(kind: String, source: Dictionary) -> void:
    kinds.push_front(kind)
    sources[kind] = source
    for entry: Dictionary in items(kind):
        if not entry.get("id"): entry.id = db.native.uid()


func unregister(kind: String) -> void:
    kinds.erase(kind)
    sources.erase(kind)


func items(kind: String) -> Array:
    return db.devices[sources[kind].group] if sources.has(kind) else []


func kind_for(uid: String) -> String:
    if uid:
        for kind: String in kinds:
            for record: Dictionary in items(kind):
                if record.id == uid: return kind
    return ""


func entry(uid: String) -> Dictionary:
    for record: Dictionary in items(kind_for(uid)):
        if record.id == uid: return record
    return {}


func prop_kind(prop: String) -> String:
    var kind: String = db.objects.get(prop, {}).get("kind", "")
    return kind if sources.has(kind) else ""


func linked(prop: String) -> String:
    return db.devices.bindings.get(prop, "")


func attached(uid: String) -> Array:
    var ids := []
    for prop: String in db.devices.bindings:
        if linked(prop) == uid and prop_kind(prop): ids.append(prop)
    return ids


func _commit(next: Dictionary) -> bool:
    if not db.persist("devices", next): return false
    db.devices = next
    changed.emit()
    return true


func attach(prop: String, uid: String) -> bool:
    var kind := prop_kind(prop)
    if not kind or (uid and kind_for(uid) != kind): return false
    var next: Dictionary = db.devices.duplicate(true)
    next.bindings[prop] = uid
    return _commit(next)


func remove(uid: String) -> bool:
    var kind := kind_for(uid)
    if not kind: return false
    var next: Dictionary = db.devices.duplicate(true)
    var group: String = sources[kind].group
    next[group] = next[group].filter(func(record: Dictionary): return record.id != uid)
    for prop: String in next.bindings:
        if next.bindings[prop] == uid: next.bindings[prop] = ""
    return _commit(next)


func save(kind: String, uid: String, label: String, address: String, prop: String) -> Dictionary:
    var source: Dictionary = sources.get(kind, {})
    if source.is_empty(): return {"error": L10n.text("This device type is unavailable.")}
    if uid.is_empty() and not source.has("pair"): return {"error": L10n.text("Choose an existing device.")}
    label = label.strip_escapes().strip_edges()
    if not label or label.length() > 48: return {"error": L10n.text("Choose a name up to 48 characters long.")}
    var url: String = source.validate.call(address)
    if not url: return {"error": source.address_error}
    var key: String = source.address_field
    for record: Dictionary in items(kind):
        var existing: String = source.validate.call(record[key])
        if record.id != uid and existing == url: return {"error": L10n.text("This address is already in your devices.")}
    var next: Dictionary = db.devices.duplicate(true)
    var group: Array = next[source.group]
    var fresh := uid.is_empty()
    var value := {}
    if fresh:
        uid = db.native.uid()
        value = {"id": uid, "type": source.type}
        group.append(value)
    else:
        for record: Dictionary in group:
            if record.id == uid: value = record
        if value.is_empty(): return {"error": L10n.text("This device is no longer available.")}
    var changed_address: bool = value.get(key) != url
    value.name = label
    value[key] = url
    if fresh and prop and prop_kind(prop) == kind: next.bindings[prop] = uid
    if not _commit(next): return {"error": L10n.text("Couldn’t save your device settings.")}
    return {"id": uid, "changed": changed_address}


static func _port(value:String)->bool:
    return value.length()<=5 and value.is_valid_int() and value.left(1) not in ["+","-"] and int(value)>0 and int(value)<65536

static func dashboard(address:String)->String:
    # These are plain launch links, never a place for login data or tokens.
    # Leave sign-in to the embedded browser. No request is sent while pairing.
    var value:=address.strip_edges()
    var scheme:=value.get_slice("://",0).to_lower()
    if not scheme in ["http","https"] or not "://" in value or value.length()>1024:return ""
    var decoded:=value.uri_decode()
    if decoded.strip_escapes()!=decoded or " " in value:return ""
    for bad in ["@", "?", "#", "\\", "=", ";"]:
        if bad in decoded:return ""
    var location:=value.substr(scheme.length()+3)
    var authority:=location.get_slice("/",0)
    if authority.is_empty():return ""
    var host:=authority.get_slice(":",0)
    if authority.begins_with("["):
        var end:=authority.find("]")
        if end<2 or not ":" in authority.substr(1,end-1) or not authority.substr(1,end-1).is_valid_ip_address():return ""
        host=authority.left(end+1)
    else:
        if host.length()>253:return ""
        if host.replace(".","").is_valid_int() and not host.is_valid_ip_address():return ""
        for label in host.split("."):
            if label.is_empty() or label.length()>63 or label.begins_with("-") or label.ends_with("-"):return ""
            for character in label.to_lower():
                if not character in "abcdefghijklmnopqrstuvwxyz0123456789-":return ""
    var port:=authority.substr(host.length())
    if port and (not port.begins_with(":") or not _port(port.substr(1))):return ""
    var path:=location.substr(authority.length())
    return scheme+"://"+authority.to_lower()+(path if path else "/")
