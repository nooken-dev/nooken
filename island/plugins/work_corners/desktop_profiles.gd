extends "res://desktop/app_sessions.gd"
## Physical desks own profiles. Portable desks retain project folders and use the shared browser data.
var studio
var records: Dictionary
var selected: Dictionary

func setup_for(plugin) -> void:
    studio = plugin
    setup(studio.db)
    records = db.settings.get("desk_sessions",{})
    selected = db.settings.get("corner_desks",{})
    db.settings.desk_sessions = records
    db.settings.corner_desks = selected
    # Reserve the original object IDs before a desk can be reassigned. Existing
    # installations keep their Firefox and T3 profiles, including Personal ("").
    for obj: Dictionary in db.objects.values():
        if obj.kind == "computer" and db.projects.has(obj.get("project","")):
            for_desk(obj.id)
    var browsers: Dictionary = db.settings.get("desk_browsers",{})
    if not browsers.has(""):
        var previous := {}
        for owner: String in browsers:
            if records.has(owner) and not scoped(owner) and browsers[owner] in ["chrome","firefox"]:
                previous[browsers[owner]] = true
        if previous.size() == 1: browsers[""] = previous.keys()[0]

func has_corners() -> bool:
    return true

func available(owner: String) -> bool:
    return owner.is_empty() or db.projects.has(corner(owner))

func saved_owners() -> Array:
    return [""] + records.keys().filter(available)

func desks() -> Array[String]:
    var owners: Array[String] = [""]
    for key: String in db.projects: owners.append_array(choices(key))
    return owners

func select(owner: String) -> bool:
    if not available(owner): return false
    var key := corner(owner)
    var changed: bool = key != "" and key != db.active
    if changed:
        if not studio._wake(key): return false
        if studio.app.mode: studio.app.close_all()
        db.active = key
        studio.ui.refresh_bar()
    if choose(owner) or changed: db.remember()
    return true

func _ensure(key: String, id: String) -> String:
    var owner := id
    if not id or (records.has(id) and records[id].corner != key):
        # Object IDs and project keys need not be valid paths. The Rust launcher
        # hashes this identity, leaving the original app directory untouched.
        owner = "@desk:" + JSON.stringify([key,id])
    if not records.has(owner):
        records[owner] = {"corner":key,"id":id,"recent":[]}
    return owner

func for_desk(id: String) -> String:
    var obj: Dictionary = db.objects.get(id,{})
    if obj.get("kind") != "computer": return ""
    var key: String = obj.get("project","")
    if not db.projects.has(key): key = db.active
    return _ensure(key,id)

func portable(key: String) -> String:
    return _ensure(key,"") if db.projects.has(key) else ""

func scoped(owner: String) -> bool:
    return not desk_id(owner).is_empty()

func app_owner(kind: String, owner: String) -> String:
    return "" if kind in SINGLE_INSTANCE_APPS and not scoped(owner) else owner

func on_desktop(info: Dictionary, owner: String) -> bool:
    var source: String = info.get("computer","")
    return available(owner) and (source == owner or (not source and app_owner(info.get("kind",""),owner) == ""))

func previous_chrome(owner: String) -> String:
    var candidates := records.keys().filter(func(key):
        return not scoped(key) and recent(key).any(func(item): return item.kind == "chrome" and int(item.instance) == 0))
    if owner in candidates: return owner
    return candidates[0] if candidates.size() == 1 else ""

func corner(owner: String) -> String:
    return records.get(owner,{}).get("corner","")

func desk_id(owner: String) -> String:
    return records.get(owner,{}).get("id","")

func linked(owner: String) -> bool:
    var id := desk_id(owner)
    var item: Dictionary = db.objects.get(id,{})
    return id != "" and item.get("kind") == "computer" and item.get("project","") == corner(owner)

func choices(key: String) -> Array[String]:
    var items: Array[String] = []
    for obj: Dictionary in db.objects.values():
        if obj.kind == "computer" and obj.get("project","") == key:
            items.append(for_desk(obj.id))
    items.sort_custom(func(a,b):
        var local_a: bool = db.objects[desk_id(a)].area == db.area
        var local_b: bool = db.objects[desk_id(b)].area == db.area
        if local_a != local_b: return local_a
        return a < b)
    for owner: String in records:
        if corner(owner) == key and owner not in items and (recent(owner) or selected.get(key) == owner):
            items.append(owner)
    var shared := portable(key)
    if shared and shared not in items: items.push_front(shared)
    return items

func preferred(key: String) -> String:
    var last: String = selected.get(key,"")
    if last and corner(last) == key: return last
    return choices(key)[0]

func choose(owner: String) -> bool:
    var key := corner(owner)
    if not key or selected.get(key) == owner: return false
    selected[key] = owner
    return true

func title(owner: String) -> String:
    if not owner: return "Personal"
    if not records.has(owner): return "Other computer"
    var key := corner(owner)
    var id := desk_id(owner)
    var label: String = db.projects.get(key,{}).get("name","Previous corner")
    if not id: return label + "  ·  Portable"
    if not linked(owner):
        var previous := []
        for name: String in records:
            if corner(name) == key and desk_id(name) and not linked(name): previous.append(name)
        previous.sort()
        return label + "  ·  Saved desk " + str(previous.find(owner)+1)
    label = db.title(id)
    var matches: Array[String] = []
    for obj: Dictionary in db.objects.values():
        if obj.kind == "computer" and db.title(obj.id) == label: matches.append(obj.id)
    if matches.size() < 2: return label
    matches.sort()
    return "Desk %d  ·  %s" % [matches.find(id)+1,label]

func location(owner: String) -> String:
    if not owner: return "Outside work corners"
    if not desk_id(owner): return "No physical computer needed"
    if not linked(owner): return "Previous computer profile"
    return db.location(desk_id(owner))

func description(owner: String) -> String:
    var key := corner(owner)
    if not key: return location(owner)
    var label: String = db.projects.get(key,{}).get("name","")
    var name := title(owner)
    if name.begins_with(label) or name.ends_with("  ·  "+label): return location(owner)
    return label + "  ·  " + location(owner)

func recent(owner: String) -> Array:
    if not owner: return db.settings.get("personal_apps",[])
    return records.get(owner,{}).get("recent",[])

func save_recent(owner: String, list: Array) -> void:
    if owner: records[owner].recent = list
    else: super.save_recent(owner,list)

func folder(owner: String) -> String:
    if owner: return db.projects.get(corner(owner),{}).get("path","")
    return super.folder(owner)

func owns(info: Dictionary, key: String) -> bool:
    return Apps.running(info) and corner(info.get("computer","")) == key
