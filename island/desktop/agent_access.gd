extends Node
## Ordinary game controls are optional. Native apps, messages, file dialogs,
## device actions, account screens and this permission page stay out of reach.
const U = preload("res://ui/paint.gd")
const PANELS := ["phone","app_library","settings","style","tuner","sound_detail","help",
    "islands","projects","corner_desks","corner_preset","computer"]
const EXCLUDED := ["QuitGame","Backups","AgentAccess","ManageShortcuts","CloseOptions","Collectrecord","Collectart"]
var app
var enabled := false
var _salt := ""

func setup(controller) -> void:
    app = controller
    app.pages.agent_access = present

func present(_params: Dictionary) -> void:
    var root = app.ui.window("Agent access",700,570,"Local MCP   ·   This play session")
    var status := U.row(U.sheet(root,U.MINT,21,16,13,0),14)
    U.texture(status,app.ui.badge("agent"),54.)
    var copy := U.col(status,2)
    U.stretch(copy)
    U.txt(copy,"Game tools are connected",21,U.DARK,920)
    U.wrap(U.txt(copy,"Agents can change the weather, build, move around, arrange windows and launch installed apps.",17,U.DARK,730))
    U.txt(root,"Panel controls",22,U.DARK,930)
    U.wrap(U.txt(root,"Allow local agents to read desk and button labels and use buttons, sliders and app search on supported game panels. This also lets them change settings and open apps using the same controls you see.",18,U.INK,740))
    U.wrap(U.txt(root,"Private screens, messages, native app contents and typing in apps stay outside this permission. Panel access turns off when you quit.",17,U.SOFT,740))
    U.gap(root)
    var row := U.row(root,10)
    U.badge(row,"Allowed" if enabled else "Off",U.MINT if enabled else U.FOG,U.PINE,16)
    U.gap(row)
    U.button(row,"Done",app.back,U.FOG,U.PINE,"",49,18,17,17)
    U.button(row,"Turn off panel controls" if enabled else "Allow for this session",_toggle,U.PINE,U.WHITE,"check",49,17,17,17).name = "TogglePanelAccess"

func _toggle() -> void:
    enabled = not enabled
    _salt = Crypto.new().generate_random_bytes(16).hex_encode() if enabled else ""
    app.redraw()

func _label(node: Control) -> String:
    var text := node.accessibility_name
    if not text and node is Button: text = node.text
    if not text and node is LineEdit: text = node.placeholder_text
    if not text and not str(node.name).begins_with("@"): text = node.name
    if not text and node is Button:
        for child in node.find_children("*","Label",true,false):
            if child.is_visible_in_tree() and child.text:
                text = child.text
                break
    return text.strip_edges().left(100)

func _choices() -> Array:
    if not enabled or app.mode not in PANELS or app.monitors.is_focused(): return []
    if is_instance_valid(app.file_picker) and app.file_picker.visible: return []
    var result := []
    for node: Control in app.ui.overlay.find_children("*","Control",true,false):
        if not node.is_visible_in_tree() or node.name in EXCLUDED: continue
        var entry := {}
        if node is Button and not node.disabled and not node.pressed.get_connections().is_empty():
            entry.kind = "button"
        elif node is Slider and node.editable:
            entry = {"kind":"slider","min":node.min_value,"max":node.max_value,"value":node.value}
        elif node is LineEdit and node.editable and not node.secret and node.name == "SearchApps":
            entry.kind = "search"
        else: continue
        entry.label = _label(node)
        if not entry.label: continue
        entry.id = (_salt+app.mode+str(node.get_instance_id())+entry.label).sha256_text().left(24)
        result.append([node,entry])
    return result

func inspect(args: Dictionary) -> Dictionary:
    var result := {"enabled":enabled,"panel":app.mode if app.mode else "island","controls":[]}
    if not enabled:
        result.hint = "Ask the player to enable Settings > Agent access > Allow for this session. Direct game tools still work."
        return result
    if app.mode not in PANELS:
        result.hint = "Choose a game panel with puffin_open_panel."
        result.panels = PANELS
        return result
    var items := _choices()
    var start := int(args.get("offset",0))
    var end := start+int(args.get("limit",25))
    for pair in items.slice(start,end): result.controls.append(pair[1])
    result.total = items.size()
    if end < items.size(): result.next_offset = end
    return result

func operate(args: Dictionary) -> Dictionary:
    if not enabled: return {"error":"Panel controls are off. Use a direct game tool or ask the player to allow panel access."}
    for pair in _choices():
        var entry: Dictionary = pair[1]
        if entry.id != args.get("id"): continue
        var widget: Control = pair[0]
        match entry.kind:
            "button":
                if args.size()!=1:return {"error":"Buttons take only an id."}
                if widget.toggle_mode: widget.button_pressed = not widget.button_pressed
                widget.pressed.emit()
            "slider":
                if args.size()!=2 or not args.has("value") or args.value<entry.min or args.value>entry.max:
                    return {"error":"Choose a value within the slider range."}
                widget.value = args.value
            "search":
                if args.size()!=2 or not args.has("search"): return {"error":"Supply a search string."}
                widget.text = args.search
                widget.caret_column = args.search.length()
                widget.text_changed.emit(args.search)
        return {"operated":entry.kind,"panel":app.mode if app.mode else "island"}
    return {"error":"That control is no longer available. Call puffin_ui again."}
