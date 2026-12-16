extends Node
## One private Rust desktop, ten independent Wayland toplevels and one file
## portal. A slot is reusable. Keep its token for any deferred UI operation.
signal opened(id: int)
signal updated(id: int)
signal frame(id: int)
signal closed(id: int)
signal issue(message: String)
signal indexed

const Seat = preload("res://host/input.gd")
const WindowTexture = preload("res://desktop/window_texture.gd")
const Cursor = preload("res://desktop/app_cursor.gd")
const Catalog = preload("res://host/catalog.gd")
const LIMIT := 10
const PICKER := LIMIT
const PREFIX := "meridian:"

var available := false
var last_error := ""
var active := -1
var windows := {}
var apps: Array = []
var covered_mask := 0

var _native
var _cursor := Cursor.new()
var _catalog := Catalog.new()
var _textures := {}
var _patches := false
var _focus_ready := false
var _waiting: Array = []
var _arrivals: Array = []
var _portal := {}
var _next_sync := 0
var _next_scan := 0

func _ready() -> void:
    set_process(false)
    add_child(_cursor)
    _cursor.set_process(false)
    if OS.get_name() != "Linux" or not ClassDB.class_exists("IslandBridge"):
        _fail("Start Meridian with its Linux launcher to use native apps.")
        return
    _native = ClassDB.instantiate("IslandBridge")
    var result: Variant = JSON.parse_string(_native.configure(ProjectSettings.globalize_path("user://sessions")))
    if not result is Dictionary or not result.get("ready",false):
        _fail("Another session may have this Meridian profile open.")
        _native = null
        return
    available = true
    set_app_theme("dark")
    _cursor.setup(_native)
    _patches = _native.has_method("desktop_texture_frame") and WindowTexture.supported()
    if not OS.get_environment("PUFFIN_APP_HZ"):
        var hz := DisplayServer.screen_get_refresh_rate(get_window().current_screen)
        if is_finite(hz) and hz >= 30.:
            OS.set_environment("PUFFIN_APP_HZ", str(clampi(roundi(hz),30,240)))
    refresh_apps()

func _fail(message: String) -> bool:
    last_error = message
    issue.emit(message)
    return false

func _call(action: String, id := -1, arg := "") -> Dictionary:
    if not available: return {"error":"The native desktop is offline."}
    var reply: Variant = JSON.parse_string(_native.desktop_command(0,action,id,arg))
    return reply if reply is Dictionary else {"error":"No response from the compositor."}

func refresh_apps() -> void:
    if available: _scan("catalog")

func _scan(action: String) -> void:
    var result := _call(action,-1,_catalog.revision)
    _next_scan = Time.get_ticks_msec()+100 if result.get("pending",false) else 0
    if _next_scan: set_process(true)
    if result.has("apps"):
        apps = _catalog.update(result)
        indexed.emit()
    if result.has("error"): _fail(result.error)

func set_app_theme(mode: String) -> bool:
    if not available or not _native.has_method("set_app_theme"):
        return false
    var result: Variant = JSON.parse_string(_native.set_app_theme(mode))
    return result is Dictionary and result.get("theme") == mode

func app_icon(kind: String) -> Texture2D:
    return _catalog.icon(kind)

func info(id: int) -> Dictionary:
    return windows.get(id,{})

func texture(id: int) -> Texture2D:
    return _textures.get(id)

func _slot(token: String) -> int:
    if token:
        for id: int in windows:
            if windows[id].token == token: return id
    return -1

func _free() -> int:
    for id in LIMIT:
        if not windows.has(id): return id
    return -1

func launch(kind: String, workspace := "main", fresh := true, options := {}) -> int:
    if not available: return -1
    if _portal:
        _fail("Finish choosing a file before opening an app.")
        return -1
    last_error = ""
    var taken := {}
    for id: int in windows:
        var other: Dictionary = windows[id]
        if other.kind == kind and other.workspace == workspace:
            if not fresh:
                focus(id)
                return id
            taken[other.instance] = true
    var slot := _free()
    if slot < 0 or windows.size() >= LIMIT-1 or _arrivals:
        _fail("Nine windows open. Close one to launch another app. One slot is reserved for dialogs.")
        return -1
    var instance := 0
    while taken.has(instance): instance += 1
    var request := {"kind":kind,"computer":PREFIX+workspace,"instance":instance}
    request.merge(options) # Options cannot replace the profile or app identity.
    var result := _call("launch",-1,JSON.stringify(request))
    if result.has("error"):
        _fail(result.error)
        return -1
    var previous := _slot(result.token)
    if previous >= 0:
        focus(previous)
        return previous
    return _bind(slot,result.token,true)

func _bind(id: int, token: String, select: bool) -> int:
    var data := _call("bind",id,token)
    if data.has("error"):
        if select: _fail(data.error)
        return -1
    windows[id] = _record(id,data)
    covered_mask &= ~(1 << id)
    set_process(true)
    if select: focus(id)
    opened.emit(id)
    return id

func _record(id: int, data: Dictionary) -> Dictionary:
    var label: String = _catalog.names.get(data.kind,data.exe)
    # Configure requests aren't real pixels. Until the next commit, hit test
    # the current texture even when the requested size is different.
    var size := Vector2i(texture(id).get_size()) if texture(id) else Vector2i(data.width,data.height)
    var owner := _slot(data.get("opener",""))
    return {"id":id, "token":data.token, "kind":data.kind, "name":label,
        "title":data.title if data.title and data.title != data.exe else label,
        "workspace":str(data.computer).trim_prefix(PREFIX), "instance":int(data.instance),
        "size":size, "width":size.x, "height":size.y, "state":data.state,
        "resizable":data.resizable, "minimized":data.suspended or data.minimized,
        "opener":owner, "parent":_slot(data.get("parent","")), "modal":data.get("modal",false)}

func _sync() -> void:
    for data: Dictionary in _call("info").get("monitors",[]):
        var id := int(data.id)
        if info(id).get("token") != data.token: continue
        if data.state in ["closed","error"]:
            if _portal and _portal.slot == id: _finish_picker({},true)
            if data.has("error"): _fail(data.error)
            _forget(id)
            continue
        if data.minimized and not data.suspended:
            minimize(id)
            continue
        var current := _record(id,data)
        if windows[id] != current:
            windows[id] = current
            updated.emit(id)

func _forget(id: int) -> void:
    if active == id: blur()
    if _cursor.slot == id: leave()
    if id != PICKER: _call("release",id)
    windows.erase(id)
    _textures.erase(id)
    covered_mask &= ~(1 << id)
    closed.emit(id)

func close(id: int) -> bool:
    if not windows.has(id): return false
    if id == PICKER:
        _finish_picker({},true)
        return true
    # xdg_toplevel.close is a request. A dirty editor can still ask to save.
    var result := _call("close",id)
    if result.has("error"): return _fail(result.error)
    _next_sync = 0
    return true

func resize(id: int, pixels: Vector2i) -> bool:
    if not info(id).get("resizable",false): return false
    if pixels.x < 64 or pixels.y < 64 or pixels.x > 8192 or pixels.y > 8192 or pixels.x*pixels.y > 8192*4320:
        return false
    return _call("resize",id,"%dx%d" % [pixels.x,pixels.y]).get("requested",false)

func minimize(id: int, hidden := true) -> bool:
    if not windows.has(id) or id == PICKER: return false
    if _portal and _portal.slot == id: return false
    if windows[id].minimized == hidden: return true
    if active == id: blur()
    if _cursor.slot == id: leave()
    var result := _call("suspend" if hidden else "resume",id)
    if result.has("error"): return _fail(result.error)
    windows[id].minimized = hidden
    if not hidden: covered_mask &= ~(1 << id)
    updated.emit(id)
    return true

func _blocked(id: int) -> bool:
    if _portal and id != PICKER: return true
    for other: Dictionary in windows.values():
        if other.modal and other.parent == id and not other.minimized: return true
    return false

func focus(id: int) -> bool:
    if not windows.has(id) or _blocked(id): return false
    if active == id: return true
    if windows[id].minimized and not minimize(id,false): return false
    blur()
    active = id
    covered_mask &= ~(1 << id)
    if texture(id): _connect_seat()
    return true

func _connect_seat() -> void:
    var result := _call("picker_focus" if active == PICKER else "focus",active)
    if result.has("error"): return
    _focus_ready = true
    for pending: Variant in _waiting:
        if pending is String: Seat.text(_native,active,pending)
        else: Seat.send(_native,active,pending)
    _waiting.clear()

func blur() -> void:
    leave()
    if _focus_ready: _call("picker_blur" if active == PICKER else "blur",active)
    _waiting.clear()
    _focus_ready = false
    active = -1

func key(event: InputEventKey) -> bool:
    if active < 0: return false
    if _focus_ready: return Seat.send(_native,active,event)
    if not event.echo and _waiting.size() < 128: _waiting.append(event.duplicate())
    return true

func type_text(value: String) -> bool:
    if active < 0: return false
    if _focus_ready: return Seat.text(_native,active,value)
    if _waiting.size() >= 128: return false
    _waiting.append(value)
    return true

func pointer(id: int, event: InputEventMouse, pixel: Vector2i) -> bool:
    if not texture(id) or windows[id].minimized or _blocked(id): return false
    if active != id:
        if event is InputEventMouseMotion:
            _cursor.hover(id,pixel)
            return true
        if not event is InputEventMouseButton or not event.pressed or not focus(id): return false
    if not _focus_ready: return false
    return Seat.pointer(_native,_cursor,id,event,pixel)

func leave() -> void:
    _cursor.leave()

func _process(_delta: float) -> void:
    var now := Time.get_ticks_msec()
    if _next_scan and now >= _next_scan: _scan("catalog_poll")
    if not windows and not _arrivals:
        if not _next_scan: set_process(false)
        return
    var mask := covered_mask & ((1 << LIMIT)-1)
    if _portal: mask &= ~(1 << int(_portal.slot))
    var reply := _call("pump",mask)
    if now >= _next_sync or reply.get("refresh",false):
        _next_sync = now + 150
        _sync()
    if reply.has("opened"):
        _arrivals.append_array(reply.opened)
        if windows.size() >= LIMIT-1:
            for child: Dictionary in reply.opened:
                if not child.get("parent","") and not child.get("modal",false):
                    _fail("Close a window to show the waiting app.")
                    break
    if reply.has("portal"): _picker(reply.portal)
    # Never redirect the matching button-up to a window just created by
    # the current drag. The compositor continues pumping all clients here.
    while _arrivals and not _portal and not Input.get_mouse_button_mask():
        var free := _free()
        if free < 0: break
        # An unsaved editor still needs somewhere to ask to save at capacity.
        var take := 0
        if windows.size() >= LIMIT-1:
            take = _arrivals.find_custom(func(row): return row.get("modal",false) or row.get("parent","")!="")
            if take < 0: break
        var item: Dictionary = _arrivals.pop_at(take)
        if _slot(item.token) < 0:
            _bind(free,item.token,active >= 0 and _slot(item.get("opener","")) == active)
    if _portal:
        var result := _call("picker_result",PICKER)
        if result.get("status") != "pending":
            _finish_picker(result)
        elif not texture(PICKER) and now > _portal.deadline:
            _finish_picker({},true)
            _fail("Files took too long to open.")
    var covered := int(reply.get("covered",0))
    for id: int in windows.keys():
        if windows.has(id) and not windows[id].minimized and not (covered & (1 << id)):
            _present(id)

func _present(id: int) -> void:
    var previous := texture(id)
    var version: int = previous.sequence if previous is WindowTexture else 0
    var partial := _patches and id != PICKER
    var packet: Array = _native.desktop_texture_frame(id,version) if partial else _native.desktop_frame(id)
    if packet.is_empty(): return
    var size: Vector2i = packet[0]
    var image: Texture2D
    if partial:
        image = previous if previous is WindowTexture and previous.get_size() == Vector2(size) else WindowTexture.new()
        if not image.upload(packet):
            _patches = false
            partial = false
            if packet.size() > 5: packet = _native.desktop_texture_frame(id,0)
            if not packet: return
            size = packet[0]
    if not partial:
        var pixels := Image.create_from_data(size.x,size.y,false,Image.FORMAT_RGBA8,packet[1])
        if previous is ImageTexture and previous.get_size() == Vector2(size):
            previous.update(pixels)
            image = previous
        else:
            image = ImageTexture.create_from_image(pixels)
    _textures[id] = image
    if id == active and not _focus_ready: _connect_seat()
    var record: Dictionary = windows[id]
    if record.size != size or record.state != "live":
        record.state = "live"
        record.size = size
        record.width = size.x
        record.height = size.y
        updated.emit(id)
    frame.emit(id)

# Browser Open and Save requests have an out-of-band token and a dedicated
# private seat. Never route a chooser result to a later occupant of its slot.
func _picker(request: Dictionary) -> void:
    if request.get("cancelled",false):
        if _portal and _portal.id == request.id and _portal.token == request.token:
            _finish_picker({},true,false)
        return
    var owner := int(request.slot)
    if active != owner or info(owner).get("token") != request.token:
        _reply(request,{"status":"cancelled"})
        return
    var size := Vector2i(920,620)
    request.width = size.x
    request.height = size.y
    var result := _call("picker_start",PICKER,JSON.stringify(request))
    if result.has("error"):
        _reply(request,{"status":"error"})
        _fail(result.error)
        return
    blur()
    _portal = {"id":request.id,"slot":owner,"token":request.token,"deadline":Time.get_ticks_msec()+15000}
    windows[PICKER] = {"id":PICKER, "token":"picker-"+request.token, "kind":"nautilus", "name":"Files",
        "title":str(request.title).strip_escapes().left(160) if request.title else "Choose a file",
        "workspace":windows[owner].workspace, "instance":0, "size":size,"width":size.x,"height":size.y,
        "state":"starting", "resizable":true,"minimized":false,"opener":owner,"parent":owner,"modal":true}
    focus(PICKER)
    opened.emit(PICKER)

func _reply(request: Dictionary, response: Dictionary) -> void:
    response.id = request.id
    response.token = request.token
    var result := _call("portal_reply",int(request.slot),JSON.stringify(response))
    if result.has("error") and response.status == "ok":
        _reply(request,{"status":"error"})
        _fail("The app could not receive this selection.")

func _finish_picker(result: Dictionary, cancel := false, send := true) -> void:
    if not _portal: return
    if active == PICKER: blur()
    if cancel: _call("picker_cancel",PICKER)
    if send:
        if result.has("error"): _fail(result.error)
        _reply(_portal,result if result.has("status") else {"status":"cancelled" if cancel else "error"})
    var owner: int = _portal.slot
    _portal.clear()
    _forget(PICKER)
    if active < 0: focus(owner)

func shutdown() -> void:
    if not available: return
    set_process(false)
    blur()
    _call("shutdown")
    available = false
    _portal.clear()
    _textures.clear()
    _arrivals.clear()
    windows.clear()
    _native = null

func _exit_tree() -> void:
    shutdown()


func has_waiting_clients() -> bool:
    return not _arrivals.is_empty() or not _portal.is_empty()
