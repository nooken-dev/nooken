extends Node
## Ordinary game controls are optional. Native apps, messages, file dialogs,
## device actions, account screens and this permission page stay out of reach.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
const TutorialAgents := preload("res://ui/tutorial_agents.gd")
const PANELS := ["phone","app_library","settings","style","tuner","sound_detail","help",
    "islands","projects","corner_desks","corner_preset","computer"]
const EXCLUDED := ["QuitGame","Backups","AgentAccess","ManageShortcuts","CloseOptions","Collectrecord","Collectart",
    "TogglePanelAccess","ToggleEngineLogs"]
var app
var enabled := false
var engine_logs := false
var _salt := ""

func setup(controller) -> void:
    app = controller
    app.pages.agent_access = present

func present(_params: Dictionary) -> void:
    var tools: bool = Config.flag("game.session","agent_tools_enabled",true)
    var root = app.ui.window("Agent access",738,604,"Local MCP   ·   This play session")
    var status := U.row(U.sheet(root,U.MINT if tools else U.FOG,U.R_CARD,U.LG,U.MD))
    U.texture(status,app.ui.badge("agent"),U.BADGE)
    var copy := U.col(status,U.XXS)
    U.stretch(copy)
    U.txt(copy,"Game tools are connected" if tools else "Game tools are off",U.LEAD,U.DARK,U.HEAVY)
    U.wrap(U.txt(copy,"Agents can change the weather, build, move around, arrange windows and launch installed apps."
        if tools else "Set game.session.agent_tools_enabled in game.toml to let connected agents help.",U.SMALL,U.DARK,U.REGULAR))
    var body := U.col(U.scroll(root))
    U.stretch(body)
    var provider: String = app.db.settings.get("tutorial_agent","")
    var launcher := TutorialAgents.new(app)
    if launcher.available() and TutorialAgents.PROVIDERS.has(provider):
        var connected := U.row(body,U.GAP)
        var details := U.col(connected,U.XXS)
        U.stretch(details)
        var label: String = TutorialAgents.PROVIDERS[provider][0]
        U.txt(details,label,U.LEAD,U.DARK,U.HEAVY)
        U.wrap(U.txt(details,"Open a conversation with access to Puffin Bay’s tools.",U.SMALL,U.INK,U.REGULAR))
        U.button(connected,"Open "+label,_open_agent.bind(launcher,provider),U.FACE,U.INK,"terminal",U.TOOL).name = "OpenTutorialAgent"
        U.gap(body,0,U.SNUG)
    var row := U.row(body,U.GAP)
    U.txt(row,"Panel controls",U.LEAD,U.DARK,U.HEAVY)
    U.badge(row,"Allowed" if enabled else "Off",U.MINT if enabled else U.FOG,U.PINE,U.SMALL)
    U.gap(row)
    U.button(row,"Turn off panel controls" if enabled else "Allow for this session",_toggle,U.PINE,U.WHITE,"check", U.TOOL).name = "TogglePanelAccess"
    U.wrap(U.txt(body,"Agents can read desk and button labels, change settings and open apps using game controls. Private screens, messages and typing in apps stay private.",U.SMALL,U.INK,U.REGULAR))
    U.gap(body,0,U.SNUG)
    row = U.row(body,U.GAP)
    U.txt(row,"Engine logs",U.LEAD,U.DARK,U.HEAVY)
    U.badge(row,"Shared" if engine_logs else "Off",U.MINT if engine_logs else U.FOG,U.PINE,U.SMALL)
    U.gap(row)
    U.button(row,"Stop sharing" if engine_logs else "Share for this session",_toggle_engine_logs,U.PINE,U.WHITE,"terminal", U.TOOL).name = "ToggleEngineLogs"
    U.wrap(U.txt(body,"Agents can already see game events and metrics. Sharing engine logs includes terminal output, which can contain local paths and error details.",U.SMALL,U.INK,U.REGULAR))
    app.plugins.call_hook(&"agent_access_controls", [body])
    var footer := U.row(root,U.GAP)
    U.trim(U.txt(footer,"Permissions turn off when you quit.",U.SMALL,U.SOFT,U.REGULAR))
    U.button(footer,"Done",app.back,U.FOG,U.PINE,"", U.TOOL)

func _open_agent(launcher: TutorialAgents, provider: String) -> void:
    if not launcher.available(): return
    launcher.provider = provider
    app.close_all()
    if not launcher.open_terminal(false,false):
        app.toast(launcher.message,"help")

func _toggle() -> void:
    enabled = not enabled
    _salt = Crypto.new().generate_random_bytes(16).hex_encode() if enabled else ""
    app.redraw()

func _toggle_engine_logs() -> void:
    engine_logs = not engine_logs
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
        result.hint = "Ask the player to enable Settings > Integrations > Agent access > Allow for this session. Direct game tools still work."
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
