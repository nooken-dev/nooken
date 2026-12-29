extends Node
## Session permission for ordinary game controls. Native apps, messages, file
## dialogs, device actions, account screens and this page stay out of reach.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
const TutorialAgents := preload("res://desktop/agent_providers.gd")
const PANELS := ["app_library","settings","sound_detail","help",
    "islands","computer"]
const EXCLUDED := ["QuitGame","Backups","AgentAccess","ManageShortcuts","CloseOptions","Collectrecord","Collectart",
    "TogglePanelAccess","ToggleEngineLogs"]
const MenuLayout := preload("res://ui/menu_layout.gd")
const Book := preload("res://ui/menu_book.gd")
var app
var enabled: bool
var engine_logs := false
var _salt := ""

func setup(controller) -> void:
    app = controller
    reset_session_permissions()
    app.pages.agent_access = present

func reset_session_permissions() -> void:
    _set_panel_access(true)
    engine_logs = false

func present(_params: Dictionary) -> void:
    var tools: bool = Config.flag("game.session","agent_tools_enabled",true)
    var book := Book.new()
    book.setup(app,L10n.text("Agent access"))
    var root := book.scroll_page()
    var status := U.row(U.sheet(root,U.MINT if tools else U.FOG,U.R_CARD,U.LG,U.MD))
    U.texture(status,app.ui.badge("agent"),U.BADGE)
    var copy := U.col(status,U.XXS)
    U.stretch(copy)
    U.wrap(U.txt(copy,L10n.text("Game tools are connected") if tools else L10n.text("Game tools are off"),U.LEAD,U.DARK,U.HEAVY))
    U.wrap(U.txt(copy,L10n.text("Agents can change the weather, build, move around, arrange windows and launch installed apps.")
        if tools else L10n.text("Set game.session.agent_tools_enabled in game.toml to let connected agents help."),U.SMALL,U.DARK,U.REGULAR))
    var body := U.col(root,U.XL)
    var provider: String = app.db.settings.get("tutorial_agent","")
    var launcher := TutorialAgents.new(app)
    if launcher.available() and TutorialAgents.PROVIDERS.has(provider):
        var details := U.col(body,U.XXS)
        var connected := MenuLayout.flow(details,U.GAP)
        var label: String = TutorialAgents.PROVIDERS[provider][0]
        U.stretch(U.txt(connected,label,U.LEAD,U.DARK,U.HEAVY))
        U.secondary(connected,L10n.text("Open ")+label,launcher.open_saved,"terminal",U.TOOL).name = "OpenTutorialAgent"
        MenuLayout.hint(details,L10n.text("Open a conversation with access to Nooken’s tools."))
    _permission(body,"TogglePanelAccess",L10n.text("Panel controls"),enabled,L10n.text("Allowed"),
        L10n.text("Allow for this session"),L10n.text("Turn off panel controls"),_toggle,"check",
        L10n.text("Agents can read desk and button labels, change settings and open apps using game controls. Private screens, messages and typing in apps stay private."))
    _permission(body,"ToggleEngineLogs",L10n.text("Engine logs"),engine_logs,L10n.text("Shared"),
        L10n.text("Share for this session"),L10n.text("Stop sharing"),_toggle_engine_logs,"terminal",
        L10n.text("Agents can already see game events and metrics. Sharing engine logs includes terminal output, which can contain local paths and error details."))
    app.plugins.call_hook(&"agent_access_controls", [body])
    var footer := book.footer()
    MenuLayout.hint(footer,L10n.text("Changes apply to this play session."))
    U.secondary(footer,L10n.text("Done"),app.back,"",U.TOOL)

func _permission(parent: Control, id: String, title: String, on: bool, status: String, allow: String,
        revoke: String, change: Callable, symbol: String, explanation: String) -> void:
    var section := U.col(parent,U.SM)
    var row := MenuLayout.flow(section,U.GAP)
    var labels := U.row(row,U.SM)
    U.stretch(labels)
    U.txt(labels,title,U.LEAD,U.DARK,U.HEAVY)
    var allowed := U.badge(labels,status,U.MINT,U.PINE,U.SMALL)
    var off := U.badge(labels,L10n.text("Off"),U.FOG,U.PINE,U.SMALL)
    allowed.visible = on
    off.visible = not on
    var button := U.secondary(row,revoke if on else allow,Callable(),symbol,U.TOOL)
    button.name = id
    button.accessibility_description = explanation
    # Keep keyboard focus and scroll position while updating this session.
    button.pressed.connect(func():
        var active: bool = change.call()
        button.text = revoke if active else allow
        allowed.visible = active
        off.visible = not active)
    MenuLayout.hint(section,explanation)

func _toggle() -> bool:
    _set_panel_access(not enabled)
    return enabled

func _set_panel_access(allowed: bool) -> void:
    enabled = allowed
    _salt = Crypto.new().generate_random_bytes(16).hex_encode() if allowed else ""

func _toggle_engine_logs() -> bool:
    engine_logs = not engine_logs
    return engine_logs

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
    if app._choosing_file(): return []
    var result := []
    for node: Control in app.ui.overlay.find_children("*","Control",true,false):
        if not node.is_visible_in_tree() or node.name in EXCLUDED or node.has_meta(&"agent_private"): continue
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
        result.hint = "Ask the player to enable Settings > Agents > Agent access > Allow for this session. Direct game tools still work."
        return result
    if app.mode not in PANELS:
        result.hint = "Choose a game panel with nooken_open_panel."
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
    return {"error":"That control is no longer available. Call nooken_ui again."}
