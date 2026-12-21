extends RefCounted
## Key assignments belong to a work corner. A physical desk can therefore be
## moved, reskinned, or rebuilt without losing the user's working shortcuts.

const Platform = preload("res://desktop/platform.gd")
const LINUX_LABELS := {"browser":"Firefox", "editor":"Mousepad", "codex":"Pip chat", "drawer":"Files"}
const FIELD := "desk_keys"
const DEFAULTS := ["resume", "browser", "editor", "codex", "board", "drawer", "projects", "bag", "find"]
const ICONS := [
    "work", "browser", "terminal", "agent", "pin", "folder", "corner", "bag",
    "find", "link", "split", "edit", "launch", "location", "file", "play",
    "camera", "note", "heart", "bookmark", "laptop", "home", "cloud", "grid",
    "spark", "build", "phone", "history", "list", "sun", "moon", "plus",
]
const HUES := ["Jade", "Sky", "Lilac", "Peach", "Honey", "Cream", "Rose", "Leaf"]
const PAINT := ["7ce0c4", "a7d8ff", "cebcfa", "ffae84", "ffda74", "fff1ce", "ffa8b3", "c2e68c"]
# Label, etched icon, keycap colour, action description.
const ACTIONS := {
    "resume": ["Resume", "work", 0, "Reopen this corner’s latest workspace."],
    "browser": ["Browser", "browser", 1, "Return to this corner’s browser tabs."],
    "editor": ["Code", "terminal", 2, "Open the project in your text editor."],
    "codex": ["Codex", "agent", 3, "Open this corner’s Codex conversation."],
    "board": ["Pinboard", "pin", 4, "Open project notes and references."],
    "drawer": ["Drawer", "folder", 5, "Browse this corner’s project files."],
    "projects": ["Corners", "corner", 7, "Choose a workspace or make a new one."],
    "bag": ["Pockets", "bag", 6, "See what you’re carrying."],
    "find": ["Find", "find", 0, "Find an object anywhere on the islands."],
    "web": ["Web set", "link", 1, "Open up to four links in fresh browser tabs."],
    "app_set": ["App set", "grid", 0, "Open this corner’s saved apps together, or set them up."],
    "split": ["Split desk", "split", 2, "Tile Firefox beside Mousepad."],
    "draft": ["Draft", "edit", 3, "Put a draft in Codex. You decide when to send."],
    "corner": ["Resume", "history", 0, "Resume a particular work corner."],
    "visit": ["Visit", "location", 7, "Travel to a computer, desk or workshop."],
    "item": ["Saved item", "file", 4, "Open a file, TV or studio device wherever it moves."],
    "t3": ["T3 Code", "launch", 2, "Choose a T3 Code window for this desk."],
    "desktop_browser": ["Web on PC", "laptop", 4, "Choose Chrome, Edge or the island browser."],
    "wechat": ["WeChat", "phone", 7, "Choose a WeChat window for this desk."],
    "native": ["Desktop IDE", "laptop", 1, "Launch this project in your desktop editor."],
    "album": ["Photos", "camera", 6, "Browse island photos and artwork."],
    "clear": ["Unassigned", "plus", 5, "Leave this key free."],
}

static func corner_for(db, item: Dictionary = {}) -> String:
    var computer: Dictionary = db.objects.get(item.get("computer", ""), {})
    var key: String = computer.get("project", item.get("project", ""))
    return key if db.projects.has(key) else db.active

# Match the destination the user sees on the phone and in Work corners.
# Existing key labels are user data, even when they match an older default.
static func default_label(action: String) -> String:
    if Platform.wayland() and LINUX_LABELS.has(action):
        return LINUX_LABELS[action]
    return ACTIONS[action][0]

static func fresh(action: String) -> Dictionary:
    var a: Array = ACTIONS[action]
    return {"action": action, "label": default_label(action), "icon": a[1], "hue": a[2]}

static func bank(project: Dictionary) -> Array:
    var stored = project.get(FIELD)
    var keys := []
    for i in 9:
        var entry = stored[i] if stored is Array and i < stored.size() else null
        if not entry is Dictionary or not ACTIONS.has(entry.get("action")):
            keys.append(fresh(DEFAULTS[i]))
            continue
        var key: Dictionary = entry.duplicate(true)
        var defs: Array = ACTIONS[key.action]
        key.label = str(key.get("label", "")).strip_edges().left(22)
        if not key.label:
            key.label = default_label(key.action)
        if not key.get("icon") in ICONS:
            key.icon = defs[1]
        if not key.get("hue") is float and not key.get("hue") is int:
            key.hue = defs[2]
        key.hue = clampi(int(key.hue), 0, HUES.size() - 1)
        keys.append(key)
    return keys

static func tint(key: Dictionary) -> Color:
    return Color(PAINT[key.hue]) if key.action != "clear" else Color("c2c7c3")
