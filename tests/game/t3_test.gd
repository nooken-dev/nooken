extends "res://qa/ui_test.gd"
## Only run through tests/desktop/test-t3.mjs. The source is a disposable renderer.
## No desktop capture, global input or connection to a live T3 session.
const Paint=preload("res://ui/paint.gd")
var channel:String
var nonce:String
var sequence:=0
var desk
var view
var first:Dictionary
var suffix:=""

func signal_fixture(op:String,params:={})->Dictionary:
    sequence+=1
    var request:={"op":op,"id":sequence,"token":nonce}
    request.merge(params)
    var file:=FileAccess.open(channel.path_join("request.json"),FileAccess.WRITE)
    if not file:
        check(false,"Can write to the private desktop fixture")
        return {}
    file.store_string(JSON.stringify(request))
    file.close()
    var stop:=Time.get_ticks_msec()+6500
    while Time.get_ticks_msec()<stop:
        await create_timer(.045).timeout
        var snapshot:=FileAccess.open(channel.path_join("state.json"),FileAccess.READ)
        if not snapshot:continue
        var s=JSON.parse_string(snapshot.get_as_text())
        snapshot.close()
        if s and s.get("id",-1)==sequence:
            if not s.ok:check(false,"Fixture "+op+" · "+s.error)
            return s
    check(false,"No reply from the desktop fixture for "+op)
    return {}

func until_state(goal:String,limit:=3500)->bool:
    var deadline:=Time.get_ticks_msec()+limit
    while desk.state!=goal and Time.get_ticks_msec()<deadline:
        await create_timer(.045).timeout
    if goal!=desk.state:
        print("Waiting for ",goal," ended at ",desk.state)
        return false
    return true

func button(name:String):
    return game.ui.overlay.find_child(name,true,false)

func press(name:String):
    # A newly opened menu can have a valid tile before its first layout pass.
    # Follow the rendered button through the entrance animation before clicking.
    var deadline := Time.get_ticks_msec() + 3500
    var previous := Rect2()
    while Time.get_ticks_msec() < deadline:
        await RenderingServer.frame_post_draw
        var node: Control = button(name)
        if not is_instance_valid(node) or not node.is_visible_in_tree(): continue
        var rect := node.get_global_rect()
        if rect.has_area() and rect == previous and root.get_visible_rect().has_point(rect.get_center()):
            await click(node)
            await create_timer(.24).timeout
            return
        previous = rect
    check(false, "Find a visible, settled " + name)

func bounds(s:Dictionary)->Rect2i:
    var a:Dictionary=s.bounds
    var scale:float=s.get("scale",1.)
    return Rect2i(roundi(a.x*scale),roundi(a.y*scale),roundi(a.width*scale),roundi(a.height*scale))

func fitted(s:Dictionary)->bool:
    var expected:Rect2i=desk.native_area()
    expected.position+=root.position
    var meta:Dictionary=desk._call("sync")
    var c:Array=meta.get("client",[])
    if not meta.get("attached",false) or c.size()!=4:
        print("Window has no verified native parent at ",desk.state)
        return false
    var inner:=Rect2i(int(c[0]),int(c[1]),int(c[2]),int(c[3]))
    if expected.position.distance_to(inner.position)>3. or inner.size!=expected.size or desk.pixel_size!=expected.size:
        print("Expected native client ",expected," texture ",desk.pixel_size," client ",inner)
        return false
    return not s.minimized and s.visible and not s.maximized

func verify_window(label:String):
    await create_timer(.27).timeout
    var ready:bool=await until_state("docked")
    var deadline:=Time.get_ticks_msec()+5400
    while ready and (not desk.live_texture or desk.pixel_size!=desk.native_area().size) and Time.get_ticks_msec()<deadline:
        await create_timer(.055).timeout
    if not desk.live_texture:
        print("No captured client at ", desk.state)
        if is_instance_valid(desk.content):
            for caption in desk.content.find_children("*", "Label", true, false):
                print("Status ", caption.text)
    var s:=await signal_fixture("ping")
    check(ready and desk.live_texture!=null and desk.surface.visible and s.get("hwnd")==first.hwnd and fitted(s),label)

func remote_point(s:Dictionary,key:String)->Vector2:
    var scale:float=s.get("pixelRatio",1.)
    var native_point:=Vector2(s[key].x,s[key].y)*scale
    # Browser controls are above the document. The fixture has no bottom bar.
    native_point.y+=roundf(desk.pixel_size.y-s.client.height*scale)
    if native_point.y<desk.title_height:
        return desk.title_strip.global_position+native_point*desk.title_strip.size/Vector2(desk.title_width,desk.title_height)
    native_point.y-=desk.title_height
    return desk.surface.global_position+native_point*desk.surface.size/Vector2(desk.pixel_size.x,desk.pixel_size.y-desk.title_height)

func through_surface():
    await create_timer(.32).timeout
    var s:=await signal_fixture("ping")
    var meta:Dictionary=desk._call("sync")
    print("Surface layer ",meta.get("paired")," ",meta.get("key_target")," ",meta.get("game_active")," keys ",meta.get("input"))
    print("Surface before ",s.get("visibility","")," ",s.focused," ",s.bounds," texture ",desk.pixel_size," frames ",desk.presented," game focus ",root.has_focus())
    var click_pos:=remote_point(s,"clickPoint")
    if desk.kind in ["edge","chrome"]:
        var pixels:Image=desk.live_texture.get_image()
        var x:=pixels.get_width()/2
        var bottom:=pixels.get_pixel(x,pixels.get_height()-5)
        var top:=pixels.get_pixel(x,pixels.get_height()-roundi(s.client.height*s.pixelRatio)+4)
        if not (bottom.r>.55 and bottom.b<.35 and top.g>.40 and top.b<.30):
            print("Browser markers ",bottom," ",top," game ",root.position," texture ",desk.pixel_size," client ",s.client)
        check(bottom.r>.55 and bottom.b<.35 and top.g>.40 and top.b<.30,"Browser page is painted at both edges")
    var baseline:int=s.clicks
    var frames:int=desk.presented
    check(frames>0 and desk.surface.texture==desk.live_texture and meta.get("attached",false),"Godot owns a live app texture")
    var original:=root.get_texture().get_image()
    await hit(click_pos,MOUSE_BUTTON_LEFT,true)
    await create_timer(.34).timeout
    var a:=await signal_fixture("ping")
    if a.clicks!=baseline+1:
        print("Pointer test ",click_pos," clip ",desk.surface.get_global_rect()," source ",desk.pixel_size," active ",a.focused," element ",a.get("focusedElement","-"))
    check(a.clicks==baseline+1,"Click in Godot reaches the native renderer once")
    await hit(remote_point(a,"draftPoint"),MOUSE_BUTTON_LEFT,true)
    await create_timer(.35).timeout
    var b:=await signal_fixture("ping")
    meta=desk._call("sync")
    if "--focus-test" in OS.get_cmdline_user_args():
        check(meta.get("input",false),"Windows keyboard belongs to the real app control")
        root.grab_focus()
        await create_timer(.24).timeout
        var back_meta:Dictionary=desk._call("sync")
        check(back_meta.game_active and not back_meta.input and desk.joined and desk.live_texture!=null,"Game regains focus without hiding the app")
        await hit(remote_point(a,"draftPoint"),MOUSE_BUTTON_LEFT,true)
        await create_timer(.34).timeout
        meta=desk._call("sync")
        check(meta.get("input",false),"Click restores native keyboard focus")
        root.grab_focus()
        await create_timer(.22).timeout
    print("Surface layer ",meta.get("paired")," ",meta.get("key_target")," ",meta.get("game_active")," keys ",meta.get("input"))
    print("Surface after ",b.get("visibility","")," ",b.focused," ",b.bounds," texture ",desk.pixel_size," frames ",desk.presented," game focus ",root.has_focus())
    check(b.draftFocused,"A Godot click selects the native text field")
    await RenderingServer.frame_post_draw
    var after:=root.get_texture().get_image()
    var clipped:=Paint.pixel_rect(desk.surface).grow(-12)
    check(desk.presented>frames and original.get_region(clipped).get_data()!=after.get_region(clipped).get_data(),"App updates reach Godot after changing focus")
    if s.get("titlebar",false):
        check(desk.title_strip.visible and desk.title_height==roundi(s.titleHeight*s.scale) and desk.title_width<desk.pixel_size.x,"Layout samples the app toolbar separately")
        check(not desk.title_strip.get_global_rect().intersects(desk.surface.get_global_rect()) and button("WindowControls")==null,"No patch over native window controls")
        await hit(remote_point(s,"titlePoint"),MOUSE_BUTTON_LEFT,true)
        await create_timer(.36).timeout
        var title:=await signal_fixture("ping")
        check(title.titleClicks==s.titleClicks+1,"Actual Electron toolbar works in the game's title strip")
        var pos:=remote_point(s,"dragPoint")
        for down:bool in [true,false]:
            var drag:=InputEventMouseButton.new()
            drag.position=pos if down else pos+Vector2(110,120)
            drag.button_index=MOUSE_BUTTON_LEFT
            drag.pressed=down
            root.push_input(drag,true)
            if down:
                var move:=InputEventMouseMotion.new()
                move.position=pos+Vector2(110,120)
                move.button_mask=MOUSE_BUTTON_MASK_LEFT
                move.relative=Vector2(110,120)
                root.push_input(move,true)
            await process_frame
        await create_timer(.25).timeout
        check(desk.joined and desk.state=="docked" and fitted(await signal_fixture("ping")),"Dragging Electron chrome never detaches the view")
    await capture("app_input_"+desk.kind+suffix)

func open_computer_app(which: String) -> void:
    game.use("shore")
    var browser := which in ["edge", "chrome"]
    var tile := "DeskBrowser" if browser else ("DeskT3" if which == "t3" else "DeskWeChat")
    check(game.mode == "computer" and button(tile), "The computer offers the selected desktop app")
    if browser: check(button("DeskWeb") != null, "The computer also offers the built-in browser")
    await press(tile)
    if browser and desk.kind == "browser":
        check(button("PickChrome") and button("PickEdge"), "Choose between native browsers")
        await capture("app_browser_choice" + suffix)
        await press("Pick" + which.capitalize())


func check_session_choice(which: String) -> void:
    var key: String = game.desktop_workspace() + "/" + which
    check(desk.joined and not desk.selection.is_empty() and desk.remembered.get(key) == desk.selection,
        "Remember the chosen window for this desktop session")
    check(not JSON.stringify(db.project()).contains(desk.selection), "Keep the Windows token out of saved project data")


func exercise():
    channel=OS.get_environment("NOOKEN_QA_T3_DIR")
    nonce=OS.get_environment("NOOKEN_QA_T3_TOKEN")
    var flags:=OS.get_cmdline_user_args()
    if "--t3-fixture" not in flags or not OS.is_debug_build() or not channel.is_absolute_path() or nonce.length()!=36 or not OS.get_environment("NOOKEN_QA_T3_PID").is_valid_int():
        printerr("FAIL This test requires a fresh desktop fixture.")
        quit(1)
        return
    if "--monitor-edge" in flags:root.position=Vector2i(48,82)-root.size
    if "--in-display" in flags:root.position=Vector2i(145,126)
    if "--again" in flags:sequence=2000
    first=await signal_fixture("ping")
    if not first or int(first.pid)!=int(OS.get_environment("NOOKEN_QA_T3_PID")):
        printerr("FAIL Could not check the fixture identity.")
        quit(1)
        return
    await boot(profile_root().path_join("t3-user"))
    desk=game.modules.t3
    view=game.modules.island_view
    var size := "%dx%d" % [root.size.x, root.size.y]
    check("--expected-size=" + size in flags, "Game uses the requested window size (%s)" % size)
    suffix="_compact" if root.size.x<1200 else ""
    check(not desk.state and not desk.joined,"No automatic attachment at startup")
    var which:=OS.get_environment("NOOKEN_QA_APP")
    if which in ["edge","chrome","wechat"]:
        await another_app(which,flags)
        await done()
        return
    if "--again" in flags:
        check(db.objects.shore.get("open_t3",false) and game.stage.screen_source.has("shore"),"Dedicated computer and wallpaper survive a cold start")
        check(not desk.remembered and not desk.pending and not desk.choices,"Cold start retains no Windows session handles")
        await open_computer_app("t3")
        check(game.mode=="t3" and desk.state=="choose" and not desk.pending,"Confirm the real window again next time")
        if "--close" in flags:check(not desk.choices and not desk.joined,"Closed app waits for explicit start")
        else:
            check(desk.choices.size()==1 and (await signal_fixture("ping")).bounds==first.bounds,"No automatic attachment after restart")
            await press("JoinT30")
            await verify_window("Reattach after restarting")
        await done()
        return
    check(game.ui.play.find_child("HudT3",true,false)!=null,"Island shortcut")
    await keyboard(KEY_I)
    await capture("t3_pockets"+suffix)
    check(game.mode=="bag" and button("PocketSettings") and not button("DeskT3") and not desk.joined,
        "Pockets leaves native windows on the desktop")
    if failures:await done();return
    game.close_all()
    await keyboard(KEY_T,true)
    await capture("t3_desk"+suffix)
    check(game.mode=="t3" and desk.state=="choose" and desk.choices.size()==1,"Only the approved Electron window appears")
    if failures:await done();return
    check(desk.choices[0].label=="Test desk" and not desk.choices[0].has("title"),"No window content in picker")
    check((await signal_fixture("ping")).bounds==first.bounds and not desk.joined,"Inspecting the desk leaves the app untouched")
    check(desk.remembered.is_empty() and desk.selection.is_empty(),"Opening the chooser stores no selection")
    await keyboard(KEY_ESCAPE)
    check(game.mode.is_empty(),"Esc leaves the chooser without moving the app")
    game.close_all()
    game.use("shore")
    await capture("t3_computer"+suffix)
    check(game.mode=="computer" and button("DeskT3"),"T3 on a placed computer")
    game.close_all()
    # Older saves still identify a computer's wallpaper with open_t3. Exercise
    # migration through the database since current computer menus always show apps.
    var legacy: Dictionary = db.objects.shore.duplicate(true)
    legacy.open_t3 = true
    check(db.change({"put":[legacy]}, true).is_empty(), "Load a computer saved with the original desktop shortcut")
    check(game.modules.screens.is_t3("shore") and game.stage.screen_source.get("shore")==game.modules.screens.T3_SUNSET,
        "A saved shortcut draws the illustrated wallpaper without attaching a window")
    check(not db.undo() and not game.stage.screen_source.has("shore"),"Undo the legacy wallpaper assignment")
    check(not db.undo(false) and game.stage.screen_source.has("shore"),"Redo the legacy wallpaper assignment")
    await capture("t3_workstation"+suffix)
    game.open("item",{"id":"shore"})
    await create_timer(.32).timeout
    await press("ComputerMenu")
    check(game.mode=="computer" and button("DeskT3"),"An older desktop shortcut still exposes the computer menu")
    game.close_all()
    game.equip("pocket_usb")
    game.use("shore")
    check(game.mode=="computer" and not desk.joined and button("DeskT3"),"A placed computer asks which app to use")
    await press("DeskT3")
    check(db.objects.pocket_usb.holder=="bag","Opening the T3 desk leaves its held drive in Pockets")
    check(game.mode=="t3" and desk.computer_id=="shore" and button("ComputerSettings"),"T3 keeps the selected computer and its menu")
    check(desk.choices.size()==1 and not desk.pending,"Explicit selection before attaching")
    if failures:await done();return
    await press("JoinT30")
    await verify_window("Desktop app fits below the Godot toolbar")
    if failures:
        await capture("t3_failed"+suffix)
        await done()
        return
    await capture("t3_live"+suffix)
    await through_surface()
    check_session_choice("t3")
    check(game.sound.working,"T3 uses this corner’s work music settings")
    check(not game.modules.screens.mirroring(),"T3 opens without sharing onto a physical monitor")
    if suffix.is_empty():
        check(view.showing and view.mirror.visible and view.camera.current,"Live island camera with opt-in monitor")
        await click(view.mirror)
        await create_timer(.28).timeout
        check(game.modules.screens.linked=="shore" and game.stage.screen_source.shore==desk.live_texture and desk.live_texture.has_meta(&"windows_client"),"A real app texture appears on the selected 3D computer")
        await capture("t3_monitor"+suffix)
        await press("ShowIsland")
        check(not game.modules.screens.mirroring() and game.stage.screen_source.shore==game.modules.screens.T3_SUNSET,"The 3D monitor returns to wallpaper on hiding the island")
        await verify_window("Hide the island while preserving the app")
        check(not view.showing and not db.project().t3_island,"Project keeps the native layout")
        await press("ShowIsland")
        check(view.showing,"Bring the island back")
    else:
        check(not view.showing and not desk.island.visible,"Compact window leaves enough width for native controls")
    var typed:=await signal_fixture("type",{"text":"Tide pool · 北岸"})
    check(typed.text=="Tide pool · 北岸","Typing goes to the real renderer")
    check((await signal_fixture("shortcut")).shortcuts==1,"App handles its own Ctrl+B")
    var prior:Dictionary=await signal_fixture("ping")
    check((await signal_fixture("click")).clicks==prior.clicks+1,"App receives real renderer button clicks")
    var start_size:=root.size
    var start_pos:=root.position
    root.position+=Vector2i(37,44)
    root.size=Vector2i(1396,761)
    await verify_window("Native window follows game moves and resizes")
    root.size=start_size
    root.position=start_pos
    await verify_window("Restore original game dimensions")
    var modal:=await signal_fixture("modal",{"open":true})
    check(modal.modal and not modal.enabled and await until_state("dialog"),"Allow a native dialog to take focus")
    check(desk.bring.disabled,"No focus stealing from dialogs")
    await signal_fixture("modal",{"open":false})
    await verify_window("Return to the same window from the dialog")
    await press("ReturnToIsland")
    var out:=await signal_fixture("ping")
    if out.bounds!=first.bounds:print("Original ",first.bounds," now ",out.bounds)
    check(game.mode=="" and out.visible and out.bounds==first.bounds,"Returning restores native window position and size")
    check(not view.showing and not desk.is_processing(),"No desk polling or camera after returning")
    await keyboard(KEY_T,true)
    await verify_window("Ctrl+T returns to the same selected window")
    check((await signal_fixture("ping")).text==typed.text,"Unsent text survives a round trip")
    await signal_fixture("secondary",{"open":true})
    await press("SwitchWindow")
    await create_timer(.22).timeout
    check(desk.state=="choose" and desk.choices.size()==2,"Choose among independent top-level windows")
    await capture("t3_windows"+suffix)
    var k:int=desk.choices.find_custom(func(option):return option.label=="Second test desk")
    if k>=0:
        await press("JoinT3"+str(k))
        check(await until_state("docked") and (await signal_fixture("ping")).bounds==first.bounds,"Only the selected window moves")
        await signal_fixture("secondary",{"open":false})
        check(await until_state("closed") and not desk.joined,"A closed second window never redirects to the first")
    else:check(false,"Find second window")
    game.close_all()
    await keyboard(KEY_T,true)
    await create_timer(.24).timeout
    check(game.mode=="t3" and desk.state=="choose","Ctrl+T asks for a replacement only after the selected window closes")
    await press("JoinT30")
    await verify_window("Reattach the primary window")
    if failures:await done();return
    if "--extended" in flags:await extra()
    if "--close" in flags:
        var closed:=await signal_fixture("close")
        check(closed.closed and await until_state("closed"),"Closing T3 leaves the island available")
        await press("ReturnToIsland")
        check(not game.mode,"Return after the app closes")
    else:check(desk.joined,"Close the game with a live app still at the desk")
    await done()

func extra():
    game.close_all()
    var chosen: String = desk.remembered.get(game.desktop_workspace() + "/t3", "")
    game.open_project("paper", "t3")
    await verify_window("Opening the same desktop in Field Notes reuses the chosen window")
    check(db.active=="paper" and desk.selection==chosen, "Field Notes opens only the approved app")
    await capture("t3_corners"+suffix)
    await press("ReturnToIsland")
    game.open_project("studio","t3")
    await verify_window("Return to the studio without changing the selected app")
    check(db.active=="studio" and desk.selection==chosen, "The desktop choice follows the live session")
    if failures:return
    # The game now owns the bounds. A native move must change neither
    # app membership nor the chosen split.
    if view.showing:
        var anchor:=await signal_fixture("ping")
        var before:float=view.width
        await signal_fixture("move",{"x":int(anchor.bounds.x)+133,"width":int(anchor.bounds.width)-133})
        await create_timer(.53).timeout
        check(desk.joined and desk.state=="docked" and is_equal_approx(view.width,before) and fitted(await signal_fixture("ping")),"Native sizing never pulls the app out of its parent")
        if failures:return
        view.width+=87.
        view.layout()
        view.store_width()
        await verify_window("The game divider controls the native viewport")
        var adjusted:float=view.width
        await press("ReturnToIsland")
        check((await signal_fixture("ping")).bounds==first.bounds,"Restore original desktop bounds after changing the split")
        await keyboard(KEY_T,true)
        await verify_window("Resume T3 after a native resize")
        check(absf(view.width-adjusted)<2.,"Remember the changed width for this corner")
    await signal_fixture("minimize")
    check(await until_state("minimized"),"Users can minimize the app")
    await press("RestoreT3")
    await verify_window("Bring a minimized app back")
    await press("UndockT3")
    var current:=await signal_fixture("ping")
    check(not game.mode and current.bounds==first.bounds,"Undock restores independent Windows use")
    await keyboard(KEY_T,true)
    await verify_window("Redock from Windows")
    await signal_fixture("move",{"x":int(first.bounds.x),"y":int(first.bounds.y),"width":int(first.bounds.width),"height":int(first.bounds.height)})
    await verify_window("A native move stays attached and returns to the desk area")
    check(desk.joined and game.mode=="t3","Only Undock releases the app to Windows")

func another_app(which:String,flags:PackedStringArray):
    if "--again" in flags:
        check(not desk.remembered and not desk.selection, "Cold start retains no Windows session handles")
        await open_computer_app(which)
        check(desk.kind==which and desk.state=="choose" and not desk.pending,"A new game session asks before attaching")
        if "--close" in flags:check(not desk.choices,"Closed external window stays closed")
        else:
            var current := await signal_fixture("ping")
            check(desk.choices.size() == 1, "The chooser still lists the original " + which + " window")
            check(current.get("hwnd") == first.hwnd and current.get("bounds") == first.bounds,
                "Restart leaves the original app undisturbed")
            if failures:
                print("Windows listed ", desk.choices.size(), " original ", first.bounds, " now ", current.get("bounds"),
                    " visible ", current.get("visible"), " minimized ", current.get("minimized"))
        return
    await open_computer_app(which)
    await capture("app_chooser_"+which+suffix)
    check(game.mode=="t3" and desk.kind==which and desk.state=="choose" and desk.choices.size()==1,"Only the approved "+which+" test window appears")
    if failures:return
    check(not desk.choices[0].has("title") and desk.choices[0].app==which and not desk.pending,"Never list a native title or silently capture a new window")
    check((await signal_fixture("ping")).bounds==first.bounds,"Opening the app picker leaves the window alone")
    await press("JoinT30")
    await verify_window("Godot gets a live "+which+" client view")
    await capture("app_live_"+which+suffix)
    if failures:return
    check_session_choice(which)
    await through_surface()
    var typed:=await signal_fixture("type",{"text":"Tide pool · 北岸"})
    check(typed.text=="Tide pool · 北岸","Real renderer preserves a Unicode draft")
    var start_size:=root.size
    var start_pos:=root.position
    if "--monitor-edge" in flags:root.position=Vector2i(4800,165)
    root.size=Vector2i(1366,768)
    if "--monitor-edge" in flags:
        root.position=Vector2i(60,84)-root.size
    else:
        root.position+=Vector2i(23,38)
    await verify_window("Client follows moving and resizing the game")
    await through_surface()
    if "--monitor-edge" in flags:root.position=Vector2i(4800,165)
    root.size=start_size
    root.position=start_pos
    await verify_window("Original game dimensions")
    await press("ReturnToIsland")
    var moved:=await signal_fixture("ping")
    check(moved.bounds==first.bounds and moved.text==typed.text,"Restore original window and keep the draft")
    check(not desk.live_texture and not desk.is_processing() and not desk.joined,"Drop the texture immediately on leaving")
    await open_computer_app(which)
    await verify_window("Return to the chosen "+which+" window")
    check((await signal_fixture("ping")).text==typed.text,"App kept its state")
    if "--close" in flags:
        var closed:=await signal_fixture("close")
        check(closed.closed and await until_state("closed") and not desk.live_texture,"Closing the source clears the presentation")
