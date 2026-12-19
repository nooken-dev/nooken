extends RefCounted
## A project owns a folder and chats. Physical desks own app profiles.
## Portable desktops share app profiles while retaining their project folders.
const Apps = preload("res://desktop/linux_apps.gd")
const SINGLE_INSTANCE_APPS := ["chrome","firefox","t3"]
var db
var records: Dictionary
var selected: Dictionary

func setup(database) -> void:
    db = database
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
    return source == owner or (not source and app_owner(info.get("kind",""),owner) == "")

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

func remember(info: Dictionary, primary := true) -> bool:
    if not Apps.valid(info): return false
    var owner: String = info.get("computer","")
    if owner and not records.has(owner): return false
    var item := {"kind":info.kind,"instance":int(info.get("instance",0))}
    var list := recent(owner)
    # JSON round trips can turn the instance into a float. Compare identity
    # explicitly so reopening a profile cannot add a second Recent entry.
    for index in list.size():
        if list[index].kind != item.kind or int(list[index].instance) != item.instance: continue
        if not primary or index == 0: return false
        list.remove_at(index)
        break
    if primary: list.push_front(item)
    else: list.append(item)
    if not owner: db.settings.personal_apps = list
    return true

func folder(owner: String) -> String:
    var key := corner(owner)
    if key: return db.projects.get(key,{}).get("path","")
    if owner: return ""
    # Keep personal command lines separate from both project work and the
    # source checkout used by the developer launcher.
    var personal: String = db.root.path_join("Personal")
    if DirAccess.make_dir_recursive_absolute(personal) != OK: return ""
    return personal

func owns(info: Dictionary, key: String) -> bool:
    return Apps.running(info) and corner(info.get("computer","")) == key

# An optional user-provided label follows a numbered app slot. Website,
# document and chat titles are never copied into preferences automatically.
func profile_id(info: Dictionary) -> String:
    return JSON.stringify([info.get("computer",info.get("owner","")),info.kind,int(info.get("instance",0))])

func nickname(info: Dictionary) -> String:
    if not info.has("kind") or not db.settings.has("app_labels"): return ""
    return db.settings.app_labels.get(profile_id(info),"")

func window_title(info: Dictionary) -> String:
    var label := nickname(info)
    var app := Apps.name_of(info)
    var caption := Apps.caption(info)
    if caption and caption.nocasecmp_to(label) != 0:
        # Keep the instance number and show the release channel only once.
        var base: String = Apps.choice(info.kind)[1]
        if caption.begins_with(base + " (") and caption.ends_with(")"):
            app += caption.trim_prefix(base)
        else:
            app += "  ·  " + caption
    if label: app = label + "  ·  " + app
    return app

func name_app(info: Dictionary, text: String) -> bool:
    if not Apps.valid(info): return false
    var labels: Dictionary = db.settings.get("app_labels",{}).duplicate()
    var id := profile_id(info)
    var words := text.strip_edges().left(36)
    if words: labels[id] = words
    else: labels.erase(id)
    var settings: Dictionary = db.settings.duplicate()
    settings.app_labels = labels
    if not db.persist("settings",settings): return false
    db.settings.app_labels = labels
    return true
