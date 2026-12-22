extends "res://qa/managed_windows.gd"
## Isolated projects and real clients. Never inspect the player's windows.
var studio
var finder

func exercise():
    if "--restore-corners" not in OS.get_cmdline_user_args():
        await super.exercise()
        return
    output = OS.get_environment("PUFFIN_WORKSPACE_QA").replace("\\","/")
    if not OS.is_debug_build() or not output.is_absolute_path() or not output.get_file().begins_with("workspace.") or not FileAccess.file_exists(output.path_join("restart.fixture")):
        quit(2)
        return
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    space = desk.workspace
    studio = game.work_corners()
    finder = game.modules.quick_find
    await restore_saved()
    for slot in feeds.clients: feeds.close_app(slot)
    await pause(1.)
    await done()

func find_shortcut() -> void:
    for pressed in [true,false]:
        var key := InputEventKey.new()
        key.keycode = KEY_K
        key.physical_keycode = KEY_K
        key.pressed = pressed
        key.ctrl_pressed = true
        key.alt_pressed = true
        root.push_input(key,true)
        await process_frame
    await pause(.28)

func open_physical_browser(id: String) -> bool:
    game.open("computer",{"id":id})
    return await tap_named(game.ui,"DeskBrowser")

func run_desks():
    studio = game.work_corners()
    finder = game.modules.quick_find
    await test_guide()
    await keyboard(KEY_M)
    await pause(.4)
    await shot("corners")
    check(game.mode == "projects" and studio.selected == "studio","M opens the current project")
    if not await open_physical_browser("shore"): return
    await pause(2.)
    var web: int = desk.selected
    check(await title_has(web,"Puffin ready"), "Browser opened on a local test page")
    var owner: String = feeds.info(web).get("computer","")
    var token: String = feeds.info(web).get("token","")
    check(owner == computer_profile("shore"),"The physical computer opens its own Firefox profile")
    check(game.sound.working, "Native app uses this corner’s work music setting")
    root.focus_exited.emit()
    await process_frame
    check(feeds.active==-1 and not desk._keyboard,"The outer window losing focus releases the keyboard seat")
    root.focus_entered.emit()
    await pause(.22)
    check(feeds.active==web and desk._keyboard,"Returning to the same app restores its keyboard without an extra click")
    await hit(desk.point_for(web,Vector2(desk.screens[web].pixels)*.5))
    var shift := InputEventKey.new()
    shift.keycode=KEY_SHIFT
    shift.physical_keycode=KEY_SHIFT
    shift.pressed=true
    root.push_input(shift,true)
    await process_frame
    await keyboard(KEY_ESCAPE,false,true)
    shift.pressed=false
    root.push_input(shift,true)
    check(feeds.active==web and await title_has(web,"Puffin shifted Escape",2.), "Firefox receives Shift and both Escape edges")
    await keyboard(KEY_P)
    check(await title_has(web,"Puffin input p",2.),"Modifier is released before typing")
    root.focus_exited.emit()
    await keyboard(KEY_ESCAPE)
    root.focus_entered.emit()
    await pause(.18)
    check(feeds.active==-1,"Returning to the island while away cancels keyboard restoration")
    check(not game.sound.working,"Returning to the island restores the exploration mix")
    await keyboard(KEY_M)
    await pause(.25)
    await click(studio.project_buttons["paper"])
    await pause(.3)
    await shot("other-corner")
    if not await open_physical_browser("writing"): return
    await pause(2.)
    var second: int = desk.selected
    check(await title_has(second,"Puffin ready"),"Second Firefox opens")
    check(db.active == "paper" and feeds.info(second).get("computer") == computer_profile("writing") and feeds.info(second).token != token,"Two physical computers open independent profiles")
    await find_shortcut()
    check(game.mode == "quick_find","Quick find is reachable while a real app has focus")
    if game.mode == "quick_find":
        await shot("find-windows")
        await keyboard(KEY_ESCAPE)
        await pause(.25)
        check(feeds.active == second,"Cancel returns focus to the previous window")
        await leave_hosted_app()
        await keyboard(KEY_1,true,true)
        await pause(.4)
        check(db.active=="studio" and feeds.active==web,"The island shortcut restores another corner’s last window")
        await leave_hosted_app()
        await keyboard(KEY_2,true,true)
        await pause(.4)
        check(db.active=="paper" and feeds.active==second,"Switch directly back with the keyboard")
    if desk.is_focused(): await leave_hosted_app()
    await keyboard(KEY_M)
    await pause(.26)
    await shot("working")
    game.close_all()
    await keyboard(KEY_1,true,true)
    await pause(.4)
    check(db.active == "studio" and feeds.active == web and space.computer == computer_profile("shore"),"Numbered shortcut restores the exact desk and app")
    if desk.is_focused(): await leave_hosted_app()
    game.open("computer",{"id":"writing"})
    await pause(.3)
    check(space.computer == computer_profile("writing") and db.active == "paper","Just visiting a desk selects the right workspace")
    if not await tap_named(game.ui,"DeskTerminal"): return
    var shell := await ready_slot("terminal",computer_profile("writing"))
    if shell < 0: return
    await terminal_command("CORNERPROBE")
    await verify_directory("cornerprobe","paper")
    await leave_hosted_app()
    await keyboard(KEY_SPACE,true)
    await pause(.65)
    check(feeds.active == shell and db.active == "paper","Ctrl+Space resumes Terminal instead of opening Personal Firefox")
    if desk.is_focused(): await leave_hosted_app()
    game.open("quick_find")
    await pause(.26)
    await shot("quick-find")
    var hits: Array = finder.index.find("Firefox","All")
    check(hits.any(func(r): return r.get("token") == token),"Search returns real Firefox windows by app name")
    game.close_all()
    await test_recovery(web,second,token)
    web = space.slot_for(token)
    await test_chats()
    await test_pip_activity(web)
    await test_settings()
    await test_presets()
    await test_links_and_files(shell)
    await test_assignment()
    await test_portable()
    await prepare_restore()

func test_guide():
    var help=preload("res://ui/settings/guide.gd")
    for topic in ["Work","Browser","Web tools","Project files","Codex","PC apps"]:
        var i:int=help.CHAPTERS.map(func(c):return c.name).find(topic)
        var expected:Dictionary=help._topic(game,i)
        game.open("help",{"chapter":i})
        await pause(.25)
        var sheet:Control=game.ui.overlay.find_child("GuidePage",true,false)
        var title:Label=game.ui.overlay.find_child("GuideTitle",true,false)
        var fits:bool=sheet and title and title.text==expected.title and root.get_visible_rect().encloses(sheet.get_global_rect())
        for label in sheet.find_children("*","Label",true,false):
            if not sheet.get_global_rect().grow(2.).encloses(label.get_global_rect()) or label.get_visible_line_count()<label.get_line_count():
                fits=false
        check(fits,"Linux guide is legible and shows the right controls for "+expected.name)
        if topic=="Work" or not fits:await shot("help-"+str(i))
        game.close_all()

func client_ctrl(code: Key):
    var ctrl := InputEventKey.new()
    ctrl.keycode=KEY_CTRL
    ctrl.physical_keycode=KEY_CTRL
    ctrl.pressed=true
    root.push_input(ctrl,true)
    await process_frame
    await keyboard(code,true)
    ctrl.pressed=false
    root.push_input(ctrl,true)
    await pause(.24)

func terminal_command(command: String):
    for code in command.to_ascii_buffer(): await keyboard(code)
    await keyboard(KEY_ENTER)
    await pause(.25)

func fixture(name: String, duration := 4.) -> String:
    var path := output.path_join(name)
    var end := Time.get_ticks_msec() + int(1000. * duration)
    while Time.get_ticks_msec() < end and not FileAccess.file_exists(path):
        await pause(.1)
    return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""

func verify_directory(program: String, key: String):
    var data = await fixture(program+".json")
    var target: String = db.projects[key].path
    if preload("res://desktop/platform.gd").hosted(): target = db.native._linux(target)
    if not data:
        await shot("missing-"+program)
        check(false,program+" wrote no working-directory evidence")
        return
    var evidence = JSON.parse_string(data)
    check(evidence is Dictionary and evidence.cwd == target and evidence.project == target and evidence.pwd == target and evidence.args == 0, program+" runs in the selected project with no task arguments")

func seek(terms: String, section := "All") -> Dictionary:
    if game.mode!="quick_find": await find_shortcut()
    if game.mode!="quick_find": return {}
    finder.query.text=terms
    finder.choose(section)
    await pause(.18)
    return finder.results[0] if finder.results else {}

func from_dock(owner: String):
    if not space.showing and not await tap_named(space,"Workspace%d" % space.pages.current()): return
    if not await tap_named(space,"Workspace%d" % space.pages.current()): return
    for btn in space.dock.menu.find_children("*","Button",true,false):
        if btn.get_meta("computer","?") == owner:
            await click(btn)
            await pause(.45)
            return
    check(false,"Dock switch to "+owner)

func test_recovery(web: int,second: int,token: String) -> void:
    await from_dock(computer_profile("shore"))
    check(feeds.active==web and space.computer==computer_profile("shore") and db.active=="studio","Dock switches the active project with the keyboard seat")
    var target:=await seek("field notes firefox","Windows")
    if target:await keyboard(KEY_ENTER,true)
    if game.stage.flight.active:await game.stage.flight.finished
    await wait_for_walk()
    await pause(.52)
    check(game.mode=="" and not desk.is_focused() and db.active=="paper" and space.computer==computer_profile("writing") and db.area==db.objects.writing.area,"Ctrl+Enter visits the selected computer and sets the correct project")
    var home:=await seek("seaside firefox","Windows")
    if home:await keyboard(KEY_ENTER,true)
    if game.stage.flight.active:await game.stage.flight.finished
    await wait_for_walk()
    await pause(.52)
    check(space.computer==computer_profile("shore") and db.active=="studio" and db.area==db.objects.shore.area,"Visit the first desk again without opening its app")
    desk.focus_screen(web)
    await pause(.32)
    await leave_hosted_app()
    await keyboard(KEY_V)
    check(desk.screens[web].visible and not desk.screens[second].visible,"Headset shows this computer only")
    desk.arrange()
    await pause(.33)
    var screen=desk.screens[web]
    var center:Vector2=root.get_camera_3d().unproject_position(screen.global_position)
    var before:Transform3D=screen.global_transform
    await drag(center,center+Vector2(56.,29.))
    var expected:Transform3D=screen.global_transform
    check(not expected.is_equal_approx(before),"Place a real Firefox surface after changing rooms")
    await keyboard(KEY_V)
    await keyboard(KEY_J,true)
    check(game.mode=="codex" and game.modules.prompt.key=="studio","Ctrl+J after switching targets the right Pip chat")
    game.close_all()
    await keyboard(KEY_L,true)
    await pause(.5)
    var shared: int = desk.selected
    check(shared!=web and feeds.info(shared).get("computer","missing")=="","The island browser shortcut uses the shared profile")
    if shared!=web: await close_slot(shared)
    await from_dock(computer_profile("shore"))
    if not await window_action(web,"MinimizeApp"): return
    await pause(.4)
    await from_dock(computer_profile("writing"))
    var result := await seek("seaside firefox minimized","Windows")
    check(result.get("token")==token and result.get("action")=="Restore","Find a minimized browser by corner and type from a different computer")
    if not result: return
    await shot("minimized")
    await keyboard(KEY_ENTER)
    await pause(.45)
    check(feeds.active==web and db.active=="studio" and not space.hidden(web),"Enter restores that exact live browser")
    space.set_tiled(false)
    await snap_right(web)
    await keyboard(KEY_F8,false,false,true)
    if not await tap_named(desk.controls.root,"RemoveScreen"):return
    check(desk.mode==desk.Mode.PICK and space.computer==computer_profile("shore") and space.slot_for(token)==-1,"Detach stays on the original computer")
    if desk.mode==desk.Mode.PICK:
        var picker = desk.controls
        picker.search.text="browser detached"
        picker.search.text_changed.emit(picker.search.text)
        await pause(.22)
        check(picker._filtered().size()==1 and picker._filtered()[0].token==token,"F8 finds detached windows by app alias and state")
        await shot("detached")
        await keyboard(KEY_ESCAPE)
    await from_dock(computer_profile("writing"))
    await from_dock(computer_profile("shore"))
    check(feeds.active==space.slot_for(token) and feeds.active>=0,"Dock lists and restores a computer with only detached windows")
    if feeds.active>=0:
        check(desk.screens[feeds.active].global_transform.is_equal_approx(expected),"Detached browser brings back its own VR placement on another screen")
        check(on_right(feeds.active),"Detached browser restores the same snap on another screen")
    await keyboard(KEY_F8,false,false,true)
    if not await tap_named(desk.controls.root,"OtherProfile"): return
    check(space.computer=="" and desk.controls.available.is_empty(),"Personal is explicit and has no corner windows")
    if not await tap_named(desk.controls.root,"OtherProfile"):return
    check(space.computer==computer_profile("shore"),"Back to corner restores the correct desk")
    await keyboard(KEY_ESCAPE)

func on_right(id:int)->bool:
    var frame:Rect2=space.views[id].bounds
    return absf(frame.end.x-space.room().end.x)<2. and absf(frame.size.x*2.+space.GAP-space.room().size.x)<2.

func snap_right(id:int):
    var view=space.views[id]
    var extent:=root.get_visible_rect().size
    await pause(.36)
    await drag(view.bounds.get_center()/view.density,Vector2(extent.x-1.,extent.y*.5),true)
    await pause(.52)
    check(on_right(id),"Super-drag a floating window to the right to snap it")

func test_chats() -> void:
    game.open_project("studio","codex")
    game.modules.prompt.field.text="Review the tide chart\nA private second line"
    await keyboard(KEY_ESCAPE)
    var first: String = db.project().chat
    game.open_project("paper","codex")
    game.modules.prompt.field.text="Review the tide chart\nA different body"
    await find_shortcut()
    var result := await seek("tide chart seaside","Chats")
    check(result.get("chat")==first and result.get("key")=="studio","Same-named draft chats are disambiguated by corner")
    if not result:return
    check(not finder.index.find("private second line","All"),"Global search does not index message bodies")
    await shot("chat-search")
    await keyboard(KEY_ENTER)
    await pause(.3)
    check(game.mode=="codex" and db.active=="studio" and game.modules.prompt.field.text.ends_with("second line") and not game.service.turns,"Chat result restores the selected draft without starting a turn")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_2,true,true)
    await pause(.3)
    check(game.mode=="codex" and db.active=="paper" and game.modules.prompt.field.text.ends_with("different body"),"Resume in another corner restores its own draft")
    game.close_all()
    await keyboard(KEY_TAB)
    await pause(.38)
    await shot("corner-phone")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_L,true)
    await pause(.4)
    check(space.computer==space.sessions.portable("paper") and feeds.info(desk.selected).get("computer","missing")=="","Browser shortcut opens the shared window in the active corner")
    if feeds.info(desk.selected).get("computer","missing")=="": await close_slot(desk.selected)
    await keyboard(KEY_ESCAPE)

func _worker_report(key:String, effort:String) -> void:
    var raw:=await fixture(key+"-worker.json")
    var log_entry=JSON.parse_string(raw)
    var path:String=db.projects[key].path
    if preload("res://desktop/platform.gd").hosted():path=db.native._linux(path)
    if not log_entry is Dictionary:
        check(false,"No offline queue report for "+key)
        return
    check(log_entry.cwd==path and log_entry.requested==path and log_entry.sandbox=="read-only","Worker process and requested project match in "+key)
    check(log_entry.model=="test-"+key and log_entry.effort==effort and log_entry.method=="thread/start","Model and effort follow "+key)

func _release_worker(key:String) -> void:
    var file=FileAccess.open(output.path_join(key+".release"),FileAccess.WRITE)
    file.close()
    var limit:=Time.get_ticks_msec()+4000
    while Time.get_ticks_msec()<limit and game.service.turns.has(key):await pause(.08)
    var log_entry:Dictionary=db.tasks.get(key,[{}]).back()
    check(log_entry.get("response")=="Reviewed "+key and log_entry.get("thread")=="local-"+key,"The offline response lands in "+key+" only")

# The test launcher installs a deterministic stdio peer in a private PATH.
# Run the normal composer, Rust queue, separate worker processes and badges.
func test_pip_activity(web: int) -> void:
    if not FileAccess.file_exists(output.path_join("bin/codex")) or not DirAccess.dir_exists_absolute(output.path_join("qa-codex")):
        check(false,"Missing offline worker harness")
        return
    var jobs=game.service
    var original:Dictionary={}
    for k in ["paper","studio"]:
        var corner:Dictionary=db.projects[k]
        original[k]={"chat":corner.chat,"model":corner.get("model",""),"effort":corner.get("effort","")}
        corner.model="test-"+k
        corner.effort="medium" if k=="studio" else "high"
    var id:String=jobs.chats.create("paper","Review beach map")
    game.open_project("paper","codex",{"chat":id})
    game.modules.prompt.field.text="Review beach map"
    await keyboard(KEY_ENTER,true)
    await _worker_report("paper","high")
    check("already working" in jobs.agent("Duplicate",false),"Reject a second concurrent turn in the same corner")
    var other:String=jobs.chats.create("studio","Check tide table")
    game.open_project("studio","codex",{"chat":other})
    var own:String=db.projects.studio.path
    db.projects.studio.path=db.projects.paper.path
    var conflict:String=jobs.agent("Overlap fixture",true)
    db.projects.studio.path=own
    check("overlap" in conflict and not jobs.turns.has("studio"),"Overlapping project edits are blocked at the Rust worker queue")
    game.modules.prompt.field.text="Check tide table"
    await keyboard(KEY_ENTER,true)
    await _worker_report("studio","medium")
    check(jobs.turns.size()==2 and jobs.turn_id("paper")!=jobs.turn_id("studio"),"Two projects have independent running workers")
    desk.focus_screen(web)
    await pause(.25)
    var badge=space.find_child("PipActivity",true,false)
    check(badge and badge.is_visible_in_tree() and "2 running" in badge.tooltip_text,"Two background tasks are visible in the app dock")
    var working:=await seek("beach map","Chats")
    check(working.get("chat")==id and working.get("tag")=="Working","Working filters resolve the exact Pip thread in another project")
    await _release_worker("paper")
    await pause(.65)
    check(game.mode=="quick_find" and finder.query.text=="beach map" and finder.results and finder.results[finder.selected].get("chat")==id and finder.results[finder.selected].tag=="New reply","Quick find updates the working chat in place while preserving selection and search")
    await keyboard(KEY_ESCAPE)
    await pause(.35)
    badge=space.find_child("PipActivity",true,false)
    check(feeds.active==web and badge and "1 new" in badge.tooltip_text and "1 running" in badge.tooltip_text,"A reply changes the dock badge without stealing focus")
    await shot("pip-notice")
    if not await tap_named(space,"PipActivity"):return
    check(game.mode=="codex_tasks","The dock goes to Pip tasks")
    await shot("pip-tasks")
    await keyboard(KEY_ESCAPE)
    await pause(.34)
    check(feeds.active==web,"Dismiss the task list to resume the exact app")
    var reply:=await seek("beach map","Chats")
    check(reply.get("chat")==id and reply.get("tag")=="New reply","The completed chat is marked unread")
    check(finder.index.find("unread","Chats").any(func(r):return r.get("chat")==id),"The word unread finds a new reply")
    if reply:await keyboard(KEY_ENTER)
    await pause(.4)
    check(game.mode=="codex" and db.active=="paper" and db.project().chat==id and jobs.update_count()==0,"Open the reply to acknowledge it without losing other chats")
    await _release_worker("studio")
    check(db.active=="paper" and jobs.has_update("studio",other) and db.tasks.paper.back().chat==id,"The second response keeps its own unread thread")
    # Leave the studio reply unread across the real process restart.
    game.close_all()
    for k in original:
        jobs.chats.select(k,original[k].chat)
        db.projects[k].model=original[k].model
        db.projects[k].effort=original[k].effort
    db.persist("projects",db.projects)

func test_settings() -> void:
    # The selected card can differ from the active project. Settings must
    # never wake a project or send a task just because we inspected it.
    game.open_project("paper","projects",{"view":"studio"})
    var previous:Dictionary=db.projects.studio.duplicate(true)
    var elsewhere:Dictionary=db.projects.paper.duplicate(true)
    var owner:String=space.computer
    var windows:int=space.all_windows().size()
    if not await tap_named(game.ui,"CornerSettings"):return
    var card:Control=game.ui.overlay.find_child("WorkspaceSettings",true,false)
    check(game.mode=="corner_settings" and card and root.get_visible_rect().encloses(card.get_global_rect()) and db.active=="paper" and space.computer==owner,"Inspect another corner's settings without switching to it")
    await shot("options")
    if not await tap_named(game.ui,"SettingsPreset"):return
    if not await tap_named(game.ui,"PresetDevelop"):return
    if not await tap_named(game.ui,"SaveSet"):return
    check(game.mode=="corner_settings" and db.projects.studio.app_set.apps==["t3","terminal"] and not db.projects.paper.has("app_set"),"Settings update only the inspected corner's app set")
    if not await tap_named(game.ui,"SettingsKeys"):return
    var keypad=game.modules.keypad
    check(game.mode=="keypad" and keypad.editing and keypad.corner=="studio","Customize desk keys for a different corner")
    if game.mode!="keypad":return
    check(keypad.controls.cancel.text=="Back to settings" and not keypad.controls.cancel.expand_icon and keypad.controls.cancel.icon_alignment!=HORIZONTAL_ALIGNMENT_CENTER,"Keypad back arrow and Settings label have separate space")
    await shot("keys-options")
    await click(keypad.controls.cancel)
    await pause(.3)
    check(game.mode=="corner_settings" and db.active=="paper","Cancelling keyboard settings returns without changing corners")
    if not await tap_named(game.ui,"SettingsKeys"):return
    keypad.keys[0].label="Studio key"
    keypad.changed()
    keypad.save()
    check(game.mode=="corner_settings" and db.prefs("projects").studio.desk_keys[0].label=="Studio key","Save desk keys and return to the same settings")
    if not await tap_named(game.ui,"SettingsModel"):return
    var history=game.modules.prompt.history
    var until:=Time.get_ticks_msec()+6000
    while history.waiting and Time.get_ticks_msec()<until:await pause(.1)
    check(history._model_folder==db.projects.studio.path and history.model_cards.has("test-studio"),"Settings load the model catalogue for the inspected corner")
    if not history.model_cards.has("test-studio"):return
    await click(history.model_cards["test-studio"])
    await pause(.2)
    if not await tap_named(game.ui,"EffortHigh"):return
    await click(history.choice)
    await pause(.3)
    var saved:Dictionary=db.prefs("projects")
    check(game.mode=="corner_settings" and saved.studio.model=="test-studio" and saved.studio.effort=="high" and db.active=="paper" and space.computer==owner,"Save a model and effort without changing focus")
    check(db.projects.paper==elsewhere and not game.service.turns and space.all_windows().size()==windows,"Settings leave the active project, workers and all client sessions intact")
    game.close_all()
    db.projects.studio=previous
    db.persist("projects",db.projects)

func test_presets() -> void:
    game.open_project("studio","projects",{"view":"studio"})
    await pause(.3)
    if not await tap_named(game.ui,"CornerDesks"):return
    await shot("desk-chooser")
    var other: Control
    for btn in game.ui.overlay.find_children("*","Button",true,false):
        if btn.get_meta("owner","")==computer_profile("cove"):other=btn
    if other:
        await click(other)
        await pause(.32)
    check(space.computer==computer_profile("cove") and db.active=="studio","Choosing another desk in M keeps the corner")
    var count:int=space.all_windows().size()
    game.close_all()
    check(game.modules.keypad.trigger(1,"shore_pad"),"The physical keyboard launches its assigned browser shortcut")
    await pause(.45)
    var launched: Dictionary = feeds.info(desk.selected)
    check(space.computer==computer_profile("shore") and launched.get("kind")=="firefox" and launched.get("computer")==computer_profile("shore") and space.all_windows().size()==count,
        "A keypad belongs to its physical desk, even when another desk is selected in the same project")
    if space.all_windows().size()>count:await close_slot(desk.selected)
    if desk.is_focused():await leave_hosted_app()
    game.open("computer",{"id":"shore"})
    game.close_all()
    await keyboard(KEY_M)
    await pause(.23)
    if not await tap_named(game.ui,"CornerPreset"):return
    if not await tap_named(game.ui,"PresetResearch"):return
    await shot("preset")
    var before: int = space.all_windows().size()
    if not await tap_named(game.ui,"SaveSet"):return
    check(db.prefs("projects").studio.get("app_set",{}).get("apps")==["firefox","editor"] and not db.projects.paper.has("app_set") and space.all_windows().size()==before,"Research saves only for this project and starts nothing")
    await shot("saved-set")
    game.open("computer",{"id":"shore"})
    if not await tap_named(game.ui,"DeskOpenSet"):return
    var edit:=await ready_slot("editor",computer_profile("shore"))
    if edit<0:return
    await pause(.6)
    var browsers:Array=space.windows_at(computer_profile("shore")).filter(func(i):return i.kind=="firefox")
    var slot:int=space.slot_for(browsers[0].token) if browsers else -1
    check(browsers.size()==1 and space.all_windows().size()==before+1,"Opening Research reuses Firefox and starts Mousepad once")
    check(space.tiled and slot>=0 and space.views[slot].visible and not space.views[slot].bounds.intersects(space.views[edit].bounds),"Saved preset tiles live windows without overlap")
    check(not db.settings.window_layouts.get(computer_profile("writing"),{}).get("tiled",false),"Layout stays on the selected desk")
    await shot("research")
    var first_page: int = space.pages.current()
    space.pages.go(6,true,false)
    check(space.pages.number(edit)==6 and not space.views[edit].visible and feeds.active==slot,"A workspace move separates the pair without replacing either profile")
    await leave_hosted_app()
    game.open("computer",{"id":"shore"})
    if not await tap_named(game.ui,"DeskOpenSet"): return
    await pause(.5)
    check(space.all_windows().size()==before+1 and feeds.active==edit,"Opening the same set twice reuses both clients")
    check(space.pages.current()==first_page and space.pages.number(edit)==first_page and space.views[slot].visible and space.views[edit].visible,"Open set reunites its existing windows on the selected workspace")
    check(space.layout_name=="dwindle" and db.prefs("projects").studio.app_set.layout=="dwindle","Research saves and applies the Dwindle layout")
    if desk.is_focused():await leave_hosted_app()
    game.open("computer",{"id":"shore"})
    await pause(.3)
    if not await tap_named(game.ui,"DeskOpenSet"):return
    await pause(.25)
    check(feeds.active==edit and space.all_windows().size()==before+1,"The physical computer opens this corner’s existing set")
    await leave_hosted_app()
    var key_layout=preload("res://features/keypad/layout.gd")
    var keys:Array=key_layout.bank(db.project())
    keys[0]=key_layout.fresh("app_set")
    db.project().desk_keys=keys
    check(game.modules.keypad.trigger(0,"shore_pad"),"Assign this app set to a desk key")
    await pause(.35)
    check(feeds.active==edit and space.all_windows().size()==before+1,"The app set shortcut reuses the same Firefox and Mousepad")
    db.project().erase("desk_keys")
    if desk.is_focused():await leave_hosted_app()
    await keyboard(KEY_M)
    await pause(.25)
    if not await tap_named(game.ui,"CornerWindows"):return
    check(finder.results.size()==2 and finder.results.all(func(item):return item.get("key")=="studio"),"Corner windows button filters the list to this project")
    check("Island" not in finder.filters and "Tools" not in finder.filters,"Corner filter limits results to the selected scope")
    if not await tap_named(game.ui,"EveryCorner"): return
    check("Tools" in finder.filters,"Search everywhere restores the app launchers")
    check(finder.index.find("Field notes","Files").any(func(row):return row.get("type")=="folder" and row.get("key")=="paper"),"Files leads to the real project folder without scanning it")
    check(finder.results.size()>=4 and finder.results.any(func(item):return item.get("key")=="paper"),"All corners widens the same search")
    game.close_all()

func test_links_and_files(shell: int) -> void:
    desk.focus_screen(shell)
    await pause(.5)
    await terminal_command("CORNERWEB")
    var port:=await fixture("cornerweb.port")
    check(port.is_valid_int(),"Start short-lived loopback page in the private Linux terminal")
    if port.is_valid_int():
        var old_count:int=space.all_windows().size()
        var card:=preload("res://features/board/cards.gd").source_web(db,"http://127.0.0.1:"+port+"/puffin-test","Harbor report","")
        check(game.modules.board._add("studio",card),"Pin a web reference on the project board")
        finder.index.rebuild(game)
        var pinned:Array=finder.index.find("Harbor report","Web")
        check(pinned.size()==1 and pinned[0].get("card")==card.uid,"Find a named web link without opening the page")
        game.open("board",{"id":"wall_notes"})
        await pause(.3)
        check(game.modules.board.project=="studio" and db.active=="paper","Visit the physical board of a different corner")
        game.modules.board._open_card(card.uid)
        await pause(.5)
        var link:int=desk.selected
        check(space.all_windows().size()==old_count+1 and await title_has(link,"Corner link verified") and feeds.info(link).computer=="" and db.active=="studio","A board link opens in the shared browser even when the corner has a computer")
        if link!=shell: await close_slot(link)
        if desk.is_focused():await leave_hosted_app()
        var address:="http://127.0.0.1:"+port
        var key:={"action":"web","addresses":address+"/blue\n"+address+"/green","paired":true}
        check(game.modules.keypad.actions.run("studio",key,"shore"),"Web set accepts two addresses and a split layout on Linux")
        var first:=await fixture("blue.visit",7.)
        var last:=await fixture("green.visit",2.)
        await pause(.4)
        var sites: int = desk.selected
        check(first=="ok" and last=="ok" and feeds.info(sites).get("kind")=="firefox" and feeds.info(sites).has("opener") and space.all_windows().size()==old_count+1,"One new Firefox window uses the desk’s profile and loads both shortcut tabs")
        check(space.tiled and space.ids(computer_profile("shore"),false).any(func(i):return feeds.info(i).kind=="editor" and space.views[i].visible),"Split desk pairs the browser with Mousepad")
        if feeds.info(sites).get("kind")=="firefox" and feeds.info(sites).has("opener"):
            var tab:=await title_has(sites,"report",5.)
            await pause(.6)
            var was_blue:bool="Blue report" in feeds.info(sites).get("title","")
            await client_ctrl(KEY_TAB)
            check(tab and await title_has(sites,"Green report" if was_blue else "Blue report",2.),"Switch between the two pages with Firefox’s Ctrl+Tab")
            await client_ctrl(KEY_W)
            check(await title_has(sites,"Blue report" if was_blue else "Green report",2.),"Close just one real tab and keep the other")
            await close_slot(sites)
    if desk.is_focused():await leave_hosted_app()
    var source=FileAccess.open(db.projects.paper.path.path_join("coast notes.txt"),FileAccess.WRITE)
    check(source!=null,"Create a text file in the private project's folder")
    if source:
        source.store_string("Desk-local coast notes")
        source.close()
        game.open_project("paper","projects",{"view":"paper"})
        await pause(.3)
        if not await tap_named(game.ui,"CornerFiles"):return
        var drawer=game.modules.drawer
        var limit=Time.get_ticks_msec()+5000
        while Time.get_ticks_msec()<limit and (drawer.loading or not drawer.records):await pause(.1)
        check(game.mode=="drawer" and drawer.corner=="paper" and drawer.project==db.projects.paper.path and drawer.records.any(func(e): return e.get("relative")=="coast notes.txt"),"Project files lists the right Linux folder")
        if not drawer.cards.has("coast notes.txt"):return
        await pause(.3)
        await click(drawer.cards["coast notes.txt"])
        await pause(.25)
        await shot("files")
        if not await tap_named(game.ui,"EditOriginal"):return
        var file_slot:=await ready_slot("editor",space.sessions.portable("paper"))
        if file_slot>=0:
            await shot("opened-file")
            check(await title_has(file_slot,"coast notes.txt",3.),"Project file opens with a searchable title in a real Mousepad client")
            await keyboard(KEY_END)
            await keyboard(KEY_X)
            await client_ctrl(KEY_S)
            await pause(.6)
            var saved:String=FileAccess.get_file_as_string(db.projects.paper.path.path_join("coast notes.txt"))
            check(saved.strip_edges()=="Desk-local coast notesx","Mousepad edits save into the original project folder")
            await close_slot(file_slot)
        if desk.is_focused():await leave_hosted_app()
    for role in ["codex","opencode"]:
        var name:String="DeskCodex" if role=="codex" else "DeskOpenCode"
        game.open_project("paper","projects",{"view":"paper"})
        await pause(.25)
        if not await tap_named(game.ui,name):return
        var agent := await ready_slot(role,space.sessions.portable("paper"))
        if agent<0:return
        await verify_directory(role,"paper")
        var result:=await seek("field notes "+role,"Chats")
        check(result.get("token")==feeds.info(agent).token,"Find "+role+" despite generic terminal title")
        await keyboard(KEY_ESCAPE)
        await pause(.38)
        await close_slot(agent)
        if desk.is_focused():await leave_hosted_app()
    var before:int=space.all_windows().size()
    var path:String=db.projects.paper.path
    db.projects.paper.path=path.path_join("missing-directory")
    var sent:bool=space.launch("terminal",computer_profile("writing"),true)
    check(not sent and space.all_windows().size()==before,"Missing project folder cannot start a worker elsewhere")
    db.projects.paper.path=path
    if desk.is_focused():await leave_hosted_app()
    game.close_all()

func close_slot(slot: int):
    if not feeds.info(slot):return
    var token:String=feeds.info(slot).token
    space.close_app(slot)
    var until:=Time.get_ticks_msec()+4200
    while Time.get_ticks_msec()<until:
        if not space.find_window(token):break
        await pause(.12)
    await pause(.35)
    if space.find_window(token):await shot("blocked-close-"+str(slot))
    check(not space.find_window(token),"QA client exits normally")

func test_assignment() -> void:
    game.open_project("studio")
    var owner := computer_profile("shore")
    var existing:Array=space.windows_at(owner)
    var old:Array=existing.filter(func(w):return w.kind=="firefox")
    if not old:check(false,"A Firefox is available for reassignment");return
    var token:String=old[0].token
    game.open("projects",{"view":"paper","bind":"shore"})
    await pause(.3)
    await click(studio.bind_btn)
    await pause(.34)
    check(space.computer==owner and db.active=="paper" and space.windows_at(owner).size()==existing.size(),
        "Reassigning a computer keeps its open windows and profile")
    if not await open_physical_browser("shore"):return
    var slot := space.slot_for(token)
    check(slot >= 0 and db.active=="paper" and feeds.info(desk.selected).get("computer")==owner
        and space.windows_at(owner).any(func(window): return window.token == token),
        "The reassigned desk resumes its existing browser under the new corner")
    if desk.is_focused():await leave_hosted_app()
    game.open("projects",{"view":"studio","bind":"shore"})
    await pause(.3)
    await click(studio.bind_btn)
    await pause(.35)
    check(space.computer==owner and db.objects.shore.project=="studio" and space.windows_at(owner).size()==existing.size(),"Reassigning back keeps the same computer profile")
    game.close_all()

func test_portable() -> void:
    await keyboard(KEY_M)
    await pause(.28)
    await click(studio.add_btn)
    await pause(.3)
    check(game.mode=="corner_form" and not is_instance_valid(studio.site_options),"Linux corner form explains real scope without Windows sign-in options")
    if game.mode!="corner_form":return
    studio.name_box.text="Ocean research"
    studio._set_path(db.projects.paper.path)
    check("also uses this folder" in studio.folder_hint.text and "Field Notes" in studio.folder_hint.text,"Warn when two corners would edit the very same files")
    studio._set_path(db.projects.paper.path.path_join("nested"))
    check("overlapping" in studio.folder_hint.text,"Identify a subdirectory inside an existing project")
    studio._set_path(db.projects.paper.path+"-other")
    check("overlapping" not in studio.folder_hint.text,"No false warning for sibling projects with similar names")
    check(studio._folder_key("/home/Bay")!=studio._folder_key("/home/bay"),"Linux folder identity respects case")
    studio._set_path("")
    await shot("new-corner")
    await click(studio.save_btn)
    await pause(.4)
    var key:String=db.active
    check(db.project().name=="Ocean research" and DirAccess.dir_exists_absolute(db.project().path) and not studio._bound(key),"A new corner can work without a physical desk")
    var portable:String=space.computer
    if not await tap_named(game.ui,"DeskBrowser"):return
    var browser:=await ready_slot("firefox","")
    if browser<0:return
    check(portable!="" and space.sessions.corner(portable)==key and space.windows_at(portable).size()==1,"Portable Firefox shares the Personal window")
    await leave_hosted_app()
    await keyboard(KEY_M)
    await pause(.3)
    await click(studio.put_btn)
    await pause(.4)
    check(key in studio.corners.away and db.active!=key and space.windows_at(portable).size()==1,"Putting away a corner leaves its app alive")
    game.close_all()
    studio.resume(key)
    await pause(.4)
    check(db.active==key and key not in studio.corners.away and feeds.active==browser,"Resuming a sleeping corner brings back the right corner and shared browser")
    if desk.is_focused():await leave_hosted_app()
    game.close_all()
    await keyboard(KEY_M)
    await pause(.35)
    for button in ["CornerPreset","SetEditor","SetCalculator","PresetFloating","SaveSet"]:
        if not await tap_named(game.ui,button):return
    var opener=game.ui.find_child("OpenSet",true,false)
    if not opener:
        check(false,"Custom app set has an Open set button")
        return
    opener.pressed.emit()
    game.open("quick_find")
    var limit:=Time.get_ticks_msec()+16000
    while Time.get_ticks_msec()<limit and space.sessions.recent(portable).size()<2:await pause(.12)
    var history:Array=space.sessions.recent(portable).map(func(i):return i.kind)
    check("editor" in history and "calculator" in history and not space.tiled,"Two new clients launched together reach Recents even after switching away")
    check(db.project().resume.kind=="firefox" and game.mode=="quick_find","Background launches leave Resume and Quick find alone")
    game.close_all()

func prepare_restore():
    game.open_project("studio")
    var existing:Array=space.windows_at(computer_profile("shore")).filter(func(w):return w.kind=="firefox")
    if not existing:
        check(false,"Need a browser before restart")
        return
    space.attach(existing[0].token)
    await pause(.4)
    game.open("launcher")
    await process_frame
    await type_query("firefox")
    await keyboard(KEY_ENTER,false,true)
    var second:=await ready_slot("firefox",computer_profile("shore"))
    if second<0:return
    check(feeds.info(second).instance==1 and db.prefs("projects").studio.resume.instance==1,"Second profile remembered by number before quit")
    var needle:=await seek("seaside firefox 2","Windows")
    check(needle.get("token")==feeds.info(second).token and finder.results.size()==1,"Instance number and project find only the exact browser")
    await seek("seaside firefox","Windows")
    var index:int=finder.results.map(func(r):return r.get("token","")).find(feeds.info(second).token)
    if index<0:check(false,"Second Firefox missing");return
    finder._select(0 if index else 1)
    if not await tap_named(game.ui,"NameHit"+str(index)):return
    check(game.mode=="window_name" and game.args.instance==1,"Name a different window by clicking its pencil directly")
    if game.mode!="window_name":return
    finder.alias_box.text="Harbor dashboard"
    await shot("window-name")
    if not await tap_named(game.ui,"SaveWindowName"):return
    var named:=await seek("Harbor dashboard","Windows")
    check(named.get("token")==feeds.info(second).token and finder.results.size()==1,"User label finds just that Firefox profile")
    await shot("label-search")
    await keyboard(KEY_ESCAPE)
    await pause(.42)
    check(feeds.active==second,"Cancel after naming restores the correct window")
    await keyboard(KEY_F8,false,false,true)
    await pause(.35)
    desk.controls.search.text="harbor dashboard"
    desk.controls.search.text_changed.emit(desk.controls.search.text)
    await pause(.22)
    var matches:Array=desk.controls._filtered()
    check(matches.size()==1 and matches[0].token==feeds.info(second).token,"F8 can also find the profile by name")
    await shot("label-picker")
    await keyboard(KEY_ESCAPE)
    desk.focus_screen(second)
    await pause(.36)
    await test_many_windows(second)
    space.set_tiled(false)
    await snap_right(second)
    space.set_tiled(true)
    await leave_hosted_app()
    await pause(.4)
    # Quit from the island, as a user would. The test harness closes clients
    # directly to prevent their UI transitions changing the saved selection.
    await keyboard(KEY_ESCAPE)
    var file=FileAccess.open(output.path_join("restart.fixture"),FileAccess.WRITE)
    file.store_string("validated")
    file.close()

func test_many_windows(second: int):
    var starting:int=space.all_windows().size()
    var extras: Array[int]=[]
    for index in range(starting,10):
        if not space.launch("calculator",computer_profile("shore"),true):break
        var slot:=await ready_slot("calculator",computer_profile("shore"))
        if slot<0:break
        extras.append(slot)
    var full:Array=space.all_windows()
    check(full.size()==10,"Open ten clients across three projects")
    var item:=await seek("Harbor dashboard","Windows")
    check(item.get("token")==feeds.info(second).token,"Find a specific labeled profile among ten clients")
    await seek("","Windows")
    check(finder.results.filter(func(w):return w.has("token")).size()==10,"All ten running windows appear in Quick find")
    check(finder.index.find("running apps","Windows").size()==10 and finder.index.find("browsers","Web").any(func(w):return w.get("token")==feeds.info(second).token),"Plural words in the search hint locate running apps and browsers")
    check(finder.count.text=="10 running  ·  %d recent"%(finder.results.size()-10),"Find distinguishes recent profile history from running clients")
    check(space.title(computer_profile("shore")).begins_with("Desk ") and finder.results.all(func(w):return "Mozilla Firefox" not in w.title and "galculator" not in w.title and "xfce4-terminal" not in w.title),"Separate desk numbers from profile numbers and omit redundant executable names")
    await shot("ten-windows")
    await seek("Harbor dashboard","Windows")
    await keyboard(KEY_ENTER)
    await pause(.42)
    check(feeds.active==second and space.all_windows().size()==10,"Restore that profile without allocating an eleventh slot")
    var original: Array = full.map(func(w): return w.token)
    db.projects.paper.app_set={"apps":["calculator","editor","terminal"],"layout":"niri"}
    var opened: Array = studio.workspaces.open_set("paper")
    db.projects.paper.erase("app_set")
    var after: Array = space.all_windows().map(func(w): return w.token)
    check(opened==["calculator","editor","terminal"] and db.active=="paper" and space.layout_name=="niri"
        and after.size()>10 and original.all(func(token): return token in after),
        "Open an app set past ten windows and keep every existing client")
    for token in after:
        if token not in original: await close_slot(space.slot_for(token))
    for extra in extras:await close_slot(extra)
    if extras:
        if space.launch("calculator",computer_profile("shore"),true):
            var early:int=desk.selected
            var token:String=feeds.info(early).token
            space.close_app(early)
            var limit:=Time.get_ticks_msec()+4500
            while Time.get_ticks_msec()<limit and space.find_window(token):await pause(.1)
            check(not space.find_window(token),"Closing a new app before its first frame still delivers the normal close request")
        else:check(false,"Freed client slot can be reused")
    desk.focus_screen(second)
    await pause(.44)

func restore_saved():
    check(db.active=="studio" and space.computer==computer_profile("shore") and not space.all_windows(),"Cold restart restores the right desk without silently starting processes")
    check(db.projects.studio.get("app_set",{}).get("apps")==["firefox","editor"] and space.tiled,"Preset and saved layout survive a process restart")
    check(db.projects.studio.chats[db.projects.studio.chat].draft.ends_with("second line"),"Project draft survives a process restart")
    var update:=await seek("Check tide table","Chats")
    check(game.service.update_count()==1 and update.get("key")=="studio" and update.get("tag")=="New reply","Restart keeps the one unread response and leaves the acknowledged response read")
    var prior:=await seek("Ocean research","Windows")
    check(prior and finder.results.size()==2 and finder.results.all(func(r):return r.tag=="Recent"),"Restart restores the portable corner’s editor and calculator entries")
    var old:=await seek("Seaside Firefox 2","Windows")
    check("Harbor dashboard" in old.get("title",""),"A custom window name survives relaunch")
    check(old.get("tag")=="Recent" and old.get("action")=="Reopen" and not old.has("token"),"Quick find distinguishes recent profiles from live windows")
    await shot("recent")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_SPACE,true)
    var restored:=await ready_slot("firefox",computer_profile("shore"))
    if restored<0:return
    check(feeds.info(restored).instance==1 and space.all_windows().size()==1 and await title_has(restored,"Puffin ready"),"Ctrl+Space reopens the same numbered Firefox profile after restarting")
    space.set_tiled(false)
    await pause(.4)
    check(on_right(restored),"A numbered Firefox profile keeps its snap after a full process restart")
    await close_slot(restored)
    if desk.is_focused():await leave_hosted_app()
    if space.launch("calculator",computer_profile("writing"),true,restored):
        var other:=await ready_slot("calculator",computer_profile("writing"))
        if other>=0:
            check(other==restored and not space._snaps.has(other) and desk.screens[other].global_transform.is_equal_approx(desk._default_pose(other)),"A reused screen starts fresh on a different desk")
            await close_slot(other)
        space.select_computer(computer_profile("shore"))
    else:check(false,"Can reuse the free screen")
    if desk.is_focused():await leave_hosted_app()
    if not await open_physical_browser("shore"):return
    var direct:=await ready_slot("firefox",computer_profile("shore"))
    if direct<0:return
    check(feeds.info(direct).instance==1 and space.sessions.recent(computer_profile("shore")).filter(func(i):return i.kind=="firefox").size()==2,"A normal browser launch reopens the latest profile and avoids duplicate history")
    var result:=await seek("field notes tide chart","Chats")
    if result:await keyboard(KEY_ENTER)
    await pause(.3)
    check(game.mode=="codex" and db.active=="paper" and game.modules.prompt.field.text.ends_with("different body"),"Reopen the matching saved chat on another project")
    update=await seek("Check tide table","Chats")
    if update:await keyboard(KEY_ENTER)
    await pause(.4)
    check(game.mode=="codex" and db.active=="studio" and not game.service.update_count() and not db.prefs("tasks").studio.back().get("unread",false),"Opening that chat clears its unread badge on disk")
