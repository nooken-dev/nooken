extends SceneTree

var bridge
var hwnd : int
var failures := 0

func api(cmd:String, value: String = "") -> Dictionary:
    var data: Dictionary = JSON.parse_string(bridge.web(hwnd,cmd,value,Rect2i(155,127,821,490)))
    if data.has("error"):
        printerr(data.error)
        failures+=1
    return data

func check(test:bool, reason:String):
    if test:
        print("PASS  ", reason)
    else:
        failures+=1
        printerr("FAIL  ", reason)

func loaded(expected:String, title:String="") -> Dictionary:
    var until := Time.get_ticks_msec()+14000
    var s:Dictionary
    while Time.get_ticks_msec()<until:
        await create_timer(0.10).timeout
        s=api("status")
        if s.has("error"): return s
        var t:Dictionary=s.tabs[s.current]
        if not t.loading and expected in t.url and (title.is_empty() or title in t.title) and t.title!="Opening…":return s
    push_error("Timed out waiting for %s. Last browser state %s"%[expected,str(s).left(400)])
    failures+=1
    return s

func _initialize():
    call_deferred("exercise")

func exercise():
    bridge=ClassDB.instantiate("IslandBridge")
    bridge.configure(ProjectSettings.globalize_path("res://../target/godot/web").simplify_path().path_join(bridge.uid()))
    hwnd=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
    print("Testing game child surface")
    var s=api("new","https://example.org/")
    if s.has("error"):
        quit(1)
        return
    s=await loaded("example.org")
    check(s.tabs.size()==1 and s.visible,"WebView2 in Godot")
    print("Title: ",s.tabs[0].title)
    s=api("go","https://example.com/")
    s=await loaded("example.com")
    check(s.back,"Browser history")
    api("back")
    s=await loaded("example.org")
    check(s.forward,"Back and forward")
    api("new","https://example.net/")
    s=await loaded("example.net")
    check(s.tabs.size()==2 and int(s.current)==1,"New tab")
    api("tab","0")
    s=api("larger")
    check(s.tabs[0].zoom>1.0,"Independent zoom")
    s=api("hide")
    check(!s.visible and s.tabs.size()==2,"Focus returned to world")
    api("show")
    s=api("close","0")
    check(s.tabs.size()==1,"Closed correct tab")
    api("shutdown")
    bridge=null
    print("Browser failures: ",failures)
    quit(1 if failures else 0)
