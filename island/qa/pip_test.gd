extends "res://qa/web_test.gd"
var base:String
var dir:String
var window: Window
var fresh: bool

func exercise():
    var args = OS.get_cmdline_user_args()
    fresh = args[0]=="start"
    dir=args[1]
    base=args[2]
    hwnd=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
    bridge=ClassDB.instantiate("IslandBridge")
    var awake=JSON.parse_string(bridge.configure(dir))
    check(awake.has("ready"), "Claim isolated profile")
    api("workspace","Writing")
    if fresh:
        await first()
    else:
        api("new",base+"/return")
        var s=await loaded("/return")
        check(s.tabs[0].title=="Welcome back","Site recognized the persistent cookie in a new Godot process")
    api("shutdown")
    bridge=null
    await create_timer(0.3).timeout
    print("PiP test failures: ",failures)
    quit(1 if failures else 0)

func first():
    api("new",base+"/cookie")
    await loaded("/cookie","Signed in")
    api("new",base+"/movie")
    var s=await loaded("/movie","main")
    check(s.tabs.size()==2 and s.workspace=="Writing","Project owns two tabs")
    window=Window.new()
    window.visible=false
    window.force_native=true
    window.always_on_top=true
    window.title="GameOS floating video test"
    window.size=Vector2i(480,270)
    window.position=Vector2i(4700,780)
    root.add_child(window)
    window.show()
    await process_frame
    var sub:=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE,window.get_window_id())
    check(sub!=hwnd and sub!=0 and window.always_on_top,"Distinct always-on-top OS window")
    var r=Rect2i(0,0,480,270)
    var result=JSON.parse_string(bridge.web(sub,"pip","",r))
    check(result.get("pip")!=null and result.tabs.size()==1,"Detach live tab to a native window")
    if result.get("pip")==null:
        printerr(result)
        window.queue_free()
        return
    api("workspace","Design")
    api("new",base+"/other")
    s=await loaded("/other")
    check(s.tabs.size()==1 and s.pip.workspace=="Writing","Separate workspace with floating video")
    await create_timer(0.6).timeout
    var t1:String=api("status").pip.title
    window.size=Vector2i(640,360)
    bridge.web(sub,"pip_resize","",Rect2i(0,0,640,360))
    await create_timer(0.8).timeout
    var t2:String=api("status").pip.title
    print("PiP titles: ",t1," -> ",t2)
    check("pip" in t1 and t2.get_slice(" ",3).to_float()>t1.get_slice(" ",3).to_float()+0.4,"The playing video survives resize, application focus and workspace change")
    s=api("pip_back")
    check(s.pip==null and s.tabs.size()==1,"Movie returned to original workspace")
    window.queue_free()
    api("workspace","Writing")
    api("show")
    s=await loaded("/movie","main")
    check(s.tabs.size()==2 and s.tabs[s.current].title.get_slice(" ",3).to_float()>=t2.get_slice(" ",3).to_float(),"Live tab restored without a reload")
    var path=""
    s=api("go",base+"/download")
    for i in 80:
        for e in s.get("events",[]):
            if e.cmd=="download" and e.ok:path=e.path
        if not path.is_empty():break
        await create_timer(0.1).timeout
        s=api("status")
    check(not path.is_empty() and FileAccess.get_file_as_string(path)=="Postcard from the bay","Download landed in private staging with correct bytes")

