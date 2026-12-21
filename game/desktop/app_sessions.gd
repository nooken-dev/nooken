extends RefCounted
## Default desktop profile. The empty owner is the existing shared app data.
const Apps = preload("res://desktop/linux_apps.gd")
const SINGLE_INSTANCE_APPS := ["chrome","firefox","t3"]
const DESKTOP := "@desktop"
var db

func setup(database) -> void:
    db = database

func has_corners() -> bool:
    return false

func available(owner: String) -> bool:
    return owner.is_empty()

func for_desk(_id: String) -> String:
    return ""

func portable(_key: String) -> String:
    return ""

func preferred(_key: String) -> String:
    return ""

func select(owner: String) -> bool:
    return available(owner)

func corner(_owner: String) -> String:
    return ""

func desk_id(_owner: String) -> String:
    return ""

func linked(_owner: String) -> bool:
    return false

func saved_owners() -> Array:
    return [""]

func desks() -> Array[String]:
    return [""]

func scoped(_owner: String) -> bool:
    return false

func app_owner(_kind: String, _owner: String) -> String:
    return ""

func on_desktop(info: Dictionary, owner: String) -> bool:
    return available(owner) and available(info.get("computer",""))

func previous_chrome(_owner: String) -> String:
    return ""

func title(_owner: String) -> String:
    return "Desktop"

func description(_owner: String) -> String:
    return ""

func recent(owner: String) -> Array:
    return db.settings.get("personal_apps",[]) if available(owner) else []

func save_recent(_owner: String, list: Array) -> void:
    db.settings.personal_apps = list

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
    return "" if owner else shared_folder(db)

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
