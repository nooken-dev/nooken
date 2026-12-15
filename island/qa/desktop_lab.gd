extends "res://qa/ui_test.gd"
## Scripted game-side input for tools/desktop/*.mjs. Excluded by the export
## preset. The debug bridge sees only process/window pairs in this run's list.
var channel:=""
var desktop
var feeds
var last:=0

func _write(name:String,data:Dictionary):
    var f:=FileAccess.open(channel.path_join(name+".tmp"),FileAccess.WRITE)
    if not f:quit(2);return
    f.store_string(JSON.stringify(data))
    f.close()
    DirAccess.rename_absolute(channel.path_join(name+".tmp"),channel.path_join(name+".json"))

func exercise():
    var allowed:=OS.get_environment("PUFFIN_DESKTOP_QA").replace("\\","/")
    var scope:=profile_root().replace("\\","/")
    if not OS.is_debug_build() or "--puffin-monitor-test" not in OS.get_cmdline_user_args() or not scope.is_absolute_path() or allowed!=scope.path_join("allowed.json"):
        printerr("A private monitor fixture and isolated profile are required.")
        quit(2)
        return
    channel=scope
    await boot(channel.path_join("save"))
    desktop=game.monitors
    feeds=game.feeds
    _write("ready",{"pid":OS.get_process_id(),"driver":RenderingServer.get_current_rendering_driver_name(),
        "gpu":RenderingServer.get_video_adapter_name(),"window":DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)})
    var until:=Time.get_ticks_msec()+180000
    while Time.get_ticks_msec()<until:
        var req:=channel.path_join("request%d.json"%(last+1))
        if not FileAccess.file_exists(req):
            await create_timer(.03).timeout
            continue
        var event=JSON.parse_string(FileAccess.get_file_as_string(req))
        last+=1
        if not event is Dictionary:_write("answer%d"%last,{"error":"bad request"});continue
        var result:Dictionary=await _act(event)
        _write("answer%d"%last,result)
        if event.action=="quit":
            await done()
            return
        until=Time.get_ticks_msec()+180000
    check(false,"Desktop test exceeded its idle time")
    await done()

func _describe()->Dictionary:
    feeds.refresh()
    return {"list":feeds.clients.values(),"selected":desktop.selected,
        "active":feeds.active,"mode":desktop.mode,"count":desktop.screens.size(),
        "gameplay":not desktop.is_focused() and not game.mode,
        "position":[game.stage.player.position.x,game.stage.player.position.z]}

func _ready_image(id:int):
    var limit:=Time.get_ticks_msec()+9900
    while Time.get_ticks_msec()<limit:
        if feeds.info(id).get("state") in ["live","error","closed","minimized","paused"]:break
        await create_timer(.04).timeout
    await create_timer(.52).timeout

func _point(id:int,pixel:Vector2)->Vector2:
    var screen=desktop.screens[id]
    var uv:Vector2=(pixel+Vector2(.5,.5))/Vector2(screen.pixels)
    var on_screen:=Vector3((uv.x-.5)*screen.content.x,(.5-uv.y)*screen.content.y,0.)
    return root.get_camera_3d().unproject_position(screen.to_global(on_screen))

func _mouse(pos:Vector2,btn:int,pressed:bool,double_click:=false):
    var event:=InputEventMouseButton.new()
    event.position=pos
    event.global_position=pos
    event.button_index=btn as MouseButton
    event.button_mask=(1<<(btn-1)) as MouseButtonMask if pressed else 0 as MouseButtonMask
    event.pressed=pressed
    event.double_click=double_click
    root.push_input(event,true)

func _move(pos:Vector2,drag:=false):
    var event:=InputEventMouseMotion.new()
    event.position=pos
    event.global_position=pos
    if drag:event.button_mask=MOUSE_BUTTON_MASK_LEFT
    root.push_input(event,true)

func _key(k:int,u:int=0,mods:int=0):
    for down:bool in [true,false]:
        var event:=InputEventKey.new()
        event.keycode=k as Key
        event.physical_keycode=k as Key
        event.unicode=u if down else 0
        event.pressed=down
        event.shift_pressed=bool(mods&1)
        event.ctrl_pressed=bool(mods&2)
        event.alt_pressed=bool(mods&4)
        root.push_input(event,true)
    await process_frame

func _act(req:Dictionary)->Dictionary:
    var id:=int(req.get("id",0))
    match req.action:
        "list":return {"windows":feeds.windows()}
        "open":
            await keyboard(KEY_F8)
            await create_timer(.54).timeout
        "bind":
            if not desktop.screens.has(id):return {"error":"missing monitor"}
            var title:String=req.token
            if req.get("ui",false):
                if desktop.selected!=id or desktop.mode!=1:
                    desktop.pick_window(id)
                    await create_timer(.50).timeout
                desktop.controls.refresh(true)
                await process_frame
                await process_frame
                var target:Button
                for candidate:Button in desktop.controls.find_children("*","Button",true,false):
                    if candidate.has_meta("window_token") and candidate.get_meta("window_token")==title:
                        target=candidate
                        break
                if not target:return {"error":"No matching window button"}
                await click(target)
            else:
                var result:Dictionary=desktop.bind_window(id,title)
                if result.has("error"):return result
            await _ready_image(id)
        "add":
            var n:int=desktop.add_screen()
            return {"id":n}
        "focus":
            desktop.focus_screen(id,req.get("zoom",true))
            await create_timer(.51).timeout
        "walk_up":
            if desktop.is_focused():await keyboard(KEY_ESCAPE)
            await create_timer(.28).timeout
            if not desktop.screens.has(id):return {"error":"missing screen"}
            var center:=root.get_camera_3d().unproject_position(desktop.screens[id].global_position)
            var pick:Dictionary=desktop.ray_at(center)
            if pick.get("id",-1)!=id:return {"error":"missed monitor in walking view"}
            await hit(center,MOUSE_BUTTON_LEFT,true)
            await create_timer(.50).timeout
        "pointer":
            var p:=Vector2(req.x,req.y)
            if not desktop.screens.has(id) or desktop.screens[id].pixels==Vector2i.ZERO:return {"error":"No display surface"}
            var a:=_point(id,p)
            var ray:Dictionary=desktop.ray_at(a)
            if not ray or ray.id!=id or Vector2(ray.pixel).distance_to(p)>1.1:return {"error":"Ray missed the requested client pixel"}
            var button:=int(req.get("button",1))
            _move(a)
            await process_frame
            for i in int(req.get("count",1)):
                _mouse(a,button,true,i==1 and req.get("double",false))
                if req.has("to"):
                    var b:=_point(id,Vector2(req.to[0],req.to[1]))
                    for j in 10:
                        _move(a.lerp(b,(j+1.)/10.),true)
                        await process_frame
                    _mouse(b,button,false)
                else:_mouse(a,button,false)
                await process_frame
            await create_timer(.14).timeout
        "text":
            for ch:String in req.value:
                var value:=ch.unicode_at(0)
                await _key(ch.to_upper().unicode_at(0) if value>=32 and value<127 else 0,value)
            await create_timer(.15).timeout
        "key":
            var key:int={"escape":KEY_ESCAPE,"enter":KEY_ENTER,"left":KEY_LEFT,"right":KEY_RIGHT,
                "up":KEY_UP,"down":KEY_DOWN,"end":KEY_END,"home":KEY_HOME,"backspace":KEY_BACKSPACE,
                "delete":KEY_DELETE,"pageup":KEY_PAGEUP,"pagedown":KEY_PAGEDOWN,"tab":KEY_TAB,"space":KEY_SPACE,
                "f8":KEY_F8,"f9":KEY_F9,"f10":KEY_F10}.get(req.key,req.key.to_upper().unicode_at(0))
            await _key(key,int(req.get("unicode",0)),int(req.get("mods",0)))
            await create_timer(.20).timeout
        "release":feeds.release(id)
        "remove":desktop.remove_screen(id)
        "leave":
            desktop.leave()
            await create_timer(.53).timeout
        "reset":
            desktop.leave()
            for index in desktop.screens.keys():desktop.remove_screen(index)
        "metrics":
            if not feeds.stats.enabled:await keyboard(KEY_F9)
            await create_timer(1.32).timeout
            return {"metrics":feeds.stats.latest}
        "benchmark":
            desktop.leave()
            if not feeds.stats.enabled:await keyboard(KEY_F9)
            if not req.get("overlay",true):feeds.stats.hide()
            if req.get("frame_group",true) and desktop.screens.size()>0:desktop.lens.frame_group(desktop.screens,false)
            await create_timer(float(req.get("warmup",2.5))).timeout
            feeds.refresh()
            feeds.stats.begin_measurement(feeds.clients)
            var stop:=Time.get_ticks_usec()+int(req.get("seconds",8)*1000000)
            while Time.get_ticks_usec()<stop:await process_frame
            feeds.refresh()
            var report:Dictionary=feeds.stats.finish_measurement(feeds.clients)
            report.driver=RenderingServer.get_current_rendering_driver_name()
            report.gpu=RenderingServer.get_video_adapter_name()
            report.size=[root.size.x,root.size.y]
            report.vsync=DisplayServer.window_get_vsync_mode()
            desktop.lens.restore()
            return report
        "capture":
            var label:String=req.label
            if not label.is_valid_identifier() or label.length()>62:return {"error":"invalid name"}
            await create_timer(.32).timeout
            await RenderingServer.frame_post_draw
            var img:=root.get_texture().get_image()
            return {"saved":img.save_png(channel.path_join(label+".png"))==OK}
        "status":pass
        "quit":pass
        _:return {"error":"invalid action"}
    return _describe()
