extends RefCounted
## One set of names for the launcher, picker, dock, saved windows and search.
const Icons := preload("res://desktop/app_icons.gd")
const SHORTCUTS := [
    ["firefox", "Firefox"], ["chrome", "Chrome"],
    ["nautilus", "Files"], ["t3", "T3 Code"],
    ["codex", "Codex CLI"], ["opencode", "OpenCode"],
    ["claude", "Claude Code"],
    ["calculator", "Calculator"], ["editor", "Mousepad"],
    ["terminal", "Terminal"], ["animation", "Fishbowl"]
]
const TERMS := {
    "firefox":"mozilla browser browsers internet web tabs websites research",
    "chrome":"google chrome browser browsers internet web tabs websites research chromium",
    "nautilus":"gnome finder folders file manager explorer documents directories",
    "editor":"editor text code notes",
    "terminal":"console shell command line linux",
    "calculator":"calc maths",
    "t3":"t3code agent coding chat conversations prompts developer",
    "codex":"agent coding prompt terminal chat command line",
    "claude":"anthropic agent coding terminal cli resume threads history skills mcp",
    "opencode":"agent coding prompt terminal chat open code",
    "animation":"gtk demo"
}
# Key by the launch registry ID, never a window title or the order jobs arrive.
const AGENTS := {
    "t3":{"model":"rabbit", "tint":1},
    "claude":{"model":"puffin", "tint":2},
    "opencode":{"model":"red_panda", "tint":2},
    "codex":{"model":"fox", "tint":3}
}
const FOLDER_APPS := ["terminal","codex","opencode","claude","editor"]

# Desktop commands never leave the native launch registry. The game only
# knows stable IDs, searchable names and small, normalized icons.
static var revision := 0
static var _installed := {}
static var _textures := {}
static var _labels := {}
static var _shortcut_icons := {}
static var _stock: Array = []
static var default_browser := ""

static func desktop_id(kind: String) -> bool:
    return kind.length() == 36 and kind.begins_with("xdg-") and kind.substr(4).is_valid_hex_number(false)

static func update(rows: Array, icons: Dictionary = {}, stock: Array = [], browser_kind := "") -> void:
    var current := {}
    for item: Dictionary in rows:
        var kind: String = item.get("kind","")
        if not TERMS.has(kind) and not desktop_id(kind): continue
        if not item.get("name",""): continue
        current[kind] = item
        _labels[kind] = item.name
    if current == _installed and icons == _shortcut_icons and stock == _stock and browser_kind == default_browser: return
    for key in _textures.keys():
        if _icon_data(key,current,icons) != _icon_data(key,_installed,_shortcut_icons):
            _textures.erase(key)
    _installed = current
    _shortcut_icons = icons
    _stock = stock
    default_browser = browser_kind
    revision += 1

static func available(kind: String) -> bool:
    return _installed.has(kind) or kind in _stock

static func browser(kind: String) -> bool:
    return kind in ["firefox", "chrome"] or _installed.get(kind, {}).get("browser", false)

static func browsers() -> Array:
    return entries().filter(func(item): return browser(item[0])).map(func(item): return item[0])

static func shortcuts() -> Array:
    var result := []
    for item in SHORTCUTS:
        if available(item[0]): result.append([item[0],item[1],"app_"+item[0]])
    return result

static func entries() -> Array:
    var result := shortcuts()
    for kind: String in _installed:
        if desktop_id(kind): result.append(choice(kind))
    return result

static func choice(kind: String) -> Array:
    if kind == "default_app": return [kind,"Default app","app_default_app"]
    for item in SHORTCUTS:
        if item[0] == kind: return [kind,item[1],"app_"+kind]
    if desktop_id(kind): return [kind,_labels.get(kind,"Linux app"),"app_"+kind]
    return [kind,kind.capitalize(),"app_"+kind]

static func display_name(kind: String) -> String:
    return "Google Chrome" if kind == "chrome" else choice(kind)[1]

static func uses_native_icon(key: String) -> bool:
    return key.begins_with("app_") or key in ["chrome", "nautilus"] or desktop_id(key)

static func refresh_icons() -> void:
    if Icons.refresh(): revision += 1

static func custom_icon(key: String) -> Texture2D:
    var kind := key.trim_prefix("app_")
    return Icons.texture([kind, display_name(kind)])


static func icon(key: String) -> Texture2D:
    var custom := custom_icon(key)
    return custom if custom else native_icon(key)

static func _icon_data(kind: String, rows: Dictionary, icons: Dictionary) -> String:
    var image: String = rows.get(kind,{}).get("icon","")
    return image if image else icons.get(kind,"")

static func native_icon(key: String) -> Texture2D:
    key = key.trim_prefix("app_")
    if _textures.has(key): return _textures[key]
    var encoded := _icon_data(key,_installed,_shortcut_icons)
    if not encoded and key in ["codex","opencode","claude"]: return native_icon("terminal")
    var png := PackedByteArray()
    if encoded and encoded.length() <= 65536:
        png = Marshalls.base64_to_raw(encoded)
    if not png.is_empty():
        var image := Image.new()
        if image.load_png_from_buffer(png) == OK and image.get_width() <= 128 and image.get_height() <= 128:
            _textures[key] = Icons.centered(image)
            return _textures[key]
    return null

static func icon_fallback(key: String) -> String:
    key = key.trim_prefix("app_")
    if key == "nautilus": return "folder"
    if key == "default_app": return "file"
    if key in ["terminal","codex","opencode","claude"]: return "terminal"
    return "grid"

static func file_manager() -> String:
    for kind: String in _installed:
        if _installed[kind].get("file_manager",false): return kind
    return ""


static func matches(query: String) -> Array:
    var words := query.strip_edges().to_lower().split(" ",false)
    var result := []
    for item in entries():
        var terms := keywords({"kind":item[0]}).to_lower()
        if Array(words).all(func(word):return word in terms): result.append(item)
    result.sort_custom(func(a,b):return display_name(a[0]).naturalnocasecmp_to(display_name(b[0])) < 0)
    return result

static func presentation_kind(info: Dictionary) -> String:
    return info.get("app_kind", info.get("kind", ""))

static func kind_for_window(app_id: String) -> String:
    var name := app_id.to_lower().trim_suffix(".desktop")
    for kind: String in _installed:
        for window_id: String in _installed[kind].get("window_ids", []):
            if name == window_id.to_lower(): return kind
    var alias := name.get_extension() if "." in name else name
    return alias if TERMS.has(alias) else ""

# A profile can own several windows. Its slot is useful for search and
# identifying saved profiles, but is not part of a window's display name.
static func name_of(info: Dictionary) -> String:
    return choice(presentation_kind(info))[1]

# Keep the useful part of a live window title. Preserve the full original
# for search, including executable names and application-specific suffixes.
static func caption(info: Dictionary) -> String:
    var text: String = info.get("title","").strip_edges()
    if not text: return ""
    match presentation_kind(info):
        "firefox": text = text.trim_suffix(" — Mozilla Firefox")
        "chrome": text = text.trim_suffix(" - Google Chrome")
        "editor":
            text = text.trim_suffix(" - Mousepad")
            if info.kind == "default_app" and text.is_absolute_path(): text = text.get_file()
        # The app's name is already in front, so "Tasks · Notes" from Notes reads "Tasks".
        _: text = text.trim_suffix(" · " + str(choice(presentation_kind(info))[1]))
    if text.nocasecmp_to(info.get("exe","")) == 0 or text.nocasecmp_to(choice(presentation_kind(info))[1]) == 0: return ""
    if text.to_lower() in ["galculator","xfce4-terminal","mozilla firefox"]: return ""
    return text.left(180)

static func valid(info: Dictionary) -> bool:
    return available(info.get("kind","")) and int(info.get("instance",0)) >= 0

static func keywords(info: Dictionary) -> String:
    var kind: String = info.get("kind","")
    var terms := "%s %s %s %s" % [name_of(info),"" if desktop_id(kind) else kind,TERMS.get(kind,""),_installed.get(kind,{}).get("terms","")]
    terms += " app apps applications"
    if browser(kind): terms += " browser web websites internet"
    if info.kind in AGENTS: terms += " agents chats workers"
    if info.has("instance"): terms += " profile "+str(int(info.instance)+1)
    return terms

# A query like "Desk 2 Firefox 1" must not match Firefox 2 on Desk 1.
# Leave years and other title words to the regular substring search.
static func numbers_match(info: Dictionary, words: PackedStringArray) -> bool:
    for i in range(1,words.size()):
        if not words[i].is_valid_int(): continue
        var previous := words[i-1]
        var number := int(words[i])
        if previous == "desk":
            var line: String = info.get("detail","").to_lower()
            if "desk "+words[i]+" " not in line+" ": return false
        elif previous in ["profile","firefox","chrome","browser","files","nautilus","mousepad","editor","calculator","terminal","opencode","codex","claude","cli","t3","fishbowl"] and number >= 1:
            # A real title such as "Report 2026" is searchable even when
            # the query starts with the app name. "profile" stays explicit.
            if previous != "profile" and words[i] in str(info.get("title","")).split(" ",false): continue
            if int(info.instance)+1 != number: return false
    return true

static func running(info: Dictionary) -> bool:
    return info.get("state","") in ["live","starting"]

static func status(info: Dictionary, attached: bool) -> String:
    if not attached: return "Detached"
    if info.get("suspended",false) or info.get("minimized",false): return "Minimized"
    return "Starting" if info.get("state") == "starting" else "Open"
