extends RefCounted
## Physical computer profiles and the shared desktop outside computers.
const Apps = preload("res://desktop/linux_apps.gd")
const SINGLE_INSTANCE_APPS := ["chrome","firefox","t3"]
const DESKTOP := "@desktop"
var db
var records: Dictionary
var physical: Dictionary
var _unwritten := false

func setup(database) -> void:
    db = database
    records = db.settings.get_or_add("desk_sessions", {})
    physical = db.settings.get_or_add("computer_profiles", {})

func available(owner: String) -> bool:
    return owner.is_empty() or linked(owner)

func for_desk(id: String) -> String:
    var item: Dictionary = db.objects.get(id, {})
    if item.get("kind") != "computer": return ""
    if physical.has(id): return physical[id]
    var corner_key: String = item.get("project", "")
    var previous := "@desk:" + JSON.stringify([corner_key,id])
    var owner := previous if records.has(previous) else id
    if records.get(owner, {}).get("id") != id:
        owner = new_owner()
        records[owner] = {"corner":corner_key, "id":id, "recent":[]}
    physical[id] = owner
    _unwritten = true
    return owner

func new_owner() -> String:
    return "@computer:" + db.native.uid()

func persist_identities() -> bool:
    if not _unwritten: return true
    _unwritten = not db.remember()
    return not _unwritten

func select(owner: String) -> bool:
    return available(owner) and persist_identities()

func desk_id(owner: String) -> String:
    return records.get(owner, {}).get("id", "")

func linked(owner: String) -> bool:
    var id := desk_id(owner)
    return id != "" and db.objects.get(id, {}).get("kind") == "computer" and for_desk(id) == owner

func saved_owners() -> Array:
    return [""] + records.keys().filter(available)

func desks() -> Array[String]:
    var owners: Array[String] = [""]
    for item: Dictionary in db.objects.values():
        if item.kind == "computer": owners.append(for_desk(item.id))
    return owners

func scoped(owner: String) -> bool:
    return not desk_id(owner).is_empty()

func app_owner(_kind: String, owner: String) -> String:
    return owner

func on_desktop(info: Dictionary, owner: String) -> bool:
    return available(owner) and info.get("computer", "") == owner

func previous_chrome(_owner: String) -> String:
    return ""

func title(owner: String) -> String:
    if not owner: return L10n.text("Desktop")
    if not linked(owner): return L10n.text("Other computer")
    var id := desk_id(owner)
    var label: String = db.title(id)
    var matches: Array[String] = []
    for item: Dictionary in db.objects.values():
        if item.kind == "computer" and db.title(item.id) == label: matches.append(item.id)
    if matches.size() < 2: return label
    matches.sort()
    return L10n.text("Desk %d  ·  %s") % [matches.find(id)+1,label]

func description(owner: String) -> String:
    return db.location(desk_id(owner)) if linked(owner) else ""

func recent(owner: String) -> Array:
    return records.get(owner, {}).get("recent", []) if owner else db.settings.get("personal_apps", [])

func save_recent(owner: String, list: Array) -> void:
    if owner: records[owner].recent = list
    else: db.settings.personal_apps = list

func remember(info: Dictionary, primary := true) -> bool:
    if not Apps.valid(info): return false
    var owner: String = info.get("computer","")
    if not available(owner): return false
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
    save_recent(owner,list)
    return true

func folder(owner: String) -> String:
    return desk_folder(db, desk_id(owner))

func saved_windows(owner: String) -> Array:
    return records.get(owner, {}).get("open_windows", [])

func copy_profile(source: String, destination: String, copied: String) -> bool:
    if not linked(source) or not linked(destination): return false
    var id := desk_id(destination)
    var settings: Dictionary = db.settings.duplicate(true)
    var original: Dictionary = records[source]
    settings.desk_sessions[copied] = {"id":id, "corner":db.objects[id].get("project", ""),
        "recent":original.get("recent", []).duplicate(true), "open_windows":saved_windows(source).duplicate(true)}
    settings.computer_profiles[id] = copied
    for key in ["desk_browsers", "window_layouts", "desktop_workspaces", "desk_launcher_views"]:
        var entries: Dictionary = settings.get_or_add(key, {})
        if entries.has(source): entries[copied] = entries[source]
    for key in ["window_places", "app_labels"]:
        var entries: Dictionary = settings.get_or_add(key, {})
        for encoded: String in entries.keys():
            var identity = JSON.parse_string(encoded)
            if identity is Array and identity.size() == 3 and identity[0] == source:
                var copied_key := profile_id({"computer":copied, "kind":identity[1], "instance":identity[2]})
                entries[copied_key] = entries[encoded]
    var selected: Dictionary = settings.get("corner_desks", {})
    for key: String in selected:
        if selected[key] == destination: selected[key] = copied
    if not db.persist("settings", settings): return false
    # Both session providers retain references to these dictionaries.
    for key: String in settings:
        if settings[key] is Dictionary and db.settings.get(key) is Dictionary:
            db.settings[key].merge(settings[key], true)
        else: db.settings[key] = settings[key]
    return true

static func desk_folder(database, id: String) -> String:
    var key: String = database.objects.get(id, {}).get("project", "")
    var path: String = database.projects.get(key, {}).get("path", "")
    if path and DirAccess.dir_exists_absolute(preload("res://desktop/platform.gd").host_path(path)):
        return path
    return shared_folder(database)

static func shared_folder(database) -> String:
    var path: String = database.root.path_join("Personal")
    return path if DirAccess.make_dir_recursive_absolute(path) == OK else ""

# An optional user-provided label follows a numbered app slot. Website,
# document and chat titles are never copied into preferences automatically.
func profile_id(info: Dictionary) -> String:
    return JSON.stringify([info.get("computer",info.get("owner","")),info.kind,int(info.get("instance",0))])

func nickname(info: Dictionary) -> String:
    if not info.has("kind") or not db.settings.has("app_labels"): return ""
    return db.settings.app_labels.get(profile_id(info),"")

func window_title(info: Dictionary, display_number := 0) -> String:
    var label := nickname(info)
    var app := Apps.name_of(info)
    if display_number > 0:
        app = str(Apps.choice(Apps.presentation_kind(info))[1]) + " " + str(display_number)
    var caption := Apps.caption(info)
    if caption and caption.nocasecmp_to(label) != 0:
        # Keep the instance number and show the release channel only once.
        var base: String = Apps.choice(Apps.presentation_kind(info))[1]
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
