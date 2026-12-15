extends Node
## Private local input for the optional Puffin MCP server. Validate every
## operation here as well as in the stdio adapter. No native app data leaves.
const PRIVATE := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER
const DECOR := ["flowers", "tulips", "bush", "rock", "lamp", "rug", "chair", "table"]
var game
var inbox := ""
var next_poll := 0
var next_notice := 0
const NOTICES := {"ready":"Work ready for review", "needs_input":"Waiting for your input", "failed":"Task failed"}

func setup(controller) -> void:
    set_process(false)
    if OS.get_name() != "Linux" or OS.get_environment("PUFFIN_MCP") != "1":
        return
    var runtime := OS.get_environment("XDG_RUNTIME_DIR")
    if not runtime.is_absolute_path() or FileAccess.get_unix_permissions(runtime) != PRIVATE:
        push_warning("Puffin MCP requires a private XDG runtime directory.")
        return
    var nonce := Crypto.new().generate_random_bytes(16).hex_encode()
    var folder := runtime.path_join("puffin-mcp-%d-%s" % [OS.get_process_id(),nonce])
    if DirAccess.make_dir_absolute(folder) != OK or FileAccess.set_unix_permissions(folder, PRIVATE) != OK:
        push_warning("Cannot open a private Puffin MCP session.")
        return
    inbox = folder
    game = controller
    set_process(true)
    print("Puffin MCP ready")

func _exit_tree() -> void:
    if inbox:
        for name_ in DirAccess.get_files_at(inbox):
            if _known(name_): DirAccess.remove_absolute(inbox.path_join(name_))
        DirAccess.remove_absolute(inbox)

func _known(file: String) -> bool:
    return file.length() == 36 and file.left(32).is_valid_hex_number() and file.right(4) in [".req",".res",".tmp"]

func _process(_dt: float) -> void:
    var now := Time.get_ticks_msec()
    if now < next_poll or inbox.is_empty(): return
    next_poll = now + 100
    # Only process one command per interval, including failed commands.
    # A stalled game must never replay old placement requests.
    var dir := DirAccess.open(inbox)
    if not dir: return
    for file in dir.get_files():
        if not _known(file) or dir.is_link(file): continue
        if not file.ends_with(".req"):
            if Time.get_unix_time_from_system() - FileAccess.get_modified_time(inbox.path_join(file)) > 15:
                dir.remove(file)
            continue
        var f := FileAccess.open(inbox.path_join(file), FileAccess.READ)
        if not f: continue
        var body = JSON.parse_string(f.get_as_text()) if f.get_length() <= 2048 else null
        f.close()
        if dir.remove(file) != OK: continue
        if not body is Dictionary: continue
        var now_utc := Time.get_unix_time_from_system()
        if not _number(body.get("expiry"), now_utc, now_utc + 5.): continue
        var result := _call_tool(body.get("name"),body.get("arguments"))
        var temp := Crypto.new().generate_random_bytes(16).hex_encode() + ".tmp"
        var output := FileAccess.open(inbox.path_join(temp),FileAccess.WRITE)
        if output:
            output.store_string(JSON.stringify(result))
            output.close()
            dir.rename(temp, file.left(32) + ".res")
        return

func _number(value, low: float, high: float) -> bool:
    return (value is int or value is float) and is_finite(value) and low <= value and value <= high

func _integer(value, low: int, high: int) -> bool:
    return _number(value,low,high) and int(value) == value

func _pose(screen) -> Dictionary:
    var pose: Transform3D = screen.global_transform
    var euler := pose.basis.orthonormalized().get_euler()
    return {"screen":screen.id+1,"x":pose.origin.x,"y":pose.origin.y,"z":pose.origin.z,
        "yaw":rad_to_deg(euler.y),"pitch":rad_to_deg(euler.x),"roll":rad_to_deg(euler.z),
        "scale":pose.basis.x.length()}

func _scene() -> Dictionary:
    var db = game.db
    var screens := []
    var props := []
    for s in game.monitors.screens.values():
        if s.area == db.area: screens.append(_pose(s))
    for item in db.objects.values():
        if item.area == db.area and not item.holder and not item.on and item.kind in DECOR:
            props.append({"kind":item.kind,"x":item.x,"z":item.z})
            if props.size() == 128: break
    var size: Vector2 = db.dimensions(db.area)
    return {"screens":screens,"decor":props,"player":{"x":db.player.x,"z":db.player.y},
        "bounds":{"x":[-size.x,size.x],"z":[-size.y,size.y]}}

func _call_tool(tool, args) -> Dictionary:
    if not args is Dictionary or not game.initialized or game.busy:
        return {"error":"Island unavailable."}
    if tool == "puffin_scene" and args.is_empty(): return _scene()
    var desk = game.monitors
    if tool == "puffin_notify":
        var status = args.get("status")
        if not status is String or status not in NOTICES or args.size() != (2 if args.has("screen") else 1):
            return {"error":"Unknown status."}
        if Time.get_ticks_msec() < next_notice:
            return {"error":"Wait a moment before sending another notification."}
        var sender := "Agent"
        if args.has("screen"):
            if not _integer(args.screen,1,10) or not desk.screens.has(int(args.screen)-1):
                return {"error":"Choose an existing screen."}
            sender += " on screen %d" % int(args.screen)
        next_notice = Time.get_ticks_msec() + 3000
        game.toast(sender + "   ·   " + NOTICES[status], "agent")
        return {"sent":true}
    if game.mode or game.carry.source or desk.spatial.busy() or desk.mode not in [desk.Mode.WALK, desk.Mode.USE]:
        return {"error":"Finish the current island action first."}
    var bounds: Vector2 = game.db.dimensions(game.db.area)
    if not _number(args.get("x"),-bounds.x,bounds.x) or not _number(args.get("z"),-bounds.y,bounds.y):
        return {"error":"Choose x and z inside the current area."}
    if tool == "puffin_move_screen": return _move(args)
    if tool != "puffin_place_decor" or args.get("kind") not in DECOR or args.size() != 3:
        return {"error":"Invalid tool or arguments."}
    var prop: Dictionary = game.db.create(args.kind, "", Vector2(args.x,args.z))
    var error: String = game.db.direct_move({"put":[prop]},[])
    if error: return {"error":"Placement blocked. Try an open spot on the ground."}
    game.toast("Agent placed %s   ·   Ctrl + Z to undo" % args.kind, "check")
    return {"placed":args.kind,"x":prop.x,"z":prop.z}

func _move(args: Dictionary) -> Dictionary:
    for key in args:
        if key not in ["screen","x","y","z","yaw","pitch","roll","scale"]:
            return {"error":"Unknown screen option."}
    var desk = game.monitors
    if not _integer(args.get("screen"),1,10) or not _number(args.get("y"),0.,15.):
        return {"error":"Invalid screen number or height."}
    var screen = desk.screens.get(int(args.screen)-1)
    if not screen or screen.area != game.db.area or (desk.selected == screen.id and desk.is_focused()):
        return {"error":"Choose an unfocused screen in the current area."}
    var pose := _pose(screen)
    pose.merge(args,true)
    if not _number(pose.scale,.18,4.) or not _number(pose.pitch,-90.,90.) or not _number(pose.yaw,-180.,180.) or not _number(pose.roll,-180.,180.):
        return {"error":"Scale or angle out of range."}
    var basis := Basis.from_euler(Vector3(pose.pitch,pose.yaw,pose.roll) * PI / 180.).scaled(Vector3.ONE * pose.scale)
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
    game.toast("Agent moved screen %d" % int(args.screen), "computer")
    return _pose(screen)
