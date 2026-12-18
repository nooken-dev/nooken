extends "res://qa/ui_test.gd"
## Only run through tools/test-t3.mjs. The source is a disposable renderer.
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
        check(false,"Can write to the private Electron fixture")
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
    check(false,"No reply from Electron for "+op)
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
    var node=button(name)
    if not node or not node.is_visible_in_tree():
        check(false,"Find "+name)
        return
    await click(node)
    await create_timer(.24).timeout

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
        print("No captured client at ",desk.state,". Status ",desk.headline.text)
        for caption in desk.content.find_children("*","Label",true,false):print("Status ",caption.text)
    var s:=await signal_fixture("ping")
    check(ready and desk.live_texture!=null and desk.surface.visible and s.hwnd==first.hwnd and fitted(s),label)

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

func exercise():
    channel=OS.get_environment("PUFFIN_QA_T3_DIR")
    nonce=OS.get_environment("PUFFIN_QA_T3_TOKEN")
    var flags:=OS.get_cmdline_user_args()
    if "--t3-fixture" not in flags or not OS.is_debug_build() or not channel.is_absolute_path() or nonce.length()!=36 or not OS.get_environment("PUFFIN_QA_T3_PID").is_valid_int():
        printerr("FAIL This test requires the fresh Electron fixture.")
        quit(1)
        return
    if "--monitor-edge" in flags:root.position=Vector2i(48,82)-root.size
    if "--in-display" in flags:root.position=Vector2i(145,126)
    if "--again" in flags:sequence=2000
    first=await signal_fixture("ping")
    if not first or int(first.pid)!=int(OS.get_environment("PUFFIN_QA_T3_PID")):
        printerr("FAIL Could not check the fixture identity.")
        quit(1)
        return
    await boot(profile_root().path_join("t3-user"))
    desk=game.modules.t3
    view=game.modules.island_view
    suffix="_compact" if root.size.x<1200 else ""
    check(not desk.state and not desk.joined,"No automatic attachment at startup")
    var which:=OS.get_environment("PUFFIN_QA_APP")
    if which in ["edge","chrome","wechat"]:
        await another_app(which,flags)
        await done()
        return
    if "--again" in flags:
        check(db.objects.shore.get("open_t3",false) and game.stage.screen_source.has("shore"),"Dedicated computer and wallpaper survive a cold start")
        check(not desk.remembered and not desk.pending and not desk.choices,"Cold start retains no Windows session handles")
        game.use("shore")
        await create_timer(.43).timeout
        check(game.mode=="t3" and desk.state=="choose" and not desk.pending,"Confirm the real window again next time")
        if "--close" in flags:check(button("StartT3")!=null and not desk.choices,"Closed app waits for explicit start")
        else:
            check(desk.choices.size()==1 and (await signal_fixture("ping")).bounds==first.bounds,"No automatic attachment after restart")
            await press("JoinT30")
            await verify_window("Reattach after restarting")
        await done()
        return
    check(game.ui.play.find_child("HudT3",true,false)!=null,"Island shortcut")
    await keyboard(KEY_TAB)
    await capture("t3_phone"+suffix)
    check(game.mode=="phone" and not is_instance_valid(button("PhoneT3")),"Phone leaves apps on the desktop")
    if failures:await done();return
    game.close_all()
    await keyboard(KEY_T,true)
    await capture("t3_desk"+suffix)
    check(game.mode=="t3" and desk.state=="choose" and desk.choices.size()==1,"Only the approved Electron window appears")
    if failures:await done();return
    check(desk.choices[0].label=="Test desk" and not desk.choices[0].has("title"),"No window content in picker")
    check((await signal_fixture("ping")).bounds==first.bounds and not desk.joined,"Inspecting the desk leaves the app untouched")
    check(not db.project().get("resume",{}).get("page","")=="t3","Cancel needs no new resume entry")
    await keyboard(KEY_ESCAPE)
    check(game.mode.is_empty(),"Esc leaves the chooser without moving the app")
    game.close_all()
    game.use("shore")
    await capture("t3_computer"+suffix)
    check(game.mode=="computer" and button("DeskT3"),"T3 on a placed computer")
    await press("PinDesktopT3")
    check(db.objects.shore.get("open_t3",false) and game.label_for("shore").begins_with("T3 Code"),"Pin a direct shortcut to a real computer")
    check(game.stage.screen_source.get("shore")==game.modules.screens.T3_SUNSET,"Illustrated monitor without a desktop capture")
    game.close_all()
    check(not db.undo() and not game.stage.screen_source.has("shore"),"Undo the assignment")
    check(not db.undo(false) and game.stage.screen_source.has("shore"),"Redo the assignment")
    await capture("t3_workstation"+suffix)
    game.open("item",{"id":"shore"})
    await create_timer(.32).timeout
    await press("ComputerMenu")
    check(game.mode=="computer" and button("PinDesktopT3"),"Computer menu remains accessible on a dedicated desk")
    await press("PinDesktopT3")
    check(not db.objects.shore.has("open_t3"),"Return to the computer menu as default")
    await press("PinDesktopT3")
    game.close_all()
    game.equip("pocket_usb")
    game.use("shore")
    check(db.objects.pocket_usb.holder=="shore" and game.mode=="storage","USB insertion takes priority over T3")
    game.close_all()
    game.use("shore")
    await create_timer(.25).timeout
    check(game.mode=="t3" and desk.computer_id=="shore" and button("ComputerSettings"),"Using the 3D computer goes straight to its T3 desk")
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
    check(desk.joined and db.project().resume=={"page":"t3"},"Only surface type goes into saved project data")
    check(game.sound.working and not game.modules.studio.prompt.desk.active(),"Quiet desk without another chat overlay")
    check(not game.service.running_id and not game.modules.screens.mirroring(),"No task and no sharing onto a physical monitor")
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
    await keyboard(KEY_SPACE,true)
    await verify_window("Ctrl+Space returns to the same selected window")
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
    await keyboard(KEY_J,true)
    await capture("t3_chat"+suffix)
    check(game.mode=="codex" and is_instance_valid(button("UseDesktopT3")),"Desktop choice beside Pip’s separate Codex panel")
    if game.mode=="codex" and button("UseDesktopT3"):
        var field=game.modules.studio.prompt.field
        field.text="A local draft for Pip"
        await press("UseDesktopT3")
        await verify_window("Switch from Codex without sending anything")
        var draft:=await signal_fixture("ping")
        check(draft.text=="Tide pool · 北岸" and not game.service.running_id,"The desktop draft is independent of Pip")
        await keyboard(KEY_ESCAPE)
        await create_timer(.27).timeout
        check(game.mode=="codex" and game.modules.studio.prompt.field.text=="A local draft for Pip","Back restores the unsent island draft")
        game.close_all()
    game.open("projects",{"view":"paper"})
    await capture("t3_corners"+suffix)
    await press("DeskT3")
    check(db.active=="paper" and desk.state=="choose" and not desk.joined,"A different corner requires a window choice")
    await press("JoinT30")
    await verify_window("Other corner can opt in to the same app")
    await press("ReturnToIsland")
    check(game.modules.studio.last_view("studio").get("page","")=="codex","Back to Pip made it the most recent app")
    game.modules.studio.activate("studio","t3")
    await verify_window("First corner keeps its T3 choice")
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
        await keyboard(KEY_SPACE,true)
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
    var browser:=which!="wechat"
    if "--again" in flags:
        check(not desk.remembered and db.project().resume=={"page":"t3","native":which},"Cold start keeps the app kind only")
        await keyboard(KEY_SPACE,true)
        await create_timer(.33).timeout
        check(desk.kind==which and desk.state=="choose" and not desk.pending,"Resume requests consent on next game launch")
        if "--close" in flags:check(not desk.choices,"Closed external window stays closed")
        return
    game.use("shore")
    await press("DeskBrowser" if browser else "DeskWeChat")
    if browser:
        await capture("app_browser_choice"+suffix)
        check(desk.kind=="browser" and button("PickChrome") and button("PickEdge") and button("PickIslandBrowser"),"Native and built-in browser choices")
        await press("Pick"+which.capitalize())
    await capture("app_chooser_"+which+suffix)
    check(game.mode=="t3" and desk.kind==which and desk.state=="choose" and desk.choices.size()==1,"Only the approved "+which+" test window appears")
    if failures:return
    check(not desk.choices[0].has("title") and desk.choices[0].app==which and not desk.pending,"Never list a native title or silently capture a new window")
    check((await signal_fixture("ping")).bounds==first.bounds,"Opening the app picker leaves the window alone")
    await press("JoinT30")
    await verify_window("Godot gets a live "+which+" client view")
    await capture("app_live_"+which+suffix)
    if failures:return
    check(desk.joined and db.project().resume=={"page":"t3","native":which},"Resume stores only an allowed launcher")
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
    await keyboard(KEY_SPACE,true)
    await verify_window("Return to the chosen "+which+" window")
    check((await signal_fixture("ping")).text==typed.text,"App kept its state")
    if "--close" in flags:
        var closed:=await signal_fixture("close")
        check(closed.closed and await until_state("closed") and not desk.live_texture,"Closing the source clears the presentation")
