extends RefCounted
## The two shortcut groups share one list of actions. Saves contain stable
## action IDs, never labels, commands, window tokens or textures.
const U := preload("res://ui/paint.gd")
const Config := U.Config
const Apps := preload("res://desktop/linux_apps.gd")
const PREFERENCES := "preferences.hud_shortcuts"
const EDIT_HINT := "\nRight-click to edit HUD shortcuts"
const COLUMNS := {"top":4, "bottom":6}
const NAMES := {"launcher":"HudLauncher", "system_panel":"HudSystemTray", "t3":"HudT3"}
const KEYS := {"bag":"I", "build":"B", "camera":"C", "projects":"M", "islands":"T"}
const TIPS := {"help":"Controls and shortcuts    F1", "launcher":"Launcher    Super + Space",
    "camera":"Take a picture    C", "system_panel":"System tray and controls", "t3":"T3 Code    Ctrl + T",
    "codex":"Pip chat    Ctrl + J", "app_library":"All apps", "build":"Arrange and build    B"}
var app
var ui
var actions := {}
var pins := {}
var _top: VBoxContainer
var _bottom: VBoxContainer
var _first_row: HBoxContainer
var _overflow: HBoxContainer
var _overflow_rows := 0
var _revision := -1
var _buttons: Dictionary[String, Button] = {}


func setup(controller) -> void:
    app = controller
    ui = app.ui
    _top = U.col(ui.play_top, ui.SHORTCUT_GAP)
    _top.name = "HudTop"
    _bottom = U.col(ui.play_bottom, ui.SHORTCUT_GAP)
    _bottom.name = "HudBottom"
    ui.play.resized.connect(func(): relayout.call_deferred())


func start() -> void:
    if app.feeds.nested: app.modules.app_library.indexed.connect(_catalog)
    _catalog()
    Config.watch(ui,[PREFERENCES,"profile"],_load_pins)
    ui.refresh_keys()


func defaults() -> Dictionary:
    return read_pins(null)


func _default_pins() -> Dictionary:
    var bottom := ["camera","tuner","codex","app_library" if OS.get_name() == "macOS" else "t3"]
    if app.feeds.nested:
        bottom.push_front("launcher")
        if app.modules.options.system.supported(): bottom.push_front("system_panel")
    return {"top":["help","visor","bag","build"], "bottom":bottom}


func _catalog() -> void:
    if _revision == Apps.revision: return
    _revision = Apps.revision
    actions = {
        "help":["Controls","help"], "bag":["Pockets","bag"],
        "build":["Build","build"], "camera":["Camera","camera"], "tuner":["Cove Radio","radio"],
        "codex":["Pip chat" if app.feeds.nested else "Codex","agent"], "t3":["T3 Code","t3"],
        "album":["Album","album"], "style":["Outfits","style"],
        "settings":["Settings","settings"], "devices":["Devices","devices"], "connections":["Wi-Fi & Bluetooth","wifi"],
        "projects":["Work corners","work"], "islands":["Islands","location"], "media":["Now playing","note"]
    }
    if app.modules.options.system.supported(): actions.system_panel = ["System tray","sliders"]
    if app.feeds.nested:
        actions.t3[1] = "app_t3"
        actions.launcher = ["Launcher","launcher"]
        actions.quick_find = ["Quick find","find"]
        actions.app_library = ["All apps","all_apps"]
        for entry: Array in Apps.entries():
            if entry[0] != "t3": actions["app_" + entry[0]] = [entry[1],entry[2]]
    else:
        actions.browser = ["Browser","browser"]
        actions.editor = ["Code","editor"]
        actions.search = ["Locate","find"]
        if OS.get_name() == "macOS":
            actions.app_library = ["Mac apps","all_apps"]
            actions.mac_claude = ["Claude Code","claude"]
            actions.mac_claude_chat = ["Claude Chats","claude"]
    for entries in app.plugins.call_hook(&"hud_actions"):
        if entries is Dictionary: actions.merge(entries)
    _load_pins()


func refresh_plugins() -> void:
    _revision = -1
    _catalog()


func _load_pins() -> void:
    pins = read_pins(app.db.settings.get("hud_shortcuts"))
    rebuild()
    if app.mode == "hud_shortcuts": app.modules.options.shortcut_editor.refresh()


func read_pins(saved: Variant) -> Dictionary:
    var fallback := _default_pins()
    var result := {"top":[], "bottom":[]}
    for corner: String in result:
        var key := corner
        if corner == "bottom":
            if app.feeds.nested: key = "bottom_wayland"
            elif OS.get_name() == "macOS": key = "bottom_macos"
        var saved_ids: Variant = saved.get(corner) if saved is Dictionary else null
        var prior := {key:saved_ids} if saved_ids is Array else {}
        var ids: Array = Config.preferred(prior,PREFERENCES,key,fallback[corner])
        for id in ids:
            if result[corner].size() >= capacity(corner): break
            if id is String and actions.has(id) and id not in result.top and id not in result.bottom:
                result[corner].append(id)
    return result


func capacity(corner: String) -> int:
    return COLUMNS[corner] * 4


func save() -> void:
    app.db.settings.hud_shortcuts = pins.duplicate(true)
    app.db.remember()
    pins = read_pins(app.db.settings.hud_shortcuts)
    rebuild()


func rebuild() -> void:
    _buttons.clear()
    ui.pocket_btn = null
    _group(_bottom, "bottom")
    _group(_top, "top")
    _position_top()
    U.anchor(_bottom,Control.PRESET_BOTTOM_RIGHT,Vector2.ZERO,Vector2.ONE * -ui.EDGE_MARGIN)

func button_for(id: String) -> Button:
    return _buttons.get(id)


func relayout() -> void:
    if pins.is_empty(): return
    if _overflow and _overflow_rows != _rows_down(): _group(_top, "top")
    _position_top()


func _position_top() -> void:
    var margin: float = ui.EDGE_MARGIN
    U.anchor(_top,Control.PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-margin,margin))
    var y := margin
    var x := -margin
    var gap := _top.get_theme_constant("separation")
    if _first_row: y += _first_row.get_combined_minimum_size().y + gap
    if _overflow: x -= _overflow.get_combined_minimum_size().x + gap
    U.anchor(app.modules.options._fps,Control.PRESET_TOP_RIGHT,Vector2(66,25),Vector2(x,y))
    ui.arrange_hud()


func _compact_side() -> int:
    return Config.integer("ui.hud","compact_shortcut_size_px",40,34,70)


func _rows_down() -> int:
    var step := U.control_size(maxi(ui.shortcut_side(),_compact_side())) + _top.get_theme_constant("separation")
    var height: float = ui.play.size.y - _bottom.get_combined_minimum_size().y - ui.dock_clearance() - 3. * ui.EDGE_MARGIN
    return maxi(1,floori(height / step) - 1)


func _group(box: VBoxContainer, corner: String) -> void:
    U.clear(box)
    var ids: Array = ui.tutorial.shortcuts(corner) if ui.teaching() else pins[corner]
    ui._reveal(box, not ids.is_empty())
    var top := corner == "top"
    var columns: int = COLUMNS[corner]
    var gap: int = ui.SHORTCUT_GAP
    if top:
        _first_row = null
        _overflow = null
        _overflow_rows = _rows_down()
    var group: BoxContainer
    for index in ids.size():
        if top and index >= columns:
            if not _overflow: _overflow = U.row(box,gap,BoxContainer.ALIGNMENT_END)
            if (index - columns) % _overflow_rows == 0:
                group = U.col(_overflow,gap)
                _overflow.move_child(group,0)
        elif index % columns == 0:
            group = U.row(box,gap,BoxContainer.ALIGNMENT_END)
            if top: _first_row = group
        _build_button(group,corner,ids[index],top)


func _build_button(group: BoxContainer, corner: String, id: String, top: bool) -> void:
    var title: String = actions[id][0]
    var icon: String = actions[id][1]
    var action := _activate.bind(id)
    var compact_size := _compact_side()
    var slot: Control = ui.play_motion.slot(group)
    if group is VBoxContainer: slot.size_flags_horizontal = Control.SIZE_SHRINK_END
    var button: Button
    if id == "system_panel":
        button = U.round_btn(slot,icon,title,action,compact_size,U.PINE,U.WHITE)
    elif id in ["launcher","help"]:
        button = U.round_btn(slot,icon,title,action,compact_size,U.PAPER,U.PINE)
        ui._style_shortcut(button,U.PAPER,14)
    elif top:
        var key: String = ui.key_hint(id,actions[id][2] if actions[id].size() > 2 else KEYS.get(id,""))
        button = ui._shortcut(slot,icon,key if key.length()<=3 else "",action,title)
    else:
        button = U.button(slot,"",action,U.PAPER,U.DARK,"",compact_size,0,13)
        var side := U.control_size(compact_size)
        var icon_size := minf(side - 8.,Config.integer("ui.hud","compact_shortcut_icon_size_px",28,20,62))
        button.custom_minimum_size.x = side
        ui._style_shortcut(button,U.PAPER,13)
        var picture := U.texture(button,null,icon_size)
        U.bind_appearance(picture,^"texture",ui.badge.bind(icon,true))
        picture.name = "ShortcutIcon"
        U.anchor(picture,Control.PRESET_CENTER,Vector2.ONE * icon_size)
    button.name = NAMES.get(id,"Hud_" + id)
    button.accessibility_name = TIPS.get(id,title)
    if app.monitors.workspace and app.monitors.workspace.keys.bindings:
        var binding: String = ui.key_hint(id,"")
        button.accessibility_name = title + ("    " + binding if binding else "")
    button.tooltip_text = button.accessibility_name + EDIT_HINT
    button.gui_input.connect(_edit.bind(corner,id))
    _buttons[id] = button
    if id == "bag": ui.pocket_btn = button
    app.plugins.call_hook(&"hud_shortcut_built", [id, button])


func _edit(event: InputEvent, corner: String, id: String) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
        app.consume()
        app.open("hud_shortcuts",{"corner":corner,"shortcut":id})


func _activate(id: String) -> void:
    if true in app.plugins.call_hook(&"hud_action", [id]): return
    if id == "mac_claude": app.open("claude")
    elif id == "mac_claude_chat": app.open("claude_chats")
    elif id == "codex": app.open("pip_chat")
    elif id == "launcher": app.monitors.workspace.palette.open()
    elif id.begins_with("app_") and id != "app_library":
        app.open("linux_app",{"kind":id.trim_prefix("app_")})
    else: app.open(id)
