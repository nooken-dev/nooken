extends RefCounted
## Addresses live in device preferences. A prop refers only to a durable ID,
## so moving it, switching rooms or editing a host never changes its pairing.
const KINDS={"printer":"printers","hub":"hubs"}
var db
var service

func setup(database,services):
    db=database
    service=services
    # The starter U1 originally stored a slicer index. Migrate that reference
    # before any deletions can change the order. Save with the next edit.
    db.devices=db.devices.duplicate(true)
    if not db.devices.get("bindings") is Dictionary:db.devices.bindings={}
    for group in KINDS.values():
        for entry:Dictionary in db.devices[group]:
            if not entry.get("id"):entry.id=db.native.uid()
    for o:Dictionary in db.objects.values():
        if o.kind!="printer" or not o.has("printer") or db.devices.bindings.has(o.id):continue
        var n:=int(o.printer)
        db.devices.bindings[o.id]=db.devices.printers[n].id if n>=0 and n<db.devices.printers.size() else ""

func items(kind:String)->Array:
    return db.devices[KINDS[kind]]

func entry(uid:String)->Dictionary:
    if uid:
        for group in KINDS.values():
            for item:Dictionary in db.devices[group]:
                if item.id==uid:return item
    return {}

func index(uid:String)->int:
    for n in db.devices.printers.size():
        if db.devices.printers[n].id==uid:return n
    return -1

func prop_kind(prop:String)->String:
    var kind:String=db.objects.get(prop,{}).get("kind","")
    return kind if KINDS.has(kind) else ""

func linked(prop:String)->String:
    return db.devices.bindings.get(prop,"")

func attached(uid:String)->Array:
    var ids:=[]
    for prop in db.devices.bindings:
        if linked(prop)==uid and prop_kind(prop):ids.append(prop)
    return ids

func _commit(next:Dictionary)->bool:
    if not db.persist("devices",next):return false
    # Keep readings, timers and in-flight tickets together across renames
    # and reordering. An edited address or removed device loses its ticket.
    var fresh:={}
    var timers:={}
    var busy:={}
    for i in next.printers.size():
        var old:=index(next.printers[i].id)
        if old<0 or db.devices.printers[old].host!=next.printers[i].host:continue
        if service.printer_data.has(old):fresh[i]=service.printer_data[old]
        if service.printer_cooldowns.has(old):timers[i]=service.printer_cooldowns[old]
        if service.printer_busy.has(old):busy[i]=service.printer_busy[old]
    db.devices.merge(next,true)
    service.printer_data=fresh
    service.printer_cooldowns=timers
    service.printer_busy=busy
    return true

func attach(prop:String,uid:String)->bool:
    var kind:=prop_kind(prop)
    if not kind:return false
    if uid and (entry(uid).is_empty() or (index(uid)>=0)!=(kind=="printer")):return false
    var next:Dictionary=db.devices.duplicate(true)
    next.bindings[prop]=uid
    return _commit(next)

func remove(uid:String)->bool:
    if not entry(uid):return false
    var next:Dictionary=db.devices.duplicate(true)
    for group in KINDS.values():
        next[group]=next[group].filter(func(record:Dictionary):return record.id!=uid)
    for prop in next.bindings:
        if next.bindings[prop]==uid:next.bindings[prop]=""
    return _commit(next)

func save(kind:String,uid:String,label:String,address:String,prop:String)->Dictionary:
    var printer:=kind=="printer"
    label=label.strip_escapes().strip_edges()
    if not label or label.length()>48:return {"error":"Choose a name up to 48 characters long."}
    var url:=printer_host(address) if printer else dashboard(address)
    if not url:
        return {"error":"Use a private IPv4 address and optional port." if printer else "Use http:// or https:// with no login, query or fragment."}
    var key:="host" if printer else "url"
    for item:Dictionary in items(kind):
        var existing:=printer_host(item.host) if printer else dashboard(item.url)
        if item.id!=uid and existing==url:
            return {"error":"This address is already in your devices."}
    var next:Dictionary=db.devices.duplicate(true)
    var group:Array=next[KINDS[kind]]
    var fresh:=uid.is_empty()
    var value:Dictionary={}
    if fresh:
        uid=db.native.uid()
        value={"id":uid,"type":"moonraker" if printer else "dashboard"}
        group.append(value)
    else:
        for record:Dictionary in group:
            if record.id==uid:value=record
        if value.is_empty():return {"error":"This device is no longer available."}
    var changed:bool=printer and value.get(key)!=url
    value.name=label
    value[key]=url
    # Adding from an object pairs to that object. Adding from the phone
    # saves an unattached device until the player picks its place.
    if fresh and prop and prop_kind(prop)==kind:next.bindings[prop]=uid
    if not _commit(next):return {"error":"Couldn’t save your device settings."}
    return {"id":uid,"changed":changed}

static func _port(value:String)->bool:
    return value.length()<=5 and value.is_valid_int() and value.left(1) not in ["+","-"] and int(value)>0 and int(value)<65536

static func printer_host(address:String)->String:
    var pair:=address.strip_edges().split(":")
    if pair.size()>2 or (pair.size()==2 and not _port(pair[1])):return ""
    if not pair[0].is_valid_ip_address():return ""
    var parts:=pair[0].split(".")
    if parts.size()!=4:return ""
    for part in parts:
        if str(int(part))!=part:return ""
    var a:=int(parts[0])
    var b:=int(parts[1])
    if not (a==10 or a==127 or (a==172 and b>=16 and b<32) or (a==192 and b==168)):return ""
    var port:=int(pair[1]) if pair.size()==2 else 7125
    return pair[0] if port==7125 else pair[0]+":"+str(port)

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
