extends Node
## Ordinary game controls are optional. Native apps, messages, file dialogs,
## device actions, account screens and this permission page stay out of reach.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
const Sources = preload("res://meeting/sources.gd")
const PANELS := ["phone","app_library","settings","style","tuner","sound_detail","help",
    "islands","projects","corner_desks","corner_preset","computer"]
const EXCLUDED := ["QuitGame","Backups","AgentAccess","ManageShortcuts","CloseOptions","Collectrecord","Collectart",
    "TogglePanelAccess","ToggleEngineLogs","ChooseMeetingSources","ReviewMeetingSources","ShareMeetingSources","RevokeMeetingSources"]
var app
var enabled := false
var engine_logs := false
var _salt := ""
var source_container := ""
var source_salt := ""
var source_members := {}
var source_request := ""
var source_thread := Thread.new()

func setup(controller) -> void:
    app = controller
    app.pages.agent_access = present

func _exit_tree() -> void:
    if source_thread.is_started(): source_thread.wait_to_finish()

func present(params: Dictionary) -> void:
    if params.get("sources",false):
        _choose_sources(params.get("review",""))
        return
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
    if OS.get_name() == "Linux":
        U.gap(body,0,U.SNUG)
        row = U.row(body,U.GAP)
        U.txt(row,"Meeting sources",U.LEAD,U.DARK,U.HEAVY)
        U.badge(row,"Shared" if source_container else "Off",U.MINT if source_container else U.FOG,U.PINE,U.SMALL)
        U.gap(row)
        if source_container:
            U.button(row,"Stop sharing",_share_sources.bind(""),U.SUN,U.DARK,"").name = "RevokeMeetingSources"
            U.trim(U.txt(body,app.db.title(source_container)+"   ·   "+app.db.location(source_container),U.BODY,U.PINE,U.HEAVY))
        else:
            U.button(row,"Choose storage",app.open.bind("agent_access",{"sources":true}),U.PINE,U.WHITE,"folder").name = "ChooseMeetingSources"
        U.wrap(U.txt(body,"Share copies in one labelled container with connected agents. They can read text, view PDFs, photos and video frames, and use them in a meeting. Project folders and Pockets stay private.",U.SMALL,U.INK,U.REGULAR))
    var footer := U.row(root,U.GAP)
    U.trim(U.txt(footer,"Permissions turn off when you quit.",U.SMALL,U.SOFT,U.REGULAR))
    U.button(footer,"Done",app.back,U.FOG,U.PINE,"", U.TOOL)

func _choose_sources(review: String) -> void:
    var root = app.ui.window("Meeting sources",738,604,"Read only   ·   This play session")
    var files := Sources.members(app.db,review) if review else {}
    if files:
        U.trim(U.txt(root,app.db.title(review)+"   ·   "+app.db.location(review),U.LEAD,U.DARK,U.HEAVY))
        U.wrap(U.txt(root,"All connected agents can read these files, including later edits. New files stay private until you share again.",U.SMALL,U.INK,U.REGULAR))
        var filenames := U.col(U.scroll(root),U.SNUG)
        U.stretch(filenames)
        for id in files:
            U.wrap(U.txt(filenames,app.db.objects[id].filename,U.SMALL,U.PINE))
        var action := U.row(root)
        U.button(action,"Back to storage",app.open.bind("agent_access",{"sources":true}),U.FOG,U.PINE,"back")
        U.gap(action)
        var share := "Share %d file%s" % [files.size(),"" if files.size()==1 else "s"]
        U.button(action,share,_share_sources.bind(review,files),U.PINE,U.WHITE,"check").name = "ShareMeetingSources"
        return
    U.wrap(U.txt(root,"Choose one labelled container to review the files inside. Only copies stored directly in it can be shared.",U.SMALL,U.INK,U.REGULAR))
    var list := U.col(U.scroll(root),U.SM)
    U.stretch(list)
    var options := Sources.options(app.db)
    if not options:
        U.wrap(U.txt(list,"Label a storage item and put text, CSV, PDF, photo or video files directly inside it. Place the storage on the island or in a room.",U.BODY,U.SOFT))
    for option: Dictionary in options:
        var row := U.row(U.sheet(list,U.FOG,U.R_CONTROL,U.MD,U.GAP))
        var info := U.col(row,U.HAIR)
        U.stretch(info)
        U.trim(U.txt(info,option.name,U.BODY,U.DARK,U.HEAVY))
        U.trim(U.txt(info,option.location,U.SMALL,U.SOFT))
        var label := "Review %d file%s" % [option.count,"" if option.count==1 else "s"]
        var action: Callable = app.open.bind("agent_access",{"sources":true,"review":option.id})
        U.button(row,label,action,U.PINE,U.WHITE,"").name = "ReviewMeetingSources"
    U.button(root,"Cancel",app.open.bind("agent_access"),U.FOG,U.PINE,"back")

func _share_sources(id: String, listed: Dictionary = {}) -> void:
    var files := Sources.members(app.db,id) if id else {}
    if id and (not files or (listed and listed != files)):
        app.toast("Storage changed. Check the files and try again.","folder")
        app.redraw()
        return
    source_container = id
    source_members = files
    source_salt = Crypto.new().generate_random_bytes(16).hex_encode() if id else ""
    source_request = ""
    app.open("agent_access")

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
