extends Node
## Private local input for the optional Nooken MCP server. Validate every
## operation here as well as in the stdio adapter. Native app contents stay private.
const DECOR := ["flowers", "tulips", "bush", "rock", "lamp", "rug", "chair", "table"]
const Config := preload("res://config/game_config.gd")
const World := preload("res://desktop/agent_world.gd")
const Diagnostics := preload("res://ui/debug_console/agent_diagnostics.gd")
const Surface := preload("res://desktop/monitor_surface.gd")
const EXTENSIONS := [
    preload("res://desktop/agent_game.gd"),
    preload("res://desktop/agent_authoring.gd"),
    World,
    preload("res://desktop/agent_workspace.gd")
]
var game
var inbox
var next_poll := 0
var next_notice := 0
const NOTICES := {"ready":"Work ready for review", "needs_input":"Waiting for your input", "failed":"Task failed"}

func setup(controller) -> void:
    set_process(false)
    game = controller
    if _supports_plugins(): game.plugins.changed.connect(_publish_plugins)
    _agent_tools()
    Config.watch(self,["game.session"],_agent_tools)

## The game session setting owns the local MCP inbox. Saving game.toml opens
## or closes it while the game runs, so no launch flag or environment variable
## is required for the game tools.
func _agent_tools() -> void:
    if not Config.flag("game.session","agent_tools_enabled",true):
        if inbox:
            inbox.close_inbox()
            inbox = null
            set_process(false)
        return
    if inbox: return
    var port = game.db.native if preload("res://desktop/platform.gd").hosted() else preload("res://desktop/agent_inbox.gd").new()
    if not port.open_inbox(): return
    inbox = port
    _publish_plugins()
    if game.modules.has("app_library") and not game.modules.has("agent_access"):
        game.install("agent_access","res://desktop/agent_access.gd")
    set_process(true)
    print("Nooken MCP ready")

func _supports_plugins() -> bool:
    return "plugins" in game and game.plugins.has_method("agent_plugins")

func _publish_plugins() -> void:
    if inbox and _supports_plugins():
        inbox.publish_plugins(game.plugins.agent_plugins())

func _exit_tree() -> void:
    if inbox: inbox.close_inbox()

func _process(_dt: float) -> void:
    var now := Time.get_ticks_msec()
    if now < next_poll or not inbox: return
    next_poll = now + 100
    var body = inbox.take_request()
    if body is Dictionary and body:
        inbox.send_result(_call_tool(body.get("name"),body.get("arguments")))

func _number(value, low: float, high: float) -> bool:
    return (value is int or value is float) and is_finite(value) and low <= value and value <= high

func _integer(value, low: int, high: int) -> bool:
    return _number(value,low,high) and int(value) == value

func _screen_id(value) -> int:
    if (value is int or value is float) and is_finite(value) and value >= 1 and int(value) == value:
        var id := int(value) - 1
        if game.monitors.screens.has(id): return id
    return -1

func _pose(screen) -> Dictionary:
    var pose: Transform3D = screen.global_transform
    var euler := Surface.upright_angles(pose.basis)
    return {"screen":screen.id+1,"x":pose.origin.x,"y":pose.origin.y,"z":pose.origin.z,
        "yaw":clampf(rad_to_deg(euler.y),-180.,180.),
        "pitch":clampf(rad_to_deg(euler.x),-Surface.MAX_TILT_DEGREES,Surface.MAX_TILT_DEGREES),"roll":0.,
        "scale":pose.basis.x.length()}

func _scene() -> Dictionary:
    var db = game.db
    var screens := []
    var props := []
    for s in game.monitors.screens.values():
        if s.is_visible_in_tree() and s.area == db.area: screens.append(_pose(s))
    for item in db.objects.values():
        if item.area == db.area and not item.holder and not item.on and item.kind in DECOR:
            props.append({"id":World._token(db,item.id),"kind":item.kind,"x":item.x,"z":item.z})
            if props.size() == 128: break
    var size: Vector2 = db.dimensions(db.area)
    return {"weather":game.stage.weather.mode,"lighting":game.wall_clock_mode,
        "screens":screens,"decor":props,"player":{"x":db.player.x,"z":db.player.y},
        "bounds":{"x":[-size.x,size.x],"z":[-size.y,size.y]}}

const REPORTS := ["think","plan","search","read","carry","edit","command","web","tool","reply","needs_input","ready","failed","idle"]
const EVENTS := {"needs_input":"question","ready":"done"}

func _agent(args: Dictionary) -> Dictionary:
    if not game.feeds.nested: return {}
    var info: Dictionary = {}
    if args.has("_client"):
        var token = args._client
        if not token is String or token.length()!=32 or not token.is_valid_hex_number(false): return {}
        info = game.monitors.workspace.find_window(token)
        if not info: return {}
    if args.has("screen"):
        var id := _screen_id(args.screen)
        if id < 0: return {}
        var screen: Dictionary = game.feeds.info(id)
        if info and info.token!=screen.get("token",""): return {}
        info = screen
    return info if info.get("token","") else {}

func _report(args: Dictionary) -> bool:
    var info := _agent(args)
    return not info.is_empty() and game.modules.crew.external(info,EVENTS.get(args.status,args.status),true,
        args.get("browser",""),args.get("source",""))

func _confirm(args: Dictionary) -> Dictionary:
    var invalid := {"error":"Provide one short question or the request ID to poll."}
    for key in args:
        if key not in ["screen","_client","prompt","request"]: return invalid
    if args.has("prompt")==args.has("request"): return invalid
    if args.has("prompt"):
        var prompt = args.prompt
        if not prompt is String or not prompt.strip_edges() or prompt.length()>140 or prompt!=prompt.strip_escapes(): return invalid
    else:
        var id = args.request
        if not id is String or id.length()!=32 or not id.is_valid_hex_number(false): return invalid
    var info := _agent(args)
    if not info: return {"error":"Choose the screen of a live agent."}
    return game.modules.crew.confirm(info,args.get("prompt","").strip_edges(),args.get("request",""))

func _call_tool(tool, args) -> Dictionary:
    if not tool is String or not args is Dictionary or not game.initialized:
        return {"error":"Island unavailable."}
    if tool.begins_with("puffin_"): tool = "nooken_" + tool.trim_prefix("puffin_")
    if tool in Diagnostics.TOOLS: return Diagnostics.call_tool(game, tool, args)
    if game.busy:
        return {"error":"Island unavailable."}
    if tool == "nooken_confirm_tutorial_agent":
        var code: Variant = args.get("code")
        if args.size() == 1 and code is String and code.length() == 24 and game.ui.tutorial \
                and game.ui.tutorial.confirm_t3_agent(code):
            return {"connected":true}
        return {"error":"Open T3 Code from the agent lesson and send the current connection message."}
    if tool == "nooken_scene" and args.is_empty(): return _scene()
    if tool == "nooken_confirm": return _confirm(args)
    var desk = game.monitors
    if tool in ["nooken_activity","nooken_notify"]:
        for key in args:
            if tool=="nooken_activity" and key in ["browser","source"]:
                if not args[key] is String or args[key].length()!=24 or not args[key].is_valid_hex_number(false):
                    return {"error":"Choose an existing window or shared source ID."}
                if (key=="browser" and args.get("status")!="web") or (key=="source" and args.get("status") not in ["read","search"]):
                    return {"error":"That activity does not use this ID."}
                continue
            if key not in ["screen","status","_client"]: return {"error":"Invalid activity."}
        var status = args.get("status")
        if tool=="nooken_activity":
            if not status is String or status not in REPORTS: return {"error":"Unknown activity."}
            if not _report(args):
                return {"error":"Check the agent screen, same-desk browser or shared source ID."}
            return {"sent":true}
        if not status is String or status not in NOTICES:
            return {"error":"Unknown status."}
        if Time.get_ticks_msec() < next_notice:
            return {"error":"Wait a moment before sending another notification."}
        var sender := "Agent"
        if args.has("screen"):
            if _screen_id(args.screen) < 0:
                return {"error":"Choose an existing screen."}
            sender += " on screen %d" % int(args.screen)
        next_notice = Time.get_ticks_msec() + 3000
        _report(args)
        game.toast(sender + "   ·   " + NOTICES[status], "agent")
        return {"sent":true}
    if "file_picker" in game and is_instance_valid(game.file_picker):
        return {"error":"Finish choosing a file first."}
    # Non-spatial actions may run while an app has focus. Each extension
    # validates its arguments and interaction mode, returning {} for other tools.
    for extension in EXTENSIONS:
        var result: Dictionary = extension.call_tool(game,tool,args)
        if result: return result
    if _supports_plugins():
        for result: Dictionary in game.plugins.call_hook(&"agent_tool", [tool,args]):
            if result: return result
    if tool not in ["nooken_move_screen", "nooken_place_decor"]:
        return {"error":"Invalid tool or arguments."}
    if "work_focus" in game and game.work_focus.active:
        return {"error":"Leave Focus before changing the island."}
    if game.mode or game.carry.source or desk.spatial.busy() or desk.mode not in [desk.Mode.WALK, desk.Mode.USE]:
        return {"error":"Finish the current island action first."}
    var bounds: Vector2 = game.db.dimensions(game.db.area)
    if not _number(args.get("x"),-bounds.x,bounds.x) or not _number(args.get("z"),-bounds.y,bounds.y):
        return {"error":"Choose x and z inside the current area."}
    if tool == "nooken_move_screen": return _move(args)
    if tool != "nooken_place_decor" or args.get("kind") not in DECOR or args.size() != 3:
        return {"error":"Invalid tool or arguments."}
    var prop: Dictionary = game.db.create(args.kind, "", Vector2(args.x,args.z))
    var error: String = game.db.change({"put":[prop]},true,false,false,{"direct":true,"agent":true})
    if error: return {"error":"Placement blocked. Try an open spot on the ground."}
    game.toast(L10n.text("Agent placed %s   ·   Ctrl + Z to undo") % args.kind, "check")
    return {"placed":args.kind,"id":World._token(game.db,prop.id),"x":prop.x,"z":prop.z}

func _move(args: Dictionary) -> Dictionary:
    for key in args:
        if key not in ["screen","x","y","z","yaw","pitch","roll","scale"]:
            return {"error":"Unknown screen option."}
    var desk = game.monitors
    var id := _screen_id(args.get("screen"))
    if id < 0 or not _number(args.get("y"),0.,15.):
        return {"error":"Invalid screen number or height."}
    var screen = desk.screens[id]
    if not screen or not screen.is_visible_in_tree() or screen.area != game.db.area or (desk.selected == screen.id and desk.is_focused()):
        return {"error":"Choose a visible, unfocused screen in the current area."}
    var pose := _pose(screen)
    pose.merge(args,true)
    if not _number(pose.roll,0.,0.) or not _number(pose.pitch,-Surface.MAX_TILT_DEGREES,Surface.MAX_TILT_DEGREES):
        return {"error":"Keep roll at zero and tilt within %d degrees of upright." % int(Surface.MAX_TILT_DEGREES)}
    if not _number(pose.scale,.18,4.) or not _number(pose.yaw,-180.,180.):
        return {"error":"Scale or angle out of range."}
    var basis := Basis.from_euler(Vector3(pose.pitch,pose.yaw,0.) * PI / 180.).scaled(Vector3.ONE * pose.scale)
    var center := Vector3(pose.x,pose.y,pose.z)
    var ext: Vector2 = screen.aperture * .5 + Vector2.ONE * screen.RIM
    var floor_y: float = game.stage.altitude(Vector2(center.x,center.z))
    var camera: Camera3D = game.stage.camera
    var span := camera.global_basis.inverse() * basis
    var near_ := -camera.to_local(center).z - absf(span.x.z)*ext.x - absf(span.y.z)*ext.y
    var bottom := center.y - absf(basis.x.y)*ext.x - absf(basis.y.y)*ext.y
    var facing := basis.z.normalized().dot((camera.global_position-center).normalized())
    if (bottom < floor_y + .025 or near_ <= maxf(.25,camera.near)
            or not camera.is_position_in_frustum(center) or facing <= .08):
        return {"error":"Keep this screen above ground, facing the camera and within view."}
    screen.global_transform = Transform3D(basis, center)
    game.toast(L10n.text("Agent moved screen %d") % int(args.screen), "computer")
    return _pose(screen)
