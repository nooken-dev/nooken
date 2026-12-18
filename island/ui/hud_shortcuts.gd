extends RefCounted
## The two shortcut groups share one list of actions. Saves contain stable
## action IDs, never labels, commands, window tokens or textures.
const U := preload("res://ui/paint.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const EDIT_HINT := "\nRight-click to edit HUD shortcuts"
const COLUMNS := {"top":4, "bottom":6}
const NAMES := {"visor":"ToggleVisor", "launcher":"HudLauncher", "system_panel":"HudSystemTray", "t3":"HudT3"}
const KEYS := {"visor":"V", "bag":"I", "build":"B", "camera":"C", "watch":"H", "projects":"M", "islands":"T"}
const TIPS := {"help":"Controls and shortcuts    F1", "launcher":"Launcher    Super + Space",
    "camera":"Take a picture    C", "system_panel":"System tray and controls", "t3":"T3 Code    Ctrl + T",
    "codex":"Pip chat    Ctrl + J", "app_library":"All apps", "build":"Arrange and build    B"}
var app
var ui
var actions := {}
var pins := {}
var _top: VBoxContainer
var _bottom: VBoxContainer
var _revision := -1


func setup(controller) -> void:
    app = controller
    ui = app.ui
    _top = U.col(ui.play, 12)
    _top.name = "HudTop"
    _bottom = U.col(ui.play, 11)
    _bottom.name = "HudBottom"
    # Installed app IDs and platform-specific panels resolve during startup.
    app.started.connect(_start)


func _start() -> void:
    if app.feeds.nested:
        app.modules.app_library.indexed.connect(_catalog)
        app.monitors.workspace.dock.visibility_changed.connect(position_top)
    _catalog()
    ui.refresh_keys()


func defaults() -> Dictionary:
    var bottom := ["camera","tuner","codex","app_library" if OS.get_name() == "macOS" else "t3"]
    if app.feeds.nested:
        bottom.push_front("launcher")
        if app.modules.options.system.supported(): bottom.push_front("system_panel")
    return {"top":["help","visor","bag","build"], "bottom":bottom}


func _catalog() -> void:
    if _revision == Apps.revision: return
    _revision = Apps.revision
    actions = {
        "help":["Controls","help"], "visor":["VR headset","visor"], "bag":["Pockets","bag"],
        "build":["Build","build"], "camera":["Camera","camera"], "tuner":["Cove Radio","radio"],
        "codex":["Pip chat" if app.feeds.nested else "Codex","agent"], "t3":["T3 Code","t3"],
        "album":["Album","album"], "watch":["Watch","watch"], "style":["Outfits","style"],
        "settings":["Settings","settings"], "devices":["Devices","devices"], "connections":["Wi-Fi & Bluetooth","wifi"],
        "projects":["Work corners","work"], "islands":["Islands","location"], "media":["Now playing","note"]
    }
    if app.modules.options.system.supported(): actions.system_panel = ["System tray","sliders"]
    if app.feeds.nested:
        actions.launcher = ["Launcher","grid"]
        actions.quick_find = ["Quick find","find"]
        actions.app_library = ["All apps","desktop_browser"]
        for entry: Array in Apps.entries():
            if entry[0] != "t3": actions["app_" + entry[0]] = [entry[1],entry[2]]
    else:
        actions.browser = ["Browser","browser"]
        actions.editor = ["Code","editor"]
        actions.search = ["Locate","find"]
        if OS.get_name() == "macOS":
            actions.app_library = ["Mac apps","grid"]
            actions.mac_claude = ["Claude Code","claude"]
            actions.mac_claude_chat = ["Claude Chats","claude"]
    pins = read_pins(app.db.settings.get("hud_shortcuts"))
    rebuild()
    if app.mode == "hud_shortcuts": app.modules.options.shortcut_editor.refresh()


func read_pins(saved: Variant) -> Dictionary:
    var fallback := defaults()
    var result := {"top":[], "bottom":[]}
    for corner: String in result:
        var ids: Variant = saved.get(corner) if saved is Dictionary else null
        # An empty array is a saved choice, distinct from an absent setting.
        if not ids is Array: ids = fallback[corner]
        for id in ids:
            if result[corner].size() >= capacity(corner): break
            if id is String and actions.has(id) and id not in result.top and id not in result.bottom:
                result[corner].append(id)
    return result


func capacity(corner: String) -> int:
    # Four rows from each edge leave the centre of the island clear even
    # with a full shelf and the frame counter on the smallest canvas.
    return COLUMNS[corner] * 4


func save() -> void:
    app.db.settings.hud_shortcuts = pins.duplicate(true)
    app.db.remember()
    rebuild()


func rebuild() -> void:
    ui.visor_btn = null
    ui.pocket_btn = null
    _group(_top, "top")
    _group(_bottom, "bottom")
    ui.refresh_visor()
    position_top()
    U.anchor(_bottom,Control.PRESET_BOTTOM_RIGHT,Vector2(375,0),Vector2(-34,-34))


func position_top() -> void:
    var y := 30.
    var hint_y := 38.
    if app.feeds.nested:
        var dock = app.monitors.workspace.dock
        if dock.visible and not dock._sound_only and not app.monitors.workspace.showing and is_instance_valid(dock.bar):
            var bar: Rect2 = dock.bar.get_global_rect()
            hint_y = bar.end.y+12.
            if bar.end.x + 16. > ui.screen.size.x - 372.: y = bar.end.y + 18.
    if is_instance_valid(ui.legend) and ui.legend.visible:
        ui.legend.position.y = hint_y
    U.anchor(_top,Control.PRESET_TOP_RIGHT,Vector2(336,0),Vector2(-36,y))
    if _top.visible: y += _top.size.y + 13.
    U.anchor(app.modules.options._fps,Control.PRESET_TOP_RIGHT,Vector2(100,34),Vector2(-36,y))


func _group(box: VBoxContainer, corner: String) -> void:
    U.clear(box)
    box.visible = not pins[corner].is_empty()
    var top := corner == "top"
    var row: HBoxContainer
    for index in pins[corner].size():
        if index % COLUMNS[corner] == 0:
            row = U.row(box,20 if top else 11,BoxContainer.ALIGNMENT_END)
            row.custom_minimum_size.y = 74 if top else 53
        var id: String = pins[corner][index]
        var title: String = actions[id][0]
        var icon: String = actions[id][1]
        var action := _activate.bind(id)
        var button: Button
        if id == "system_panel":
            button = U.round_btn(row,icon,title,action,53,U.PINE,U.WHITE)
        elif id in ["launcher","help"]:
            var size := 46 if id == "help" and top else 53
            button = U.round_btn(row,icon,title,action,size,U.PAPER,U.PINE)
            ui._style_shortcut(button,U.PAPER,23 if size == 46 else 20)
        elif top:
            var key: String = ui.key_hint(id,KEYS.get(id,""))
            button = ui._shortcut(row,icon,key if key.length()<=3 else "",action,title)
        else:
            button = U.button(row,"",action,U.PAPER,U.DARK,"",53,0,21)
            button.custom_minimum_size.x = 53
            ui._style_shortcut(button,U.PAPER,20)
            U.anchor(U.texture(button,ui.badge(icon),40),Control.PRESET_CENTER,Vector2(40,40))
        button.name = NAMES.get(id,"Hud_" + id)
        button.accessibility_name = TIPS.get(id,title)
        if app.monitors.workspace and app.monitors.workspace.keys.bindings:
            var binding: String = ui.key_hint(id,"")
            button.accessibility_name = title + ("    " + binding if binding else "")
        button.tooltip_text = button.accessibility_name + EDIT_HINT
        button.gui_input.connect(_edit.bind(corner,id))
        if id == "visor": ui.visor_btn = button
        if id == "bag": ui.pocket_btn = button


func _edit(event: InputEvent, corner: String, id: String) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
        app.consume()
        app.open("hud_shortcuts",{"corner":corner,"shortcut":id})


func _activate(id: String) -> void:
    if id == "visor": app.toggle_visor()
    elif id == "mac_claude": app.open("claude")
    elif id == "mac_claude_chat": app.open("claude_chats")
    elif id == "codex": app.open("pip_chat")
    elif id == "launcher": app.monitors.workspace.palette.open()
    elif id.begins_with("app_") and id != "app_library":
        app.open("linux_app",{"kind":id.trim_prefix("app_")})
    else: app.open(id)
