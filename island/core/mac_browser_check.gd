extends RefCounted
## Runs only under --verify-mac-window --youtube-hover. The Mac bridge
## isolates this Chrome session from both regular and in-game profiles.
const URL := "https://www.youtube.com/watch?v=aqz-KE-bpKQ"
var test
var desk
var feeds

func state() -> Dictionary:
    return feeds._call("youtube_hover",0)

func wait_for(field: String, value: Variant, ms := 2300) -> bool:
    var end := Time.get_ticks_msec()+ms
    while Time.get_ticks_msec()<end:
        if state().get(field)==value: return true
        await test.get_tree().create_timer(.05).timeout
    return false

func position(s: Dictionary, key: String) -> Vector2:
    var viewport: Array = s.viewport
    var xy: Array = s[key]
    var uv := Vector2(xy[0]/viewport[4], 1. - (viewport[5]-xy[1])*viewport[2]/viewport[4]/viewport[3])
    return desk.point_for(0,uv*feeds.texture(0).get_size())

func move(pos: Vector2):
    var motion := InputEventMouseMotion.new()
    motion.position = pos
    motion.global_position = pos
    test.get_viewport().push_input(motion,true)

func run(diagnostic):
    test = diagnostic
    desk = test.app.monitors
    feeds = test.app.feeds
    desk.controls._launch("chrome","Chrome",URL)
    var end := Time.get_ticks_msec()+35000
    while Time.get_ticks_msec()<end:
        var current := state()
        if feeds.texture(0) and current.get("id","")=="aqz-KE-bpKQ" and not current.get("ad",true):
            break
        await test.get_tree().create_timer(.18).timeout
    test.verify(feeds.texture(0)!=null and feeds.info(0).get("kind")=="chrome","Chrome shortcut connects its own profile")
    if not feeds.texture(0): return
    await test._mac_toggle()
    await test.get_tree().create_timer(4.).timeout
    var initial := state()
    var video: bool = initial.get("id","")=="aqz-KE-bpKQ" and not initial.get("ad",true) and initial.has("gear")
    test.verify(video,"YouTube player ready in game Chrome")
    var live: Dictionary = feeds._call("virtual_display")
    test.verify(live.extra != 0 and live.main != live.extra and feeds.info(0).get("on_app_display",false),
        "YouTube window renders on the extra display")
    if not video or not feeds.texture(0): return
    test.verify(test.get_window().has_focus() and feeds.active==0 and test._mac_fills_screen(),
        "Game has focus in full screen after Chrome launch")
    var center := position(initial,"center")
    if not initial.playing: await test._mac_click(center)
    var playing := await wait_for("playing",true,6000)
    await test.get_tree().create_timer(3.8).timeout
    var frame := state()
    print("YouTube frames ",initial.frames," to ",frame.get("frames",0)," at ",frame.get("time",0.))
    test.verify(playing and frame.get("frames",0)>initial.frames+40 and frame.get("time",0.)>initial.time+1.,
        "Real YouTube video advances")
    if not feeds.texture(0) or not frame.has("gear"): return
    var gear := position(frame,"gear")
    move(center)
    await test.get_tree().create_timer(.3).timeout
    move(gear)
    test.verify(await wait_for("over",true) and not state().get("menu",true),
        "Settings highlights with no button pressed")
    await test.get_tree().create_timer(.9).timeout
    await RenderingServer.frame_post_draw
    test.get_viewport().get_texture().get_image().save_png(test.app.db.root.path_join("hover.png"))
    move(center)
    test.verify(await wait_for("over",false),"Moving within the page clears the highlight")
    move(gear)
    test.verify(await wait_for("over",true),"Pointer re-enters Settings")
    move(Vector2(2,2))
    test.verify(await wait_for("over",false),"Leaving the game window content clears hover")
    await test._mac_click(gear)
    test.verify(await wait_for("menu",true),"Settings opens on click")
    await test.get_tree().create_timer(.4).timeout
    await test._mac_click(gear)
    test.verify(await wait_for("menu",false),"Settings closes on click")
    move(center)
    for direction in [1,-1]:
        for step in 8:
            test._mac_pan(center, Vector2(0,40*direction))
            await test.get_tree().process_frame
        await test.get_tree().create_timer(.7).timeout
        var offset := float(state().get("scroll",-1))
        print("Trackpad offset ",offset)
        test.verify(offset>250 if direction==1 else offset>=0 and offset<3, "Trackpad scroll %d"%direction)
    test.verify(test.get_window().has_focus() and feeds.active==0,"Hover and scrolling keep the game focused")
    desk.leave()
    feeds.release(0)
