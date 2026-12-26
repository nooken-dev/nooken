extends "res://qa/linux_desktop.gd"
## The three clients and test input are confined to the game's displays.
## This check never exports a desktop image or prints the window contents.

func title_has(slot: int, match_text: String, seconds: float = 10.) -> bool:
    var until := Time.get_ticks_msec() + int(seconds * 1000.)
    while Time.get_ticks_msec() < until:
        if str(feeds.info(slot).get("title","")).contains(match_text):
            return true
        await pause(.1)
    return false

func exercise():
    output = OS.get_environment("PUFFIN_WORKSPACE_QA")
    if not output.is_absolute_path() or not preload("res://desktop/platform.gd").wayland() or not OS.is_debug_build():
        quit(2)
        return
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    desk.prepare_screens()
    var shell := await open_app(2, "terminal")
    check(shell, "Open a private terminal")
    var live := OS.get_environment("PUFFIN_VERIFY_AGENTS") == "1"
    if shell and live:
        await hit(desk.point_for(2, Vector2(155,145)))
        for letter in "PUFFINCHECK".to_ascii_buffer():
            await keyboard(letter)
        await keyboard(KEY_ENTER)
        await pause(1.)
        check(DirAccess.dir_exists_absolute(output.path_join("started")), "Wayland keys start the agent checks")
    await leave_hosted_app()
    game.open("t3")
    var t3 := await title_has(0, "T3 Code", 25.)
    await pause(2.5)
    check(t3 and feeds.texture(0) and desk.flat.id == 0, "Native T3 Code on a free monitor")
    if t3 and feeds.active == 0:
        if feeds.cursor.enabled:
            await shot("t3-window")
            var motion := InputEventMouseMotion.new()
            motion.position = desk.point_for(0,Vector2(desk.screens[0].pixels) * .5)
            motion.global_position = motion.position
            root.push_input(motion,true)
            await pause(.25)
            check(feeds.cursor.slot == 0 and feeds.cursor.revision > 0,"T3 Code receives hover on the focused monitor")
        var n := int(feeds.info(0).frames)
        var ctrl := InputEventKey.new()
        ctrl.pressed = true
        ctrl.keycode = KEY_CTRL
        root.push_input(ctrl, true)
        await process_frame
        await keyboard(KEY_COMMA, true)
        ctrl.pressed = false
        root.push_input(ctrl, true)
        var redraw_by := Time.get_ticks_msec() + 5000
        while int(feeds.info(0).get("frames", 0)) <= n and Time.get_ticks_msec() < redraw_by:
            await process_frame
        check(feeds.active == 0 and int(feeds.info(0).get("frames", 0)) > n,
            "T3 redraws after Ctrl and comma")
    await leave_hosted_app()
    game.open("browser")
    var firefox := await title_has(1,"Puffin ready",20.)
    check(firefox and feeds.texture(1) and desk.flat.id == 1, "Firefox loaded a local page inside the game")
    if firefox:
        # Firefox sets its title before its first interactive page commit.
        # Wait for the fixture's focus acknowledgement before sending keys.
        var focused := false
        for attempt in 4:
            await hit(desk.point_for(1, Vector2(desk.screens[1].pixels) * .5))
            focused = await title_has(1,"Puffin focused",.55)
            if focused: break
        check(focused,"The Firefox page accepts input")
        await keyboard(KEY_P)
        await keyboard(KEY_B)
        check(await title_has(1, "Puffin input pb", 2.), "Typing reaches the real web page")
        await keyboard(KEY_ENTER)
        check(await title_has(1, "Puffin second", 3.), "Firefox navigates")
        # Exercise a full-size, changing client next to the real IDE and
        # terminal. No browser profile, page content or input from the user.
        await hit(desk.point_for(1,Vector2(desk.screens[1].pixels)*.5),MOUSE_BUTTON_WHEEL_DOWN)
        check(await title_has(1,"Puffin scrolled",3.),"Wheel scrolls the real Firefox page")
        await keyboard(KEY_S)
        var moving := await title_has(1,"Puffin moving",2.)
        check(moving,"Keyboard starts the scrolling test page")
        if moving:
            feeds.toggle_stats()
            feeds.stats.hide()
            await measure("firefox_scrolling")
            var frames := 0
            for surface in samples.back().monitors:
                if surface.monitor==2: frames = int(surface.presented)
            check(frames>10,"New Firefox textures reach the focused window")
            feeds.toggle_stats()
            await keyboard(KEY_S)
            check(await title_has(1,"Puffin stopped",2.),"Keyboard stops the scroll")
    await leave_hosted_app()
    game.open("t3")
    await pause(.6)
    check(desk.flat.id == 0 and feeds.windows().size()==3, "T3 resumes without displacing Firefox")
    var t3_token:String=feeds.info(0).get("token","")
    game.open("quick_find",{"filter":"Agents","query":"t3code"})
    await pause(.26)
    var matches:Array=game.modules.quick_find.results
    check(matches and matches[0].get("token")==t3_token and matches[0].tag=="Open","Agents finds the live T3 Code window before the launcher")
    check(game.modules.quick_find.index.find("agents","Agents").any(func(row):return row.get("token")==t3_token),"Agents finds T3 Code by its role")
    if matches:await keyboard(KEY_ENTER)
    await pause(.35)
    check(feeds.active==0 and feeds.windows().size()==3,"Enter on T3 returns to the same agent window")
    await keyboard(KEY_F8, true)
    check(desk.flat.id == 1 and feeds.active == 1, "Cycle to Firefox")
    await keyboard(KEY_F8, true, true)
    check(desk.flat.id == 0 and feeds.active == 0, "Cycle back to T3")
    await leave_hosted_app()
    feeds.toggle_stats()
    feeds.stats.hide()
    await measure("workspace")
    if OS.get_environment("PUFFIN_DOZEN") == "1":
        game.set_vsync(false)
        await measure("workspace_mailbox")
        game.set_vsync(true)
        await measure("workspace_repeat")
    feeds.toggle_stats()
    if live and DirAccess.dir_exists_absolute(output.path_join("started")):
        var until := Time.get_ticks_msec() + 150000
        while not FileAccess.file_exists(output.path_join("completed")) and Time.get_ticks_msec() < until:
            await pause(.4)
        check(FileAccess.file_exists(output.path_join("codex.ok")), "Live Codex response from terminal")
        check(FileAccess.file_exists(output.path_join("opencode.ok")), "Live Xiaomi MiMo response via OpenCode")
    if t3 and firefox:
        await _app_reports(t3_token)
    for id in feeds.clients.keys():
        if feeds.info(id): feeds.close_app(id)
    await pause(1.5)
    await done()

func _app_reports(token: String) -> void:
    # The test agent reports a category. Never infer events from what is
    # displayed by the client or activate a model in the test account.
    var bridge = preload("res://desktop/agent_bridge.gd").new()
    bridge.game = game
    var crew = game.modules.crew
    var space = desk.workspace
    check(not crew.for_app(token),"An idle T3 Code window does not invent any activity")
    var tool := "puffin_activity"
    check(bridge._call_tool(tool,{"status":"command","screen":2}).has("error"),"A browser cannot pose as the worker")
    check(bridge._call_tool(tool,{"status":"search","screen":1}).get("sent",false),"MCP activity reaches the real T3 window")
    if desk.is_focused(): desk.leave()
    var deadline := Time.get_ticks_msec()+4500
    var visitor := ""
    while Time.get_ticks_msec()<deadline:
        visitor = crew.for_app(token)
        if visitor and game.stage.visitors[visitor].actor.assignment=="search": break
        await process_frame
    check(visitor and crew.by_visitor[visitor].source.begins_with("T3") and game.stage.visitors[visitor].actor.assignment=="search","A T3 worker searches on the island")
    if not visitor:
        bridge.free()
        return
    await _worker_tools(bridge,token,crew.by_visitor[visitor])
    space.minimize(0)
    desk.focus_screen(1)
    await pause(.31)
    check(space.hidden(0) and feeds.active==1,"Minimize T3 and work in another app")
    var reply: Dictionary = bridge._call_tool(tool,{"status":"needs_input","_client":token})
    await pause(.54)
    check(reply=={"sent":true} and feeds.active==1 and crew.by_visitor[visitor].seeking,"A minimized T3 requests attention without stealing keyboard focus")
    check(desk.workspace.dock._tasks[0].tooltip_text.contains("Needs your input"),"The minimized T3 app describes its pending question on the shelf")
    game.open("quick_find",{"filter":"Agents","query":"waiting"})
    await pause(.29)
    check(game.modules.quick_find.results.any(func(hit):return hit.get("token")==token and hit.tag=="Needs input"),"Find can locate the waiting window even on a different screen")
    await keyboard(KEY_ESCAPE)
    await pause(.2)
    if desk.is_focused(): await leave_hosted_app()
    await pause(1.2)
    await shot("t3-question")
    game.use("@"+visitor)
    await pause(.38)
    check(feeds.active==0 and not space.hidden(0) and feeds.info(0).token==token and feeds.windows().size()==3,"Talking opens exactly the same T3 Code window")
    await leave_hosted_app()
    feeds.release(0)
    desk.screens[0].present({},null)
    await pause(.42)
    check(crew.for_app(token)==visitor and space.slot_for(token)<0,"Detached applications retain their own worker")
    check(bridge._call_tool(tool,{"status":"command","_client":token}).get("sent",false),"A private token still identifies a detached worker")
    game.use("@"+visitor)
    await pause(.43)
    var slot: int = space.slot_for(token)
    check(slot>=0 and feeds.active==slot and feeds.windows().size()==3,"Talking restores a detached app without starting duplicates")
    await leave_hosted_app()
    crew.by_visitor[visitor].reported_until=Time.get_ticks_msec()-1
    await pause(1.47)
    check(not crew.for_app(token),"Lost activity reports cannot strand visitors")
    bridge._call_tool(tool,{"status":"read","_client":token})
    await pause(.35)
    check(crew.for_app(token)!="","Later reports can rejoin their window")
    if slot>=0: feeds.close_app(slot)
    deadline = Time.get_ticks_msec()+7500
    while crew.for_app(token) and Time.get_ticks_msec()<deadline: await pause(.15)
    check(not crew.for_app(token) and bridge._call_tool(tool,{"status":"read","_client":token}).has("error"),"Closing T3 ends work and rejects delayed notifications")
    bridge.free()

func _worker_tools(bridge, token: String, work) -> void:
    var args := {"_client":token,"status":"web","browser":token.sha256_text().left(24)}
    check(bridge._call_tool("puffin_activity",args).has("error"),"Cannot project the worker's own IDE")
    check(bridge._call_tool("puffin_activity",{"_client":token,"status":"web"}).get("sent",false),"Report a search with no window")
    await pause(.8)
    check(not work.props.unfolded and not work.props._feed,"A search never borrows the open Firefox window")
    args.browser = str(feeds.info(1).token).sha256_text().left(24)
    check(bridge._call_tool("puffin_activity",args).get("sent",false),"Bind the browser by window ID")
    var until := Time.get_ticks_msec()+6400
    while Time.get_ticks_msec()<until and (not work.props._feed or not work.props.screen.visible): await process_frame
    check(work.props.seated and work.props._feed and work.props._feed==feeds.texture(1),"Hologram uses the live Firefox texture")
    desk.focus_screen(1)
    await pause(.25)
    await keyboard(KEY_S)
    check(await title_has(1,"Puffin moving",2.),"Start real page updates")
    await leave_hosted_app()
    var frames := int(feeds.info(1).frames)
    await pause(.75)
    check(int(feeds.info(1).frames)>frames and work.props._feed==feeds.texture(1),"Live scrolling continues in the hologram on the island")
    var glass: MeshInstance3D = work.props.screen
    var reader = game.stage.visitors[work.name].actor
    check(is_instance_valid(glass) and glass.global_basis.z.normalized().dot(glass.global_position.direction_to(reader.head_center()))>.98,"The live browser faces its seated T3 worker")
    desk.focus_screen(1)
    await pause(.22)
    await keyboard(KEY_S)
    await leave_hosted_app()
    var ask := {"_client":token,"prompt":"Use teal paint?"}
    var receipt: Dictionary = bridge._call_tool("puffin_confirm",ask)
    check(receipt.get("state")=="pending" and bridge._call_tool("puffin_confirm",ask).has("error"),"Only one pending choice per app")
    if not receipt.has("request"): return
    var poll := {"_client":token,"request":receipt.request}
    check(bridge._call_tool("puffin_confirm",{"screen":2,"request":receipt.request}).has("error"),"Another window cannot collect the agent's answer")
    until = Time.get_ticks_msec()+8400
    while Time.get_ticks_msec()<until and (not work.badge.accept or not work.badge.accept.is_visible_in_tree()): await process_frame
    check(not work.props.unfolded and work.seeking and work.badge.accept and work.badge.accept.is_visible_in_tree(),
        "Pack away the workstation and approach to ask")
    if work.badge.accept: await click(work.badge.accept)
    await pause(.28)
    check(bridge._call_tool("puffin_confirm",poll).get("state")=="accepted" and not work.seeking,"A physical click replies to the requesting app")
    var second: Dictionary = bridge._call_tool("puffin_confirm",ask)
    check(bridge._call_tool("puffin_confirm",poll).has("error"),"A stale receipt cannot be reused")
    if not second.has("request"): return
    await pause(.84)
    if work.badge.decline: await click(work.badge.decline)
    poll.request = second.request
    check(bridge._call_tool("puffin_confirm",poll).get("state")=="declined","The secondary control explicitly declines a request")
