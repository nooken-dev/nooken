extends Node
## Opt in with GameOS.exe -- --verify-island. Always uses a new temporary
## profile. No access to the user's live workspace, prompts or devices.
const Homes=preload("res://core/project_home.gd")
const Props=preload("res://world/props.gd")
const UI=preload("res://ui/paint.gd")
var app
var problems:=[]
var report:={}
var checks:=0

func verify(pass_:bool,label:String):
    checks+=1
    if not pass_:problems.append(label)
    print("OK " if pass_ else "FAILED ",label)

func _mac_toggle():
    for pressed in [true,false]:
        var key := InputEventKey.new()
        key.keycode = KEY_F11
        key.physical_keycode = KEY_F11
        key.pressed = pressed
        get_viewport().push_input(key, true)
        await get_tree().process_frame
    await get_tree().create_timer(.8).timeout

func _mac_fills_screen() -> bool:
    var win := get_window()
    var state: Dictionary = app.feeds._call("native_check")
    return app.windows.is_fullscreen() and win.borderless and \
        win.size == DisplayServer.screen_get_size(win.current_screen) and \
        win.position == DisplayServer.screen_get_position(win.current_screen) and \
        state.get("menu_hidden",false) and state.get("dock_hidden",false)

func _mac_restored(windowed: Vector2i) -> bool:
    var state: Dictionary = app.feeds._call("native_check")
    return not app.windows.is_fullscreen() and get_window().size == windowed and \
        not state.get("menu_hidden",true) and not state.get("dock_hidden",true)

# The isolated Chrome page changes a marker at the bottom right with the
# actual menu. A title change alone cannot show that new pixels arrived.
func _mac_video_menu(pos: Vector2, show_menu: bool) -> bool:
    var feeds = app.feeds
    var before := int(feeds.info(0).get("frames",0))
    var start := Time.get_ticks_usec()
    for pressed in [true,false]:
        var e := InputEventMouseButton.new()
        e.button_index = MOUSE_BUTTON_LEFT
        e.pressed = pressed
        e.position = pos
        e.global_position = pos
        get_viewport().push_input(e,true)
        await get_tree().process_frame
    while Time.get_ticks_usec()-start < 1350000:
        await RenderingServer.frame_post_draw
        var current := int(feeds.info(0).get("frames",0))
        if current==before or not feeds.texture(0): continue
        before=current
        var image: Image = feeds.texture(0).get_image()
        if not image or image.get_width()<100 or image.get_height()<100: continue
        var p := image.get_pixel(image.get_width()-56,image.get_height()-56)
        var match_pixel := (p.r>.75 and p.g<.3) if show_menu else (p.g>.7 and p.r<.3)
        if match_pixel:
            print("Mac video menu ", "opened" if show_menu else "closed"," in texture (ms) ",(Time.get_ticks_usec()-start)*.001)
            return true
    return false

func _mac_wheel(pos: Vector2, direction: MouseButton):
    for pressed in [true, false]:
        var event := InputEventMouseButton.new()
        event.position = pos
        event.global_position = pos
        event.button_index = direction
        event.pressed = pressed
        get_viewport().push_input(event, true)

func _mac_pan(pos: Vector2, delta: Vector2):
    var event := InputEventPanGesture.new()
    event.position = pos
    event.delta = delta
    get_viewport().push_input(event, true)

func _mac_scroll_check(pos: Vector2):
    _mac_wheel(pos, MOUSE_BUTTON_WHEEL_DOWN)
    await get_tree().process_frame
    _mac_pan(pos, Vector2(13, -27))
    var deadline := Time.get_ticks_msec() + 1800
    var title := ""
    while Time.get_ticks_msec() < deadline:
        title = app.feeds.info(0).get("title", "")
        if "Wheel" in title and "Pan" in title: break
        await get_tree().process_frame
    verify("Wheel" in title, "Mouse wheel scrolls the selected Mac window at the cursor")
    verify("Pan" in title, "Trackpad scroll preserves both pixel deltas at the cursor")

func _mac_click(pos: Vector2):
    var motion := InputEventMouseMotion.new()
    motion.position = pos
    motion.global_position = pos
    get_viewport().push_input(motion, true)
    await get_tree().create_timer(.24).timeout
    for pressed in [true,false]:
        var e := InputEventMouseButton.new()
        e.button_index = MOUSE_BUTTON_LEFT
        e.pressed = pressed
        e.position = pos
        e.global_position = pos
        get_viewport().push_input(e,true)
        await get_tree().process_frame

# macos/qa/youtube.py observes the real player, menu and page offset in a
# disposable Chrome profile. All input still goes through the game viewport.
func _mac_youtube(args: PackedStringArray, size: Vector2):
    var desk = app.monitors
    var center := Vector2(args[4].to_float(), args[5].to_float())
    var gear := Vector2(args[6].to_float(), args[7].to_float())
    if not Rect2(0,0,1,1).has_point(center) or not Rect2(0,0,1,1).has_point(gear):
        verify(false,"YouTube controls are inside the test window")
        return
    var play: Vector2 = desk.point_for(0, size * center)
    var settings: Vector2 = desk.point_for(0, size * gear)
    if args[8] == "paused": await _mac_click(play)
    await get_tree().create_timer(2.5).timeout
    var start := int(app.feeds.info(0).get("frames",0))
    await get_tree().create_timer(3.).timeout
    var frames := int(app.feeds.info(0).get("frames",0)) - start
    print("YouTube capture updates in three seconds ", frames)
    verify(frames > 30 and app.windows.is_fullscreen(), "YouTube updates behind the full-screen game")
    await _mac_click(settings)
    await get_tree().create_timer(.85).timeout
    await RenderingServer.frame_post_draw
    get_viewport().get_texture().get_image().save_png(app.db.root.path_join("youtube-menu.png"))
    await _mac_click(settings)
    await get_tree().create_timer(.7).timeout
    for way in [1,-1]:
        for i in 8:
            _mac_pan(play,Vector2(0,way * 40))
            await get_tree().process_frame
        await get_tree().create_timer(.8).timeout
    for direction in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
        for i in 5:
            _mac_wheel(play, direction)
            await get_tree().process_frame
        await get_tree().create_timer(.8).timeout
    verify(get_window().has_focus() and app.feeds.active == 0, "YouTube keeps game focus while scrolling")

func _mac_video_check(pos: Vector2):
    var feeds = app.feeds
    # Hold full screen beyond the browser's occlusion timer. Both the
    # decoder and the game must still be receiving frames near the end.
    await get_tree().create_timer(2.).timeout
    var begin: Dictionary = feeds.info(0)
    var start := Time.get_ticks_usec()
    var drawn := Engine.get_frames_drawn()
    await get_tree().create_timer(3.).timeout
    var seconds := (Time.get_ticks_usec()-start)*.000001
    var finish: Dictionary = feeds.info(0)
    var first_frame := str(begin.get("title","")).get_slice("#",1).to_int()
    var last_frame := str(finish.get("title","")).get_slice("#",1).to_int()
    var uploaded := int(finish.get("capture",{}).get("delivered",0))-int(begin.get("capture",{}).get("delivered",0))
    print("Mac Chrome fps source ",(last_frame-first_frame)/seconds," uploaded ",uploaded/seconds," game ",(Engine.get_frames_drawn()-drawn)/seconds)
    verify(first_frame>0 and last_frame-first_frame>seconds*15 and uploaded>seconds*10,
        "Chrome keeps playing video behind a full-screen game")
    verify(await _mac_video_menu(pos,false),"Video menu closes on the captured page")
    verify(await _mac_video_menu(pos,true),"Video menu opens again on the captured page")
    verify(get_window().has_focus() and feeds.active==0,"Video gestures keep the game focused")

func _mac_pair(token: String):
    var desk = app.monitors
    var feeds = app.feeds
    var companion := ""
    for row: Dictionary in feeds.windows():
        if row.get("bundle") == "local.puffinbay.windowfixture" and row.get("pid") == feeds.info(0).pid \
                and row.get("title") == "Puffin Bay Companion Check":
            companion = row.token
            break
    if companion:
        desk.open_desktop()
        desk.controls._bind(companion)
    var end := Time.get_ticks_msec() + 4200
    while companion and Time.get_ticks_msec() < end:
        if feeds.active > 0 and feeds.info(feeds.active).get("on_app_display",false): break
        await get_tree().create_timer(.1).timeout
    var second: int = feeds.active
    verify(second > 0 and feeds.info(second).get("token") == companion and feeds.texture(second) != null
        and feeds.info(second).get("on_app_display",false) and feeds.info(0).get("on_app_display",false)
        and feeds.info(0).app_display == feeds.info(second).app_display, "Two windows share the app display")
    if second <= 0: return
    desk.open_desktop()
    desk.controls._bind(token)
    await get_tree().create_timer(.4).timeout
    verify(feeds.active == 0 and feeds.info(0).token == token and feeds.texture(second) != null,
        "Switch to the original window without replacing the second")
    feeds.release(second)
    await get_tree().create_timer(.6).timeout
    verify(feeds.active == 0 and feeds.texture(0) != null and feeds._call("virtual_display").extra == feeds.info(0).app_display,
        "Detaching a window keeps the other window live")

# The macOS fixture is a separate signed Cocoa application. Never choose
# personal windows, save the picker contents, or send to a fallback target.
func mac_window(game):
    app = game
    var feeds = app.feeds
    var desk = app.monitors
    var viewport = get_viewport()
    var result: String = app.db.root.path_join("mac-check.json")
    if "--native-desktop" in OS.get_cmdline_user_args():
        await preload("res://core/mac_desktop_check.gd").new().run(self)
        await _finish_mac(result)
        return
    if "--check-virtual-display" in OS.get_cmdline_user_args():
        # Verify the real display handshake and teardown inside the
        # packaged Metal game without opening or inspecting any user app.
        var before: Dictionary = feeds._call("virtual_display")
        var timeout := Time.get_ticks_msec()+5000
        var response: Dictionary = feeds._call("prepare_display")
        while response.get("pending",false) and Time.get_ticks_msec()<timeout:
            await get_tree().create_timer(.05).timeout
            response = feeds._call("prepare_display")
        var current: Dictionary = feeds._call("virtual_display")
        print("Display setup ", before, " -> ",current," ",response)
        verify(not response.get("pending",true) and current.screens == before.screens + 1 and
            current.main == before.main and current.extra != 0, "Game sees a usable independent display")
        desk.start_mac_desktop()
        var original := get_window().size
        await _mac_toggle()
        verify(_mac_fills_screen(), "F11 covers the whole display and hides the Dock and menu bar")
        await _mac_toggle()
        verify(_mac_restored(original), "F11 restores the window and system controls")
        feeds._call("cancel_display")
        await get_tree().create_timer(1.).timeout
        var final: Dictionary = feeds._call("virtual_display")
        verify(final.screens == before.screens and final.main == before.main and final.extra == 0,
            "Cancelling display setup restores a single Mac desktop")
        await _finish_mac(result)
        return
    var initial: Dictionary = feeds._call("permissions")
    print("Mac access ", initial)
    if not initial.get("screen",false) or not initial.get("control",false):
        printerr("Missing Mac permissions. Configure them in the F8 window picker.")
        await app.shutdown()
        get_tree().quit(2)
        return
    if "--check-mac-access" in OS.get_cmdline_user_args():
        await app.shutdown()
        get_tree().quit()
        return
    var displays: Dictionary = feeds._call("virtual_display")
    desk.start_mac_desktop()
    desk.open_desktop()
    var args := OS.get_cmdline_user_args()
    if "--youtube-hover" in args:
        await preload("res://core/mac_browser_check.gd").new().run(self)
        await _finish_mac(result)
        return
    var launch := "--launch-fixture" in args
    var youtube := args.size()==9 and args[1]=="--youtube-fixture"
    var chrome := (youtube or (args.size()==4 and args[1]=="--chrome-fixture")) and args[2].is_valid_int() and args[3].length()==36
    if chrome:
        app.db.settings.quality = 0
        app.apply_settings()
    if launch:
        for item: Dictionary in feeds.windows():
            if item.get("launch",false) and item.get("bundle") == "local.puffinbay.windowfixture" and item.title == "Puffin Bay Window Check":
                desk.controls._bind(item.token)
                break
    var fixture := ""
    var limit := Time.get_ticks_msec() + 10000
    while not fixture and Time.get_ticks_msec() < limit:
        for item: Dictionary in feeds.windows():
            if item.get("launch",false): continue
            if chrome:
                if item.get("bundle")=="com.google.Chrome" and int(item.get("pid",0))==args[2].to_int() and item.title.begins_with("Puffin Bay Window Check "+args[3]):
                    fixture = item.token
            elif item.get("bundle") == "local.puffinbay.windowfixture" and item.title == "Puffin Bay Window Check":
                fixture = item.token
        if not fixture: await get_tree().create_timer(.3).timeout
    verify(fixture != "", "Find the separate test window")
    if fixture:
        if not launch: desk.controls._bind(fixture)
        limit = Time.get_ticks_msec() + 10000
        while not feeds.texture(0) and Time.get_ticks_msec() < limit:
            await get_tree().create_timer(.1).timeout
        verify(feeds.texture(0) != null, "Capture a native Mac window")
        var detail: Dictionary = feeds.info(0)
        print("Mac stream ",detail.get("state","missing")," ",detail.get("capture",{})," ",detail.get("error","")," ",desk.controls._message)
        if feeds.texture(0):
            await get_tree().create_timer(.6).timeout
            verify(feeds.active == 0 and get_window().has_focus(), "Focus on the in-game screen")
            var live: Dictionary = feeds._call("virtual_display")
            feeds.refresh()
            print("Mac displays ", displays, " to ",live)
            verify(live.screens == displays.screens + 1 and live.main == displays.main and
                live.extra != live.main and live.extra != 0 and feeds.info(0).get("on_app_display",false),
                "Source window is entirely on the extra display")
            var windowed := get_window().size
            await _mac_toggle()
            verify(_mac_fills_screen()
                and desk.flat.visible and feeds.info(0).get("state")=="live" and feeds.texture(0)!=null,"F11 fills the display and keeps the selected Mac app")
            if not feeds.texture(0):
                await _mac_toggle()
            if not feeds.texture(0):
                await app.shutdown()
                get_tree().quit(1)
                return
            var size: Vector2 = feeds.texture(0).get_size()
            var pos: Vector2 = desk.point_for(0, size * .5)
            if youtube:
                await _mac_youtube(args, size)
            else:
                await _mac_click(pos)
                for pressed in [true,false]:
                    var k := InputEventKey.new()
                    k.keycode = KEY_P
                    k.physical_keycode = KEY_P
                    k.unicode = 112
                    k.pressed = pressed
                    viewport.push_input(k, true)
                    await get_tree().process_frame
                await get_tree().create_timer(.85).timeout
                feeds.refresh()
                var snap: Dictionary = feeds.info(0)
                print("Mac capture counters ",snap.get("capture",{})," texture patches ",feeds._patches)
                verify("Clicked" in snap.get("title",""), "Mouse click arrived at the Mac window")
                verify("Typed" in snap.get("title",""), "Keystroke arrived at the Mac window")
                if chrome: await _mac_video_check(pos)
                elif not launch: await _mac_scroll_check(pos)
            if desk.flat.visible and feeds.texture(0):
                await RenderingServer.frame_post_draw
                viewport.get_texture().get_image().save_png(app.db.root.path_join("window.png"))
            if app.windows.is_fullscreen():await _mac_toggle()
            verify(_mac_restored(windowed) and desk.flat.visible
                and feeds.texture(0)!=null,"F11 restores the window and keeps the Mac app")
            var flat = desk.flat
            var first: Rect2 = flat.bounds
            var change := Vector2(-86,-62)
            var start := Time.get_ticks_usec()
            flat.begin_drag(first.end,Vector2.ONE,MOUSE_BUTTON_LEFT)
            flat._motion(first.end + change*.5)
            var follows: bool = flat.bounds.size == first.size+change*.5 and flat._drag
            await get_tree().process_frame
            var release := InputEventMouseButton.new()
            release.button_index = MOUSE_BUTTON_LEFT
            release.position = (first.end+change)/flat.density
            flat.handle(release)
            verify(follows and flat.bounds.size==first.size+change and not flat._drag and feeds.active==0 and desk._keyboard,
                "Live edge drag follows the cursor and keeps keyboard focus")
            var target: Vector2 = first.size + change - Vector2(0,flat._header)
            limit = Time.get_ticks_msec()+1600
            while feeds.texture(0) and feeds.texture(0).get_size().distance_to(target)>3. and Time.get_ticks_msec()<limit:
                await get_tree().process_frame
            print("Mac resize to final texture (ms) ",(Time.get_ticks_usec()-start)*.001)
            verify(feeds.texture(0) and feeds.texture(0).get_size().distance_to(target)<=3.,"Resize the native window and update its texture")
            if app.set_visor(true):
                desk.focus_screen(0,false)
                await get_tree().create_timer(.3).timeout
                verify(desk.screens[0].visible and desk.screens[0].video.albedo_texture == feeds.texture(0) and feeds.active==0,
                    "Project the same window onto a 3D screen with keyboard focus")
            if "--pair" in args:
                app.set_visor(false)
                await _mac_pair(fixture)
        desk.leave()
        feeds.release(0)
        verify(feeds.active == -1 and not feeds.texture(0) and not feeds.type_text(0,"ignored"),"Disconnect and drop input")
        await get_tree().create_timer(1.).timeout
        var finished: Dictionary = feeds._call("virtual_display")
        print("Mac displays after release ",finished)
        verify(finished.screens == displays.screens and finished.main == displays.main and finished.extra == 0,
            "Last disconnect removes the virtual display")
    await _finish_mac(result)

func _finish_mac(result: String):
    var file = FileAccess.open(result,FileAccess.WRITE)
    file.store_string(JSON.stringify({"checks":checks,"issues":problems,"problem":app.feeds.last_problem}))
    file.close()
    print("Mac check ", checks, "  ", problems)
    await app.shutdown()
    get_tree().quit(1 if problems else 0)

func check_desktop():
    # --verify-island disables discovery and launching in the native bridge.
    # Exercise exported materials, camera, UI, and cleanup using empty screens.
    app.monitors.prepare_screens()
    await get_tree().process_frame
    verify(app.monitors.screens.size()==3 and app.monitors.screens.values().all(func(s):return not s.visible),"Screen slots stay hidden without the VR headset")
    app.open_desktop()
    await get_tree().create_timer(.38).timeout
    verify(app.monitors.is_focused() and app.monitors.controls.available.is_empty() and app.feeds.last_problem.is_empty(),"Window picker isolated from Windows during verification")
    verify(app.stage.camera.current and not app.monitors.controls.in_place.visible,"App picker works without a 3D monitor")
    if app.set_visor(true):
        app.monitors.edit()
        await get_tree().create_timer(.29).timeout
        verify(app.monitors.lens.current and app.monitors.controls.title.text.begins_with("Screen"),"Position monitors with the group camera")
        app.set_visor(false)
        verify(not app.monitors.is_focused() and app.stage.camera.current and not app.monitors.wearing_visor(),"Taking off the headset exits 3D arrangement")
    else:
        verify(not app.monitors.spatial_available() and not app.monitors.controls._arrange.visible,
            "The window picker has flat controls with the headset plugin disabled")
        app.monitors.leave()
    for id in app.monitors.screens.keys():app.monitors.remove_screen(id)
    await get_tree().process_frame
    verify(not app.monitors.is_focused() and app.stage.camera.current and app.feeds.clients.is_empty(),"Desktop releases input and returns to the island")

func run(game):
    app=game
    var db=app.db
    var start=Time.get_ticks_msec()
    while app.service.first_install and Time.get_ticks_msec()-start<18000:
        await get_tree().create_timer(.1).timeout
    await get_tree().create_timer(.75).timeout
    verify(not app.service.first_install and db.objects.has("gift_tape") and db.objects.has("gift_picture") and db.objects.has("gift_record"),"Audio, film and photos delivered")
    verify(db.settings.get("souvenirs",false) and db.prefs("settings").get("souvenirs",false),"Complete welcome set committed")
    verify(app.stage.nodes.has("shore") and app.stage.nodes.has("daylight"),"3D workbench and picture frame")
    verify(app.modules.has("devices") and app.modules.has("options") and app.modules.has("smarthome"),"Device and world controls")
    verify(db.devices.printers.is_empty() and db.devices.hubs.is_empty(),"New profile waits for explicit device pairing")
    verify(app.modules.has("studio") and app.modules.has("browser") and app.modules.has("editor"),"Work apps")
    verify(app.modules.has("media") and app.modules.has("workshop"),"Media and tools")
    verify(app.modules.has("versions") and app.modules.has("keypad") and app.modules.has("board"),"History, desk keys and research boards")
    verify(app.modules.has("patterns"),"Pattern Studio")
    verify(app.stage.nodes.has("shore_pad") and app.db.objects.shore_pad.computer=="shore","Desk keys on a project workstation")
    var art=preload("res://ui/art.gd")
    var pieces=true
    for kind in art.IDS:
        for finish in 6:
            var icon=art.icon(kind,finish) as AtlasTexture
            if not icon or not icon.atlas or not Rect2(Vector2.ZERO,icon.atlas.get_size()).encloses(icon.region):
                pieces=false
    verify(pieces,"Artwork for new objects and file types")
    var cabinet:=Node3D.new()
    preload("res://archive/cabinet.gd").build(cabinet,0)
    verify(cabinet.has_node("IndexCabinet") and cabinet.get_node("IndexCabinet").mesh!=null,"Archive cabinet mesh and shader")
    cabinet.free()
    var cinema:=Props.make("wall_cinema",2)
    verify(cinema.has_node("Screen") and cinema.get_node("Screen").mesh!=null,"Wall cinema display")
    cinema.free()
    var saved_asset:String=db.objects.gift_snap.get("asset","") if db.objects.has("gift_snap") else ""
    var home:String=db.parent("gift_snap")
    var stored:bool=saved_asset!="" and db.shelve({"gift_snap":home}).is_empty()
    verify(stored and db.archive.has("gift_snap") and not db.objects.has("gift_snap"),"File a photo in the archive")
    var returned:bool=stored and db.retrieve(["gift_snap"],false).is_empty()
    verify(returned and db.objects.gift_snap.asset==saved_asset and db.parent("gift_snap")==home,"Restore the original photo")
    verify(app.modules.studio.corners.slots[0]=="studio" and app.modules.studio.corners.slots[1]=="paper","Work corner shortcuts")
    report.profile=db.root
    await RenderingServer.frame_post_draw
    get_viewport().get_texture().get_image().save_png(db.root.path_join("arrival.png"))
    if "--measure" in OS.get_cmdline_user_args():await measure()
    await check_desktop()
    await check_music()
    await check_notepad()
    await check_postcard()
    app.open("phone")
    verify(app.mode=="phone" and is_instance_valid(app.ui.phone_time),"Phone")
    app.close_all()
    app.open("islands")
    await get_tree().create_timer(.26).timeout
    verify(app.modules.travel.chart.points.has("shore"),"Spatial map and landmarks")
    app.open("region_form")
    await get_tree().create_timer(.26).timeout
    var variants=true
    for theme in app.modules.travel.styles:
        if not ResourceLoader.exists("res://regions/previews/"+theme+".jpg"):variants=false
    verify(variants and app.modules.travel.styles.size()==5,"Five landscape previews")
    app.close_all()
    app.open("build",{"kind":"station"})
    await get_tree().create_timer(.26).timeout
    var pos=Vector2(14,6)
    var update=app.builder.placement(pos)
    verify(update.get("put",[]).size()==8 and db.change(update,false,true).is_empty(),"Place a workstation")
    app.close_all()
    var plots:PackedVector2Array=db.native.home_plots(db.area,db.player,0.)
    verify(plots.size()>=3,"Choose a clear building plot")
    for i in Homes.LABELS.size():
        var shell=Homes.outside(db,"new_home",pos,0.,i,i)
        var patch=Homes.new().furnish(db,shell,i)
        var plan="res://art/plans/"+str(i)+".jpg"
        var complete=patch.put.size()>=20 and ResourceLoader.exists(plan) and db.change(patch,false,true).is_empty()
        verify(complete,"Preview furnished "+Homes.LABELS[i])
    if db.objects.has("gift_tape"):
        app.equip("gift_tape")
        app.use("telly")
        var media=app.modules.media
        var until=Time.get_ticks_msec()+7500
        while (media.frame_count<5 or not media.ready()) and Time.get_ticks_msec()<until:await get_tree().process_frame
        verify(media.frame_count>=5 and media.player.get("state","")=="ready","Decode video")
        if media.frame_count>=5:
            await get_tree().create_timer(.2).timeout
            media.take_still()
            var capture=app.modules.web_photo
            verify(app.mode=="web_photo" and capture.source and capture.source.get_size()==Vector2i(media.frame.get_size()),"Full frame capture from film")
            if app.mode=="web_photo":app.back()
            media._eject()
        app.close_all()
    if not preload("res://desktop/platform.gd").wayland() and app.modules.has("editor"):
        app.use("gift_code")
        await get_tree().create_timer(1.45).timeout
        var editor=app.modules.editor
        verify(editor.showing and editor.state.get("visible",false),"Native workbench")
        app.close_all()
        await check_source()
    if not preload("res://desktop/platform.gd").wayland() and app.modules.has("browser"):
        app.open("browser")
        await get_tree().create_timer(.2).timeout
        var browser=app.modules.browser
        verify(browser.focused and browser.empty,"Browser start page")
        if "--verify-web" in OS.get_cmdline_user_args():
            browser.navigate("https://example.org/",false)
            var deadline=Time.get_ticks_msec()+14000
            var ready:=false
            while not ready and Time.get_ticks_msec()<deadline:
                await get_tree().create_timer(.15).timeout
                ready="Example Domain" in browser.active_tab().get("title","") and not browser.active_tab().get("loading",true)
            verify(ready,"Real HTTPS navigation")
            if ready:
                var capture=app.modules.web_photo
                await capture.take()
                verify(app.mode=="web_photo" and capture.source and capture.source.get_width()>=320,"WebView2 capture ready for a frame")
                if app.mode=="web_photo":app.back()
                await get_tree().create_timer(.28).timeout
                verify(app.mode=="browser" and browser.focused and not capture.source,"Return to browsing without storing a capture")
        browser.toggle_split()
        await get_tree().create_timer(.29).timeout
        var desk=app.modules.editor
        var chat=app.modules.studio.prompt.desk
        var left=UI.pixel_rect(browser.dock)
        verify(desk.paired and desk.showing and desk.last_bounds.position.x>left.end.x,"Side by side browser and editor")
        chat.open()
        await get_tree().create_timer(.32).timeout
        var wide=browser._fits_chat(chat)
        var right=UI.pixel_rect(chat.panel)
        left=UI.pixel_rect(browser.dock)
        var fits=desk.paired and desk.last_bounds.position.x>left.end.x and not desk.last_bounds.intersects(right) if wide else not desk.paired
        verify(chat.active("browser") and not right.intersects(left) and fits and not app.service.running_id,"Codex fits the work area without sending a task")
        app.close_all()
    report.checks=checks
    report.problems=problems
    var out=FileAccess.open(db.root.path_join("diagnostics.json"),FileAccess.WRITE)
    out.store_string(JSON.stringify(report,"  "))
    out.close()
    print("DIAGNOSTIC ",JSON.stringify(report))
    await app.shutdown()
    get_tree().quit(1 if problems else 0)

func check_music():
    var db=app.db
    var tuner=app.modules.tuner
    var deck=app.sound.deck
    var complete:=true
    for key in deck.TRACKS:
        var file=FileAccess.open(deck.path(key),FileAccess.READ)
        if not file or file.get_buffer(4).get_string_from_ascii()!="OggS" or not ResourceLoader.exists("res://audio/art/"+key+".png"):complete=false
    verify(complete and deck.TRACKS.size()==13,"All Cove Radio recordings and art")
    var sounds:=0
    for group in app.sound._takes.values():
        for recording in group:
            if recording is AudioStreamOggVorbis and recording.get_length()>.028:sounds+=1
    verify(sounds==58 and not app.sound.typing_enabled(db.active),"Footsteps, characters and opt-in key sounds")
    verify(ResourceLoader.exists("res://views/bay.jpg") and ResourceLoader.exists("res://views/hedge.png"),"Window scenery")
    # Stress mode explicitly switches to Sunset before timing the walk.
    var expected: String="docklights" if report.get("benchmark",{}).get("stress",false) else "sprout"
    verify(deck.ready() and deck.current==expected and deck.position>.02,"Live island soundtrack")
    app.open("tuner")
    await get_tree().create_timer(.26).timeout
    verify(tuner.play.visible and tuner.rows.size()==13 and tuner.cover.image.texture.get_width()==512,"Station and album artwork")
    tuner._personal()
    verify(tuner._separate(db.active) and not tuner._separate("paper") and deck.current==expected,"Keep a station for one work corner")
    tuner._personal()
    var disc=tuner._item_id(expected,"record")
    var print_id=tuner._item_id(expected,"art")
    tuner._copy("record")
    tuner._copy("art")
    var until=Time.get_ticks_msec()+6200
    while not tuner.pending.is_empty() and Time.get_ticks_msec()<until:await get_tree().create_timer(.09).timeout
    var result=db.objects.get(disc,{})
    var saved:bool=result.get("kind","")=="disc"
    if saved:
        var path=db.root.path_join("Objects").path_join(result.asset).path_join("content").path_join(result.filename)
        saved=FileAccess.get_sha256(path)==FileAccess.get_sha256(deck.path(expected))
    verify(saved and db.objects.get(print_id,{}).get("kind","")=="photo","Full Ogg and PNG souvenirs from the packaged game")
    app.close_all()

func check_postcard():
    var cards=app.modules.postcards
    if not app.db.objects.has("gift_picture"):
        verify(false,"Photo ready for project postcard")
        return
    app.open("postcard",{"key":"paper","id":"gift_picture","caption":"Low tide","finish":2})
    await get_tree().create_timer(.24).timeout
    verify(app.mode=="postcard" and cards.surface and cards.surface.size==Vector2i(1500,1000),"Postcard design and custom stamp")
    if app.mode=="postcard":
        await cards._print()
        var until=Time.get_ticks_msec()+6200
        while cards.saving and Time.get_ticks_msec()<until:await get_tree().process_frame
    var item=app.db.objects.get(cards.latest,{})
    verify(app.mode=="photo" and item.get("postcard",{}).get("corner")=="paper" and app.db.stored(item.id) and app.db.active=="studio","Print a linked postcard without switching projects")
    app.close_all()

func check_notepad():
    app.open("note")
    var paper=app.modules.pockets.paper
    paper._name.text="Birdwatch.md"
    paper._page.text="Grey heron by the tide pools.\n"
    paper._page.text_changed.emit()
    verify(paper.drafts.has(app.db.active) and app.modules.options.has_pending_work(),"Guard unsaved note")
    paper.save()
    var until=Time.get_ticks_msec()+6200
    while app.mode=="note" and Time.get_ticks_msec()<until:await get_tree().process_frame
    var found=false
    for item in app.db.inside("bag")+app.db.inside(app.db.LOCKER):
        if item.get("filename","")=="Birdwatch.md":
            var path=app.db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)
            found=FileAccess.get_file_as_string(path)=="Grey heron by the tide pools.\n"
    verify(found and not paper.drafts,"Keep a note in Pockets or Locker")
    app.close_all()

func check_source():
    var db=app.db
    var name="dock-check.ts"
    var path:String=db.project().path.path_join(name)
    if not path.simplify_path().begins_with(db.root.simplify_path()+"/") or FileAccess.file_exists(path):
        verify(false,"Isolated project path")
        return
    var f=FileAccess.open(path,FileAccess.WRITE)
    if not f:
        verify(false,"Create temporary source")
        return
    f.store_string("export const tide = 3\n")
    f.close()
    var marker:Dictionary=db.pin_sources(db.active,[{"relative":name,"cursor":{"line":1,"column":14}}])
    verify(marker.has("pins"),"Pin a saved project file")
    if not marker.has("pins"):return
    app.open("quick_find",{"query":name+" source pin"})
    var palette=app.modules.quick_find
    await get_tree().create_timer(.21).timeout
    verify(palette.results.size()==1 and palette.results[0].get("id","")==marker.pins[0].id,"Locate the source pin")
    palette.follow(false)
    var until=Time.get_ticks_msec()+6500
    var shown=false
    while not shown and Time.get_ticks_msec()<until:
        await get_tree().create_timer(.10).timeout
        shown=app.mode=="editor" and db.project().get("files",[]).any(func(doc):return doc.get("relative","")==name)
    verify(shown and not app.modules.editor.dirty(),"Open the original in Workbench without modifying it")
    app.close_all()

func _key(key:Key,down:bool):
    # These events are injected only into this disposable game instance.
    var event:=InputEventKey.new()
    event.pressed=down
    event.keycode=key
    event.physical_keycode=key
    Input.parse_input_event(event)

func _compiled():
    return {
        "canvas":int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)),
        "draw":int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)),
        "mesh":int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH)),
        "specialization":int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)),
        "surface":int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE))
    }

func measure():
    var sync := DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED
    app.set_vsync(false)
    var stage=app.stage
    var previous=app.force_input
    var quality=app.db.settings.get("quality",2)
    var stress="--stress" in OS.get_cmdline_user_args()
    if stress:
        quality=3
        app.db.settings.quality=3
        app.db.settings.weather="Rain"
        app.db.settings.lighting="Sunset"
        app.apply_settings()
    app.force_input=true
    var viewport=get_viewport().get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(viewport,true)
    var samples:Array[float]=[]
    var gpu:Array[float]=[]
    var cpu:Array[float]=[]
    var spikes:=[]
    var longest:=0.
    var peak:={}
    var polygons:=0.
    var draws:=0.
    var distance:=0.
    var drop60:=0
    var drop120:=0
    var last=app.db.player
    var keys=[
        [0.,KEY_W,true],[.32,KEY_SHIFT,true],[1.44,KEY_SHIFT,false],[1.68,KEY_W,false],
        [1.89,KEY_S,true],[2.08,KEY_SHIFT,true],[3.42,KEY_SHIFT,false],[3.57,KEY_S,false],
        [3.7,KEY_Q,true],[4.62,KEY_Q,false],[4.83,KEY_R,true],[5.75,KEY_R,false],
        [5.9,KEY_A,true],[6.22,KEY_A,false],[6.34,KEY_D,true],[6.66,KEY_D,false]
    ]
    await get_tree().create_timer(.45).timeout
    var start=Time.get_ticks_usec()
    var before=start
    var compiled=_compiled()
    var elapsed:=0.
    var next:=0
    while elapsed<6.95:
        while next<keys.size() and elapsed>=keys[next][0]:
            _key(keys[next][1],keys[next][2])
            next+=1
        await get_tree().process_frame
        var now=Time.get_ticks_usec()
        var ms=(now-before)*.001
        samples.append(ms)
        gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
        cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
        if ms>longest or (ms>16.666 and spikes.size()<20):
            var spike={"ms":ms,"at_s":snappedf(elapsed,.001),"frame":samples.size(),"gpu":gpu.back(),"cpu":cpu.back(),"player":str(app.db.player),"compiled":_compiled()}
            if ms>longest:
                peak=spike
                longest=ms
            if ms>16.666 and spikes.size()<20:spikes.append(spike)
        if ms>1000./60.:drop60+=1
        if ms>1000./120.:drop120+=1
        before=now
        elapsed=(now-start)*.000001
        distance+=last.distance_to(app.db.player)
        last=app.db.player
        polygons+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
        draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
    for key in [KEY_W,KEY_S,KEY_A,KEY_D,KEY_SHIFT,KEY_Q,KEY_R]:_key(key,false)
    var frames=samples.size()
    var fps=frames/elapsed
    samples.sort()
    gpu.sort()
    cpu.sort()
    RenderingServer.viewport_set_measure_render_time(viewport,false)
    report.performance={"start":compiled,"finish":_compiled(),"delays":spikes,"max":peak}
    print("TRACE ",JSON.stringify(report.performance))
    report.benchmark={"size":str(get_window().size),"quality":quality,"frames":frames,"fps":snappedf(fps,.1),
        "median_ms":samples[frames/2],"p95_ms":samples[floori(frames*.95)],"p99_ms":samples[floori(frames*.99)],
        "gpu_median":gpu[frames/2],"gpu_p99":gpu[floori(frames*.99)],"cpu_p99":cpu[floori(frames*.99)],
        "max_ms":samples.back(),"gpu":RenderingServer.get_video_adapter_name(),"stress":stress,
        "slower_than_60":drop60,"slower_than_120":drop120,"walked_m":snappedf(distance,.01),
        "polygons":int(polygons/frames),"calls":int(draws/frames)}
    print("BENCH ",JSON.stringify(report.benchmark))
    verify(distance>8.,"Movement with keyboard input")
    app.force_input=previous
    stage.home()
    app.set_vsync(sync)
