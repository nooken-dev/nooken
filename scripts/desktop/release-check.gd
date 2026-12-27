extends Node
@onready var root=get_tree().root
## External runner for a production export. No auxiliary code is added to
## the package. No desktop screenshot, caption dump or physical OS input.
var app
var label:=""
var owner_pid:=0

func _ready():
    call_deferred("run")

func run():
    var dir:=OS.get_environment("NOOKEN_EXPORT_CHECK").replace("\\","/")
    label="Nooked-"+dir.get_file()
    owner_pid=int(OS.get_environment("NOOKEN_MOTION_PID"))
    if not dir.is_absolute_path() or not dir.get_file().begins_with("shipping-") or owner_pid<=0 or OS.is_debug_build():
        get_tree().quit(2)
        return
    app=load("res://runtime/island.gd").new()
    app.qa_path=dir.path_join("save")
    root.add_child(app)
    await app.started
    await get_tree().create_timer(.88).timeout
    var problem:String=await exercise()
    if problem:printerr("RELEASE CHECK FAILED ",problem)
    else:print("RELEASE CHECK PASS")
    app.quittable=true
    await app.shutdown()
    get_tree().quit(1 if problem else 0)

func key(k:int,u:=0):
    for down:bool in [true,false]:
        var e:=InputEventKey.new()
        e.keycode=k as Key
        e.physical_keycode=k as Key
        e.pressed=down
        e.unicode=u if down else 0
        root.push_input(e,true)
    await get_tree().process_frame

func exercise()->String:
    if RenderingServer.get_current_rendering_driver_name()!="d3d12":return "Expected D3D12."
    var feeds=app.feeds
    var screens=app.monitors
    var token:=""
    # The regular discovery path is used. Only the newly created PID,
    # executable, and matching single-use title can ever become a source.
    for w:Dictionary in feeds.windows():
        if int(w.pid)==owner_pid and str(w.exe).to_lower()=="desktopmotion.exe" and w.title==label+" View 01":
            token=w.token
    if not token:return "Missing test surface."
    var gate:=OS.get_environment("NOOKEN_EXPORT_CHECK").replace("\\","/")
    var ready:=FileAccess.open(gate.path_join("ready.txt"),FileAccess.WRITE)
    ready.store_string(str(DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)))
    ready.close()
    var end:=Time.get_ticks_msec()+5000
    while not FileAccess.file_exists(gate.path_join("go.txt")) and Time.get_ticks_msec()<end:
        await get_tree().create_timer(.08).timeout
    if not FileAccess.file_exists(gate.path_join("go.txt")):return "Native host readiness timed out."
    screens.prepare_screens()
    var result:Dictionary=screens.bind_window(0,token)
    if result.has("error"):return result.error
    for i in 100:
        if feeds.info(0).get("frames",0)>5:break
        await get_tree().create_timer(.05).timeout
    await get_tree().create_timer(.48).timeout
    var info:Dictionary=feeds.info(0)
    if info.get("path")!="GPU" or info.get("frames",0)<6 or info.get("state")!="live":return "Expected live GPU transfer."
    print("RELEASE CHECK real HWND enumerated, GPU frames ",info.frames)
    var center:Vector2=screens.point_for(0,Vector2(480,270))
    var ray:Dictionary=screens.ray_at(center)
    if ray.get("id",-1)!=0 or Vector2(ray.pixel).distance_to(Vector2(480,270))>1.5:return "Client ray mismatch."
    if not root.has_focus():return "Foreground unavailable."
    if feeds.active!=0:print("RELEASE CHECK focus message ",feeds.last_problem)
    var motion:=InputEventMouseMotion.new()
    motion.position=center
    motion.global_position=center
    root.push_input(motion,true)
    await get_tree().process_frame
    print("RELEASE CHECK before click ",root.has_focus()," active=",feeds.active," screen=",screens.mode," near=",center)
    for down:bool in [true,false]:
        var event:=InputEventMouseButton.new()
        event.position=center
        event.global_position=center
        event.button_index=MOUSE_BUTTON_LEFT
        event.pressed=down
        root.push_input(event,true)
        print("RELEASE CHECK mouse down=",down," held=",screens._held," routed=",feeds.active," native focus=",root.has_focus()," reason=",feeds.last_problem)
        await get_tree().process_frame
    await get_tree().create_timer(.55).timeout
    feeds.refresh()
    print("RELEASE CHECK after click ",root.has_focus()," active=",feeds.active," screen=",screens.mode," title change=",str(feeds.info(0).title).begins_with(label+" tap "))
    if not str(feeds.info(0).title).begins_with(label+" tap "):return "Native click was not acknowledged."
    if feeds.active!=0:return "Host lost focus to another window."
    print("RELEASE CHECK native click confirmed via changed caption")
    await key(KEY_G,103)
    await get_tree().create_timer(.43).timeout
    feeds.refresh()
    if feeds.info(0).title!=label+" key confirmed":return "Native key was not acknowledged."
    await key(KEY_ESCAPE)
    if screens.is_focused() or feeds.active!=-1:return "Escape did not restore walking."
    feeds.release(0)
    print("RELEASE CHECK native key confirmed and focus returned to game")
    if OS.get_environment("NOOKEN_TEST_CALCULATOR")=="1":return await calculator(gate)
    return ""

func click(at:Vector2,to:Vector2=Vector2.INF):
    for down:bool in [true,false]:
        if not down and to!=Vector2.INF:
            var move:=InputEventMouseMotion.new()
            move.position=to
            move.global_position=to
            move.button_mask=MOUSE_BUTTON_MASK_LEFT
            root.push_input(move,true)
            await get_tree().process_frame
            at=to
        var event:=InputEventMouseButton.new()
        event.position=at
        event.global_position=at
        event.button_index=MOUSE_BUTTON_LEFT
        event.pressed=down
        root.push_input(event,true)
        await get_tree().process_frame

func send(gate:String,file:String,data):
    var path:=gate.path_join(file+".json")
    var f:=FileAccess.open(path+".part",FileAccess.WRITE)
    f.store_string(JSON.stringify(data))
    f.close()
    DirAccess.rename_absolute(path+".part",path)

func receive(gate:String,file:String):
    var end:=Time.get_ticks_msec()+7500
    while Time.get_ticks_msec()<end:
        if FileAccess.file_exists(gate.path_join("stop.json")):return null
        var path:=gate.path_join(file+".json")
        if FileAccess.file_exists(path):return JSON.parse_string(FileAccess.get_file_as_string(path))
        await get_tree().create_timer(.05).timeout
    return null

func calculator(gate:String)->String:
    var screens=app.monitors
    var feeds=app.feeds
    var flat=screens.flat
    var screen=screens.screens[0]
    screens.open_desktop()
    await get_tree().create_timer(.45).timeout
    var before:={}
    for item:Dictionary in screens.controls.available:before[item.token]=true
    var tile:Button=screens.controls.root.find_child("LaunchCalculator",true,false)
    if not tile:return "No Calculator tile."
    await click(tile.get_global_rect().get_center())
    var end:=Time.get_ticks_msec()+10000
    while Time.get_ticks_msec()<end and (not flat.visible or screen.state!="live"):
        if not screens.controls._waiting and not flat.visible:
            return "Launch failed. "+screens.controls._message
        await get_tree().create_timer(.05).timeout
    await get_tree().create_timer(.65).timeout
    var info:Dictionary=feeds.info(0)
    if not flat.visible or not info.get("calculator",false) or before.has(info.token) or info.get("path")!="GPU" or screen.state!="live":
        return "No new live Calculator frame."
    print("RELEASE CHECK Calculator ",screen.pixels," crop ",screen.region," resize ",info.resizable," foreground ",root.has_focus()," density ",flat.density)
    if not info.resizable:return "Calculator resize unavailable."
    var start:Vector2=flat.bounds.position
    var bar:Vector2=(start+Vector2(71,18))/flat.density
    await click(bar,bar-Vector2(62,37)/flat.density)
    if flat.bounds.position==start:return "Dragging the flat window failed."
    var old:Vector2i=screen.pixels
    var grip:Vector2=(flat.bounds.end+Vector2(3,3))/flat.density
    var new_size:=Vector2i(476,674) if old.x<470 else Vector2i(430,630)
    await click(grip,grip+Vector2(new_size-old)/flat.density)
    end=Time.get_ticks_msec()+3500
    while Time.get_ticks_msec()<end and screen.pixels!=new_size:
        await get_tree().create_timer(.055).timeout
    await get_tree().create_timer(.32).timeout
    print("RELEASE CHECK Calculator resized ",screen.pixels," display ",flat.display_rect," requested ",new_size," focus ",feeds.active," message ",flat._notice.text)
    if screen.pixels!=new_size:return "Native pixels did not resize."
    if flat.display_rect.size!=Vector2(screen.region.size) or flat.display_rect.position.round()!=flat.display_rect.position:return "Blurry flat surface."
    send(gate,"resized",{"pid":info.pid,"pixels":[screen.pixels.x,screen.pixels.y]})
    var clicks=await receive(gate,"points")
    if not clicks:return "No verified new HWND and controls."
    for point in clicks:
        await click(screens.point_for(0,Vector2(point[0],point[1])))
        await get_tree().create_timer(.14).timeout
    await get_tree().create_timer(.4).timeout
    if not flat.visible:return "Lost flat view."
    root.get_texture().get_image().save_png(gate.path_join("flat.png"))
    send(gate,"clicked",true)
    if not await receive(gate,"continue"):return "Calculator independent verification failed."
    await click(flat._world.get_global_rect().get_center())
    if screens.is_focused() or not screen.visible:return "3D button failed."
    var world:Transform3D=screen.global_transform
    var p:Vector2=root.get_camera_3d().unproject_position(screen.global_position)
    await click(p,p+Vector2(80,17))
    if screen.global_position.distance_to(world.origin)<.02:return "World drag failed."
    await get_tree().create_timer(.28).timeout
    root.get_texture().get_image().save_png(gate.path_join("world.png"))
    await click(root.get_camera_3d().unproject_position(screen.global_position))
    if not flat.visible:return "World click failed."
    await key(KEY_ESCAPE)
    feeds.release(0)
    print("RELEASE CHECK Calculator click, move, resize, 3D, world drag and return passed")
    return ""
