extends "res://qa/web_test.gd"
# Explicitly opt in with -- --live. Fixed anonymous URL in an isolated test profile.
# No screenshot, page text, cookies, or account information are read out.
var last:Dictionary

func probe(floating:bool)->Dictionary:
    var result=api("qa_pip_probe" if floating else "qa_media_probe")
    for i in 18:
        for event in result.get("events",[]):
            if event.cmd=="probe":return event.metrics if event.metrics else {}
        await create_timer(.04).timeout
        result=api("status")
    return {}

func exercise():
    if not OS.get_cmdline_user_args().has("--live"):
        print("Supply -- --live to check anonymous video availability.")
        quit(0)
        return
    hwnd=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
    bridge=ClassDB.instantiate("IslandBridge")
    var folder=ProjectSettings.globalize_path("res://../target/godot/video-").simplify_path()+str(randi())
    var config=JSON.parse_string(bridge.configure(folder))
    check(config.has("ready"),"Create separate test profile")
    api("workspace","Viewing")
    var start=api("new","https://www.youtube.com/watch?v=aqz-KE-bpKQ&autoplay=1&mute=1")
    if not start.has("error") and start.tabs:
        api("mute",str(int(start.tabs[0].id)))
    var first={}
    var before:Dictionary
    for i in 50:
        await create_timer(.38).timeout
        last=api("status")
        if last.tabs:
            var t=last.tabs[0]
            if i==12 or i==45:print("Site ",t.url.get_slice("/",2)," · ",t.title.left(96)," loading ",t.loading)
        first=await probe(false)
        if first.get("width",0)>0 and first.get("progress",0)>.35 and not first.get("paused",true):break
    print("Initial playback ",first)
    if not first.get("width",0) or first.get("paused",true) or first.get("progress",0)<=.35:
        print("UNAVAILABLE Public service did not start anonymous playback. No sign-in attempted.")
        await finish(2)
        return
    var popup=Window.new()
    popup.visible=false
    popup.force_native=true
    popup.title="Puffin Bay video check"
    popup.always_on_top=true
    popup.position=Vector2i(4420,550)
    popup.size=Vector2i(656,369)
    root.add_child(popup)
    popup.show()
    await process_frame
    var hwnd2=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE,popup.get_window_id())
    var detached=JSON.parse_string(bridge.web(hwnd2,"pip","",Rect2i(0,0,656,369)))
    check(detached.get("pip")!=null,"Detach playing site")
    api("workspace","Writing")
    await create_timer(.78).timeout
    var a=await probe(true)
    print("Detached ",a)
    await create_timer(1.48).timeout
    var b=await probe(true)
    print("Continued ",b)
    check(b.get("pip",false) and b.get("sized",false) and b.get("controls",false),"Video fills the detached window with playback controls")
    check(b.get("progress",0)>a.get("progress",0)+.4,"Public playback advances in another project")
    api("pip_back")
    popup.hide()
    popup.queue_free()
    api("workspace","Viewing")
    api("show")
    await create_timer(1.46).timeout
    var c=await probe(false)
    print("Returned ",c)
    check(c.get("progress",0)>b.get("progress",0) and not c.get("pip",true),"Same stream continues after return")
    await finish(1 if failures else 0)

func finish(code:int):
    api("shutdown")
    bridge=null
    await create_timer(.35).timeout
    quit(code)

