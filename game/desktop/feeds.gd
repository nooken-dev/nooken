extends Node
## A player-approved window lives only in this game session. Geometry and
## input are in the cropped client coordinate system, independent of DPI.
const WindowTexture = preload("res://desktop/window_texture.gd")
const Stats=preload("res://desktop/stats.gd")
# Extra information for the nested Wayland keyboard (platform/linux/bridge/src/desktop.rs).
const VK_KP_ENTER := 0x10d
const MOD_KP_NAV := 1 << 4
const VK={
    KEY_ESCAPE:27,KEY_TAB:9,KEY_BACKSPACE:8,KEY_ENTER:13,KEY_KP_ENTER:13,
    KEY_INSERT:45,KEY_DELETE:46,KEY_HOME:36,KEY_END:35,KEY_PAGEUP:33,KEY_PAGEDOWN:34,
    KEY_LEFT:37,KEY_UP:38,KEY_RIGHT:39,KEY_DOWN:40,KEY_CAPSLOCK:20,KEY_NUMLOCK:144,
    KEY_SHIFT:16,KEY_CTRL:17,KEY_ALT:18,KEY_META:91,KEY_MENU:93,KEY_SPACE:32,
    KEY_KP_MULTIPLY:106,KEY_KP_ADD:107,KEY_KP_SUBTRACT:109,KEY_KP_PERIOD:110,KEY_KP_DIVIDE:111,
    KEY_SEMICOLON:186,KEY_EQUAL:187,KEY_PLUS:187,KEY_COMMA:188,KEY_MINUS:189,KEY_PERIOD:190,
    KEY_SLASH:191,KEY_QUOTELEFT:192,KEY_BRACKETLEFT:219,KEY_BACKSLASH:220,KEY_BRACKETRIGHT:221,KEY_APOSTROPHE:222
}
var app
var native
var desktop_command_override: Callable
var present_exposed: Callable
var host:int
var active:=-1
var _scroll_remainder := Vector2.ZERO
# Linux touchpad scrolling: Godot drops the Wayland lift-off event, so a short
# pause stands in for it. Apps glide after a flick only once they hear it.
const FINGER_LIFT_MS := 50
var _finger_slot := -1
var _finger_pixel := Vector2i.ZERO
var _finger_at := 0
var clients:Dictionary={}
var images:Dictionary={}
var pending_resizes: Dictionary[int, Dictionary] = {}
var stats=Stats.new()
var cursor=preload("res://desktop/app_cursor.gd").new()
var direct=preload("res://desktop/direct_display.gd").new()
var running:=false
var nested := preload("res://desktop/platform.gd").wayland()
var _has_apps := false
var _closed_only := false
var _patches := false
var _threaded_patches := false
var _queued_uploads := {}
var next_update:=0
var next_counter:=0
var _resource_sample: Dictionary = {}
var _resource_users: Dictionary[Node, bool] = {}
var last_problem:=""
var _previews := {}
var _process_frame := -1
var _frame_start_usec := 0
signal agent_snapshot(monitors:Array,detached:Array)

func setup(controller):
    app=controller
    native=app.db.native
    _patches = (nested or OS.get_name()=="macOS") and is_instance_valid(native) and native.has_method("desktop_texture_frame") and WindowTexture.supported()
    _threaded_patches = _patches and not RenderingServer.is_on_render_thread()
    if nested and OS.get_environment("NOOKEN_APP_HZ").is_empty():
        # Give each private Wayland output the display's actual cadence.
        var hz := DisplayServer.screen_get_refresh_rate(get_window().current_screen)
        if is_finite(hz) and hz >= 30.:
            OS.set_environment("NOOKEN_APP_HZ",str(clampi(roundi(hz),30,240)))
    host=0 if nested else DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
    add_child(stats)
    add_child(cursor)
    if nested: cursor.setup(native)
    else: cursor.set_process(false)
    direct.setup(self)
    running=true
    set_process(false)

func _call(action:String,id:=-1,argument:="")->Dictionary:
    if not running:return {"error":L10n.text("Monitors are closed.")}
    if desktop_command_override.is_valid():
        var response: Variant = desktop_command_override.call(action,id,argument)
        if response is Dictionary: return response
    var value=JSON.parse_string(native.desktop_command(host,action,id,argument))
    if value is Dictionary:return value
    return {"error":L10n.text("Could not reach the app.")}

func windows()->Array:
    var result:=_call("list")
    last_problem=result.get("error","")
    return result.get("windows",[])

func select_agent(token: String, session: String) -> bool:
    if not nested or not running or not token or not session: return false
    return _call("agent_select",-1,JSON.stringify([token,session])).get("requested",false)

func answer_agent_permission(token: String, session: String, request: String, approve: bool) -> bool:
    if not nested or not token or not session or not request: return false
    return _call("agent_permission",-1,JSON.stringify([token,session,request,approve])).get("requested",false)

# One upload per hosted guest, even when the window has many workers. Never
# hand a sibling the old image or update its texture with a different page.
func agent_preview(token: String, session := "") -> Texture2D:
    if not nested or not running or not native.has_method("desktop_agent_preview"): return null
    var now := Time.get_ticks_msec()
    var item: Dictionary = _previews.get(token,{})
    if now<item.get("next",0): return item.get("image") if item.get("owner","")==session else null
    var frame: Array = native.desktop_agent_preview(token,item.get("serial",0))
    if frame.is_empty():
        item.clear()
    elif frame.size() in [4,5]:
        var owner: String = frame[4] if frame.size()==5 else ""
        if item.get("owner","")!=owner: item.clear()
        item.owner = owner
        var image := Image.create_from_data(frame[1],frame[2],false,Image.FORMAT_RGBA8,frame[3])
        var texture: ImageTexture = item.get("image")
        if texture and texture.get_size()==Vector2(image.get_size()):
            texture.update(image)
        else:
            item.image = ImageTexture.create_from_image(image)
        item.serial = frame[0]
    item.next = now+90
    _previews[token] = item
    return item.get("image") if item.get("owner","")==session else null

func launch(kind:String,computer:="",instance:=0,options:={}) -> Dictionary:
    var request := {"kind":kind,"computer":computer,"instance":instance}
    request.merge(options)
    var argument := JSON.stringify(request) if nested else kind
    var reply := _call("launch",-1,argument)
    if nested and reply.get("started",false):
        _has_apps = true
        _closed_only = false
        set_process(true)
    return reply

func has_nested_apps()->bool:
    return nested and _has_apps and _call("pump").get("count",0)>0

func suspend(id: int, hidden: bool) -> Dictionary:
    if not nested or not clients.has(id): return {"error":L10n.text("No Linux app on this screen.")}
    if hidden and cursor.slot == id: cursor.leave()
    if hidden and active == id: blur()
    var result := _call("suspend" if hidden else "resume",id)
    if not result.has("error"):
        clients[id].suspended = hidden
        clients[id].minimized = hidden
        if hidden: _erase_texture(id)
    return result

func close_app(id:int)->Dictionary:
    return _call("close",id)

func close_computers(owners: Array) -> Dictionary:
    return _call("close_computers",-1,JSON.stringify(owners))

func copy_computer(source: String, destination: String, copy: String) -> Dictionary:
    return _call("copy_computer",-1,JSON.stringify([source,destination,copy]))

func copy_computer_status() -> Dictionary:
    return _call("copy_computer_status")

func launch_status()->Dictionary:
    return _call("launch_status")

func cancel_launch()->void:
    _call("cancel_launch")

func resize_client(id:int,pixels:Vector2i)->Dictionary:
    var reply := _call("resize",id,"%dx%d"%[pixels.x,pixels.y])
    if nested and reply.get("requested",false):
        # A configure can outlive its view. Match NookenWindowInteraction's
        # deadline in case the client declines the requested size.
        pending_resizes[id] = {"pixels":pixels, "until":Time.get_ticks_msec() + 1800}
    return reply

func bind_window(id:int,token:String)->Dictionary:
    if cursor.slot==id: cursor.leave()
    if direct.slot==id: direct.stop()
    var response:=_call("bind",id,token)
    if response.has("error"):return response
    if active==id:
        _scroll_remainder = Vector2.ZERO
        active=-1
    clients[id]=response
    _erase_texture(id)
    next_update=0
    _closed_only = false
    set_process(true)
    return response

func release(id:int)->void:
    if cursor.slot==id: cursor.leave()
    if active==id:blur()
    _erase_texture(id)
    clients.erase(id)
    _call("release",id)
    if OS.get_name()=="macOS":agent_snapshot.emit(clients.values(),[])
    if clients.is_empty() and not stats.enabled and not _has_apps:set_process(false)

func focus(id:int)->bool:
    if not clients.has(id):return false
    if active==id:return true
    _scroll_remainder = Vector2.ZERO
    direct.stop()
    var reply:=_call("focus",id)
    active=int(reply.get("active",-1))
    last_problem=reply.get("error","")
    return active==id

## Offers a PNG to the focused app as its next paste. True when it accepted.
func paste_image(id:int,path:String)->bool:
    return active==id and bool(_call("clipboard_image",id,path).get("copied",false))

func blur()->void:
    _scroll_remainder = Vector2.ZERO
    cursor.leave()
    if is_instance_valid(app) and nested: app.work_focus.end_burst()
    direct.stop()
    if active!=-1:_call("blur")
    active=-1

func show_on_desktop(id:int)->Dictionary:
    blur()
    var reply := _call("desktop",id)
    if OS.get_name()=="macOS" and not reply.has("error"): release(id)
    return reply

func texture(id:int)->Texture2D:
    return images.get(id)

func current_image(id:int, image:Texture2D) -> bool:
    if not image or image != images.get(id) or pending_resizes.has(id) or _queued_uploads.has(id): return false
    var record:Dictionary = info(id)
    return record.get("state") == "live" and record.get("mapped",false) and record.get("frames",0) > 0 \
        and record.get("width") == image.get_width() and record.get("height") == image.get_height() \
        and not record.get("picture",false) and not record.get("suspended",false) and not record.get("minimized",false)

func info(id:int)->Dictionary:
    return clients.get(id,{})

func copy_text(id: int, text: String) -> bool:
    return active == id and _call("clipboard_text",id,text).get("copied",false)

func pointer(id:int,event:InputEventMouse,pixel:Vector2i)->bool:
    if active!=id:return false
    if nested and event is InputEventMouseButton and event.pressed: app.work_focus.input_burst()
    return _send_pointer(id,event,pixel)

func scroll(id: int, event: InputEventWithModifiers, pixel: Vector2i, delta: Vector2) -> bool:
    if active != id or id < 0 or not native.has_method("desktop_scroll") or not delta.is_finite():
        return false
    var mods := (1 if event.shift_pressed else 0) | (2 if event.ctrl_pressed else 0) | \
        (4 if event.alt_pressed else 0) | (8 if event.meta_pressed else 0)
    if event is InputEventPanGesture and OS.get_name() == "Linux":
        mods |= 16
        _finger_slot = id
        _finger_pixel = pixel
        _finger_at = Time.get_ticks_msec()
    # Apps take whole pixels. Carry fractional input only within this focus.
    var amount := delta + _scroll_remainder
    var pixels := Vector2i(amount.round())
    _scroll_remainder = amount - Vector2(pixels)
    if pixels == Vector2i.ZERO: return true
    return native.desktop_scroll(id, pixel, pixels, mods)

# Tell the app the fingers lifted once touchpad travel pauses.
func _finish_finger_scroll(now: int) -> void:
    if _finger_slot < 0 or now - _finger_at < FINGER_LIFT_MS: return
    if active == _finger_slot and native.has_method("desktop_scroll"):
        native.desktop_scroll(_finger_slot, _finger_pixel, Vector2i.ZERO, 16)
    _finger_slot = -1

# A modal file chooser has a private seat outside the player's app slots.
# It uses the same input codes once its own keyboard focus is confirmed.
func _send_pointer(id:int,event:InputEventMouse,pixel:Vector2i)->bool:
    var code:=0
    if event is InputEventMouseButton:
        code=event.button_index
        if not event.pressed:
            if code in [4,5,6,7]:return true
            code=-code
        elif code in [4,5,6,7] and OS.get_name() in ["macOS","Linux"] and native.has_method("desktop_scroll"):
            # Godot converts precise, unphased Mac wheel input to 32 px units.
            # On Linux a factor of 1 is one notch, which apps expect as 15 units.
            var direction: Vector2 = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT][code-4]
            var notch := 32. if OS.get_name()=="macOS" else 15.
            # Wheel input takes a separate native path. Keep the same
            # Wayland cursor claim as a motion or click over this client.
            var scrolled := scroll(id,event,pixel,direction * event.factor * notch)
            if scrolled: cursor.track(id)
            return scrolled
        elif event.double_click and code<=3:code+=10
    elif not event is InputEventMouseMotion:return false
    var buttons:=(4 if event.shift_pressed else 0)|(8 if event.ctrl_pressed else 0)
    if event.button_mask&MOUSE_BUTTON_MASK_LEFT or code in [1,11]:buttons|=1
    if event.button_mask&MOUSE_BUTTON_MASK_RIGHT or code in [2,12]:buttons|=2
    if event.button_mask&MOUSE_BUTTON_MASK_MIDDLE or code in [3,13]:buttons|=16
    if event.button_mask&(1 << (MOUSE_BUTTON_XBUTTON1-1)):buttons|=32
    if event.button_mask&(1 << (MOUSE_BUTTON_XBUTTON2-1)):buttons|=64
    var sent:bool = native.desktop_pointer(id,code,pixel,buttons)
    if sent: cursor.track(id)
    return sent

static func virtual_key(keycode:int)->int:
    if (keycode>=KEY_0 and keycode<=KEY_9) or (keycode>=KEY_A and keycode<=KEY_Z):return keycode
    if keycode>=KEY_F1 and keycode<=KEY_F24:return keycode-KEY_F1+112
    if keycode>=KEY_KP_0 and keycode<=KEY_KP_9:return keycode-KEY_KP_0+96
    return VK.get(keycode,0)

func key(id:int,event:InputEventKey)->bool:
    if id!=active:return false
    var accepted := _send_key(id,event)
    if accepted and nested and event.pressed and not event.echo:
        var typing := not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed) and \
            (event.unicode >= 32 or event.keycode in [KEY_BACKSPACE,KEY_DELETE])
        app.work_focus.input_burst(typing)
    return accepted

func _send_key(id:int,event:InputEventKey)->bool:
    var keycode:=virtual_key(event.keycode)
    if not keycode:keycode=virtual_key(event.physical_keycode)
    var mods:=(1 if event.shift_pressed else 0)|(2 if event.ctrl_pressed else 0)|(4 if event.alt_pressed else 0)|(8 if event.meta_pressed else 0)
    if nested:
        # Godot reports the actual keypad switch separately from the logical
        # symbol. Keep the switch stable if Num Lock changes before key-up.
        var physical: int = event.physical_keycode if event.physical_keycode else event.keycode
        if physical == KEY_KP_ENTER:
            keycode = VK_KP_ENTER
        elif (physical >= KEY_KP_0 and physical <= KEY_KP_9) or physical == KEY_KP_PERIOD:
            keycode = virtual_key(physical)
            if event.keycode in [KEY_INSERT, KEY_END, KEY_DOWN, KEY_PAGEDOWN, KEY_LEFT, KEY_CLEAR,
                    KEY_RIGHT, KEY_HOME, KEY_UP, KEY_PAGEUP, KEY_DELETE]:
                mods |= MOD_KP_NAV
    return native.desktop_key(id,keycode,event.unicode,event.pressed,mods,event.echo)

func type_text(id:int,text:String)->bool:
    return active==id and native.desktop_text(id,text)

# The diagnostics overlay and the Watch share the same native sampler.
func resource_metrics(consumer: Node) -> Dictionary:
    _resource_users[consumer] = true
    var now := Time.get_ticks_usec()
    if now >= next_counter:
        next_counter = now + 450000
        _resource_sample = _call("metrics", -1, RenderingServer.get_video_adapter_name() if nested else "")
    return _resource_sample

func release_resource_metrics(consumer: Node) -> void:
    if _resource_users.erase(consumer) and _resource_users.is_empty():
        _call("end_metrics")
        _resource_sample.clear()
        next_counter = 0

func toggle_stats():
    if stats.enabled:
        stats.stop()
        release_resource_metrics(stats)
    else:
        refresh()
        var shortcut := "Win + F9" if nested else "F9"
        var workspace = app.monitors.workspace
        var bindings = workspace.keys.bindings if nested and workspace else null
        if bindings:
            shortcut = bindings.hint("desktop_stats")
            if shortcut.is_empty(): shortcut = bindings.hint("stats")
        stats.start(clients,shortcut)
        next_counter=0
    set_process(stats.enabled or _has_apps or (not _closed_only and not clients.is_empty()))

func refresh():
    var result:=_call("info")
    if result.has("error"):return
    active=int(result.active)
    for snap:Dictionary in result.monitors:
        var id:=int(snap.id)
        if not clients.has(id):continue
        if pending_resizes.has(id) and Time.get_ticks_msec() >= pending_resizes[id].until:
            pending_resizes.erase(id)
        if _queued_uploads.has(id):
            # Capture counters can move ahead of the texture still on screen.
            var published:Dictionary = clients[id]
            for key:String in ["frames","width","height"]:
                snap[key] = published.get(key,0)
        clients[id]=snap
        if snap.state in ["closed","error","paused","minimized"]:
            _erase_texture(id)
            if snap.state == "closed" and _finger_slot == id: _finger_slot = -1
    # The bridge keeps final slot records until rebind. Stop polling only
    # after the last status arrives and the pump has no detached clients.
    if nested and not _has_apps and not clients.is_empty():
        _closed_only = clients.values().all(func(record): return record.get("state") == "closed")
        if _closed_only:
            _previews.clear()
            direct.stop()
            app.work_focus.end_burst()
            if not stats.enabled: set_process(false)
    if nested or OS.get_name()=="macOS":agent_snapshot.emit(result.monitors,result.get("detached_agents",[]))

static func frame_texture(packet:Array,previous:Texture2D)->Texture2D:
    if packet[1] is Texture2D:return packet[1]
    if not packet[1] is PackedByteArray:return null
    # Wayland SHM and the Windows Vulkan compatibility path supply RGBA.
    var dimensions:Vector2i=packet[0]
    var image:=Image.create_from_data(dimensions.x,dimensions.y,false,Image.FORMAT_RGBA8,packet[1])
    if previous is ImageTexture and previous.get_size()==Vector2(dimensions):
        previous.update(image)
        return previous
    return ImageTexture.create_from_image(image)

func _erase_texture(id:int) -> void:
    pending_resizes.erase(id)
    _queued_uploads.erase(id)
    images.erase(id)

func _wake_canvas() -> void:
    # RenderingDevice uploads do not wake an idle canvas on their own.
    if OS.low_processor_usage_mode and app.monitors.workspace:
        app.monitors.workspace.queue_redraw()

func _publish_frame(id:int,image:Texture2D,packet:Array,stamp:int,upload_usec:int) -> void:
    if not image: return
    var dimensions:Vector2i = packet[0]
    var record:Dictionary = clients[id]
    if pending_resizes.has(id) and pending_resizes[id].pixels == dimensions:
        pending_resizes.erase(id)
    images[id] = image
    record.frames = packet[2]
    record.width = dimensions.x
    record.height = dimensions.y
    record.state = "live"
    if stats.enabled:
        var bytes := -1
        if packet[1] is int: bytes = packet[1]
        if packet[1] is PackedByteArray: bytes = packet[1].size()
        stats.received(id,dimensions,packet[3],stamp,packet[4]+upload_usec,bytes)

func _publish_upload(id:int,job:Dictionary,result:Dictionary) -> void:
    _queued_uploads.erase(id)
    var image:WindowTexture = job.image
    if result.written:
        var packet:Array = result.packet
        image.confirm_upload(packet)
        if images.get(id)!=image: _wake_canvas()
        _publish_frame(id,image,packet,job.stamp,result.upload_usec)
        return
    # A failed patch cannot be used as the base for any subsequent damage.
    _patches = false
    var full:Array = native.desktop_texture_frame(id,0)
    if full.is_empty(): return
    var started := Time.get_ticks_usec()
    var fallback := frame_texture(full,images.get(id))
    _publish_frame(id,fallback,full,started,Time.get_ticks_usec()-started)

func _single_running_client() -> bool:
    var count := 0
    for id:int in clients:
        var record:Dictionary = clients[id]
        if record.state in ["closed","error","paused","minimized"] or record.get("suspended",false): continue
        count += 1
        if count>1: return false
    return true

# Sample before pumping the clients. A resize can take several milliseconds
# to upload. Every transform and hit target drawn together uses this instant.
func frame_time_usec() -> int:
    if _process_frame == Engine.get_process_frames(): return _frame_start_usec
    return Time.get_ticks_usec()


# Remember textures that may become visible after the pump. The island
# watches floating siblings in Focus. The sandbox also moves its camera.
func _watch_exposure(covered: Dictionary) -> void:
    var space = app.monitors.workspace
    if not space or not space.showing: return
    var custom := present_exposed.is_valid()
    if not custom and (not app.work_focus.active or space.tiled): return
    var occluded: Dictionary[int, Texture2D] = {}
    for id: int in covered:
        if not images.has(id): continue
        if not custom:
            var view = space.views.get(id)
            if not view or not view.visible: continue
        occluded[id] = images[id]
    if not occluded.is_empty():
        get_tree().create_timer(0.).timeout.connect(_check_exposure.bind(occluded), CONNECT_DEFERRED)


# A camera move or window change can reveal a texture after this tick's
# pump. Check once after idle timers and tweens, while a resized client can
# still refit and redraw. frame_pre_draw is too late to replace it.
func _check_exposure(occluded: Dictionary[int, Texture2D]) -> void:
    if not running or not app.monitors.workspace: return
    var slots: Array[int] = app.monitors.workspace.covered_slots()
    for id in slots: occluded.erase(id)
    if occluded.is_empty(): return
    # A negative slot updates coverage without consuming any frontend events.
    _call("pump", -1, JSON.stringify(slots))
    for id in occluded:
        # A suspend, close or rebind can invalidate the original publication.
        var record := info(id)
        if images.get(id) != occluded[id] or _queued_uploads.has(id) \
                or record.get("state") != "live" or record.get("suspended", false): continue
        _refresh_exposed(id, occluded[id])
        if present_exposed.is_valid(): present_exposed.call(id)


func _refresh_exposed(id: int, previous: Texture2D) -> void:
    var packet: Array = native.desktop_frame(id)
    if packet.is_empty(): return
    var stamp := Time.get_ticks_usec()
    var image := previous
    if not (image is WindowTexture and image.get_size() == Vector2(packet[0]) and image.update_full(packet)):
        image = frame_texture(packet, image)
    _publish_frame(id, image, packet, stamp, Time.get_ticks_usec() - stamp)
    if not image or present_exposed.is_valid() or not app.monitors.screens.has(id): return
    var screen = app.monitors.screens[id]
    if image != previous: screen.present(clients[id], image)
    if app.companions.has_app(id): app.companions.update_app(id, screen, clients[id])
    elif image != previous: app.monitors.workspace.update_view(id, screen, clients[id])


func _process(_dt:float):
    var start:=Time.get_ticks_usec()
    if not running:return
    _process_frame = Engine.get_process_frames()
    _frame_start_usec = start
    if stats.enabled:stats.begin(start)
    if not _closed_only: _process_clients(start)
    if stats.enabled:
        stats.resources(resource_metrics(stats))
        stats.end(start,clients)

func _process_clients(start: int) -> void:
    _finish_finger_scroll(Time.get_ticks_msec())
    if _previews and start>=next_update:
        var now := Time.get_ticks_msec()
        for token: String in _previews.keys():
            if now>_previews[token].next+500: _previews.erase(token)
    if nested: app.work_focus.end_burst(start)
    var covered := {}
    if _has_apps:
        # Disconnecting a monitor keeps its Linux app available in the picker.
        # Its private compositor must continue to dispatch client events.
        var slots: Array[int] = app.monitors.workspace.covered_slots() if app.monitors.workspace else []
        var reply := _call("pump",0,JSON.stringify(slots))
        # Older bridges need desktop_frame to service these clients. Only
        # skip an upload after the native pump acknowledges a covered slot.
        var hidden = reply.get("covered",[])
        if hidden is Array:
            for id in hidden: covered[int(id)] = true
        if not covered.is_empty(): _watch_exposure(covered)
        if reply.get("refresh",false):
            next_update = 0
            app.monitors.workspace._next_check = 0
        if reply.has("opened"): app.monitors.workspace.native_windows.arrive(reply.opened)
        if reply.has("portal"): app.portal_picker.call_deferred(reply.portal)
        if reply.has("app_open"): app.monitors.workspace.open_request.call_deferred(reply.app_open)
        _has_apps = reply.get("count",0)>0
        if not _has_apps and clients.is_empty() and not stats.enabled:
            _previews.clear()
            agent_snapshot.emit([],[])
            set_process(false)
    var direct_id: int = direct.update(covered)
    var threaded_damage := _threaded_patches and _single_running_client()
    for id:int in clients:
        if id==direct_id: continue
        var record:Dictionary=clients[id]
        if record.state in ["closed","error"] or record.get("suspended",false):continue
        if covered.has(id):continue
        var job:Dictionary = _queued_uploads.get(id,{})
        if not job.is_empty():
            var result:Dictionary = job.image.take_upload()
            if result.is_empty(): continue
            _publish_upload(id,job,result)
        var previous:Texture2D = images.get(id)
        var version:int = previous.sequence if previous is WindowTexture else 0
        # Multiple running clients compete for render time even if one is
        # briefly covered. Keep their standard full-frame upload path.
        var use_patches := _patches and (not _threaded_patches or (threaded_damage and active==id))
        var request_damage := use_patches and (not _threaded_patches or not previous or previous is WindowTexture)
        var packet:Array = native.desktop_texture_frame(id,version) if request_damage else native.desktop_frame(id)
        if packet.is_empty():continue
        var stamp:=Time.get_ticks_usec()
        var matching_size := previous!=null and previous.get_size()==Vector2(packet[0])
        if threaded_damage and packet.size()<=5 and previous is WindowTexture and matching_size:
            if previous.update_full(packet):
                _publish_frame(id,previous,packet,stamp,Time.get_ticks_usec()-stamp)
                continue
            _patches = false
            use_patches = false
        # Publish resized buffers immediately through the standard path.
        if _threaded_patches and previous and not matching_size: use_patches = false
        var image:Texture2D
        if use_patches:
            var updated:WindowTexture = previous if previous is WindowTexture and matching_size else WindowTexture.new()
            if _threaded_patches:
                # Keep the old texture until a new or resized image is ready.
                # Bound queued work to one upload per app under render load.
                _queued_uploads[id] = {"image":updated,"stamp":stamp}
                updated.queue_upload(packet)
                if updated==previous:
                    # A same-size patch updates the existing view before its
                    # draw. Report receipt when queued, as for a full update.
                    record.frames = packet[2]
                    _wake_canvas()
                continue
            if updated.upload(packet):
                image = updated
                _wake_canvas()
            else:
                # Retry the entire current frame, even if the app is idle.
                _patches = false
                use_patches = false
                if packet.size()>5: packet = native.desktop_texture_frame(id,0)
                if packet.is_empty(): continue
        if not use_patches: image = frame_texture(packet,previous)
        _publish_frame(id,image,packet,stamp,Time.get_ticks_usec()-stamp)
    # The active compositor dispatches its input requests while polling frames.
    if nested: app.monitors.take_client_window_move()
    if start>=next_update:
        next_update=start+235000
        refresh()

func shutdown():
    _previews.clear()
    if not running:return
    set_process(false)
    blur()
    stats.stop()
    pending_resizes.clear()
    _queued_uploads.clear()
    images.clear()
    clients.clear()
    _call("shutdown")
    _resource_users.clear()
    _resource_sample.clear()
    next_counter = 0
    running=false

func _exit_tree():
    shutdown()
