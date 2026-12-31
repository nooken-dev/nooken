extends "res://qa/ui_test.gd"
## Called only in opencode_loopback.py's isolated child, with no external
## network, credentials or user data and a temporary OpenCode installation.

func exercise() -> void:
    var folder := OS.get_environment("NOOKEN_OPENCODE_QA")
    var home := OS.get_environment("HOME")
    if not OS.is_debug_build() or OS.get_environment("NOOKEN_OPENCODE_LOOPBACK")!="1" or not folder.is_absolute_path() or folder!=home.get_base_dir().path_join("project") or FileAccess.get_file_as_string(folder.path_join("local.txt"))!="Blue wave\n":
        quit(2)
        return
    await boot(home.path_join("fixture"))
    game.force_input = true
    var crew = game.modules.crew
    var desk = game.monitors
    var feeds = game.feeds
    var space = desk.workspace
    db.projects.paper.path = folder
    game.open_project("paper")
    game.open("linux_agent",{"computer":"writing"})
    var until := Time.get_ticks_msec()+11000
    while Time.get_ticks_msec()<until and (feeds.active<0 or feeds.info(feeds.active).get("state")!="live"): await process_frame
    var slot: int = feeds.active
    if slot<0 or feeds.info(slot).get("kind")!="opencode":
        check(false,"Launch a private OpenCode terminal")
        await done()
        return
    var token: String = feeds.info(slot).token
    await create_timer(3.).timeout
    check(not crew.for_app(token),"An idle terminal does not create an assignment")
    if OS.get_environment("NOOKEN_OPENCODE_TABS")=="1":
        await _tabs(slot,token,folder)
        feeds.close_app(slot)
        await done()
        return
    if OS.get_environment("NOOKEN_OPENCODE_PERMISSION")=="1":
        await _permissions(slot,token,folder)
        feeds.close_app(slot)
        await done()
        return
    for letter in [KEY_A,KEY_B,KEY_C,KEY_ENTER]: await keyboard(letter)
    var seen := []
    var name_ := ""
    var hidden := false
    var arrived := false
    until = Time.get_ticks_msec()+23500
    while Time.get_ticks_msec()<until:
        await process_frame
        var phase: String = crew.reported_activity(token)
        if not phase: continue
        if phase not in seen: seen.append(phase)
        if not hidden:
            check(not crew.for_app(token),"Status arrives before the worker becomes visible")
            space.minimize(slot)
            if desk.is_focused(): desk.leave()
            hidden = true
        name_ = crew.for_app(token)
        if not name_: continue
        var work = crew.by_visitor[name_]
        if work.action not in seen: seen.append(work.action)
        if work.seeking:
            var visitor = game.stage.visitors[name_].actor
            arrived = visitor.assignment=="confirm" and visitor.position.distance_to(game.stage.player.position)<1.82
            if arrived: break
    print("OPENCODE activities ",seen)
    check(hidden and space.hidden(slot),"The real client keeps reporting while minimized")
    for kind in ["search","read","command","edit","question"]: check(kind in seen,"OpenCode reports "+kind)
    check(name_ and crew.by_visitor[name_].project=="paper","The worker belongs to Field Notes")
    if not name_ or not crew.by_visitor[name_].seeking:
        await done()
        return
    var actor = game.stage.visitors[name_].actor
    check(actor.kind=="red_panda" and name_!="otter","The first OpenCode job gets the red panda and leaves Pip free")
    check(arrived,"OpenCode approaches the player to request input")
    game.use("@"+name_)
    await create_timer(.45).timeout
    check(feeds.active==slot and not space.hidden(slot) and feeds.info(slot).token==token,"The visitor restores the very same native question")
    await keyboard(KEY_ENTER)
    until = Time.get_ticks_msec()+6500
    while Time.get_ticks_msec()<until and crew.reported_activity(token)!="done": await process_frame
    check(crew.reported_activity(token)=="done" and not crew.by_visitor[name_].seeking,"OpenCode receives the native key and stops requesting attention")
    check(FileAccess.get_file_as_string(folder.path_join("local.txt"))=="Green wave\n","The tool really edited the sample file")
    await create_timer(.85).timeout
    check(crew.by_visitor[name_].reviewed and not crew.by_visitor[name_].passage,"The reply is visible and the departure waits")
    desk.leave()
    await create_timer(2.).timeout
    check(not crew.for_app(token) and feeds.info(slot).get("token")==token,"The worker retires and the terminal remains available")
    feeds.close_app(slot)
    await create_timer(.35).timeout
    await done()

func _permissions(slot: int, token: String, folder: String) -> void:
    var desk = game.monitors
    var crew = game.modules.crew
    check(FileAccess.get_file_as_string(folder.path_join(".env"))=="TEST_NOTE=Disposable fixture\n",
        "Use a synthetic file for the real permission prompt")
    for letter in [KEY_A,KEY_B,KEY_C,KEY_ENTER]: await keyboard(letter)
    var started := Time.get_ticks_msec()+4500
    while Time.get_ticks_msec()<started and not crew.reported_activity(token): await process_frame
    check(crew.reported_activity(token)!="","The real terminal starts its turn")
    desk.workspace.minimize(slot)
    if desk.is_focused(): desk.leave()
    var previous := ""
    for index in 2:
        var work
        var deadline := Time.get_ticks_msec()+12500
        while Time.get_ticks_msec()<deadline:
            await process_frame
            var name_: String = crew.for_app(token)
            work = crew.by_visitor.get(name_)
            if _permission_ready(work,previous): break
        var pending := _permission_ready(work,previous)
        check(pending,"A real OpenCode permission produces the handheld button (%d)"%(index+1))
        if not pending: return
        var actor = game.stage.visitors[work.name].actor
        check(actor.assignment=="confirm" and actor.hand_socket.visible and ".env" in work.badge.accept.tooltip_text,
            "The held device offers Allow once with the native permission scope")
        if previous:
            check(not game.feeds.answer_agent_permission(token,work.session,previous,true),
                "The previous click cannot approve a new request in the same tab")
        previous = work.confirmation.request
        await click(work.badge.accept)
        check(actor._field.kit.spring>0.,"The modeled key plays its press animation")
    var deadline := Time.get_ticks_msec()+7500
    while Time.get_ticks_msec()<deadline and crew.reported_activity(token)!="done": await process_frame
    check(crew.reported_activity(token)=="done" and desk.workspace.hidden(slot),
        "Both presses resolve their native requests without reopening OpenCode")

func _permission_ready(work, previous: String) -> bool:
    if not work or not work.confirmation.get("native",false) or work.confirmation.request==previous: return false
    var button: Control = work.badge.accept
    if not is_instance_valid(button) or not button.is_visible_in_tree(): return false
    # The projected target moves while the handheld opens.
    return game.stage.visitors[work.name].actor._field.amount.x>=.99

func _tabs(slot: int, token: String, folder: String) -> void:
    var desk = game.monitors
    var crew = game.modules.crew
    desk.workspace.minimize(slot)
    if desk.is_focused(): desk.leave()
    # Let the fixture start both turns only after the terminal is hidden.
    FileAccess.open(folder.path_join("start"),FileAccess.WRITE).close()
    var first
    var second
    var child
    var concurrent := false
    var until := Time.get_ticks_msec()+14500
    while Time.get_ticks_msec()<until:
        await process_frame
        var running := 0
        for work in crew.workers.values():
            if work.token!=token or not work.name or work.dismissed: continue
            if not work.parent_session and work.live in ["think","tool","reply"]: running += 1
            if work.passage: continue
            if work.parent_session: child = work
            elif work.live=="question": first = work
            elif work.live=="done": second = work
        if running==2: concurrent = true
        if first and second and child and not crew.workers.has(child.identity) and first.seeking: break
    check(first!=null and second!=null and child!=null and crew.workers.size()==2,
        "The real OpenCode subagent visits during work and only the root tabs stay after it finishes")
    if not first or not second or not child: return
    check(child.dismissed and not crew.workers.has(child.identity) and not game.stage.visitors.has(child.name),
        "The subagent leaves automatically while the terminal is minimized")
    var route := folder.path_join("route")
    check(desk.workspace.hidden(slot) and first.seeking and crew.needs_attention(token),
        "The hidden terminal still asks for input after the other conversations finish")
    check(concurrent and FileAccess.file_exists(folder.path_join("parallel")) and _showing(route,"second"),
        "Both workers ran while OpenCode showed two busy tabs with the same title")
    var names := {}
    var sessions := {}
    for work in [first,second]:
        names[work.name] = true
        sessions[work.session] = true
        var actor = game.stage.visitors[work.name].actor
        check(actor.visible and actor.kind=="red_panda" and work.project=="paper" and not work.reviewed \
            and work.session.is_valid_int() and work.session.to_int()>0,
            "An independent red panda waits on the island for "+work.source)
    check(names.size()==2 and sessions.size()==2 and not sessions.has(child.session) and child.parent_session==first.session,
        "The subagent has its own identity and belongs to the tab asking for input")
    check(first.source!=second.source and second.selected and not first.selected and not child.selected,
        "The identically titled tabs have distinct labels and only the second is selected")
    if not await _visit(slot,first,route,"first"): return
    await keyboard(KEY_ENTER)
    until = Time.get_ticks_msec()+6500
    while Time.get_ticks_msec()<until and not first.reviewed: await process_frame
    check(first.live=="done" and first.reviewed and not second.reviewed,
        "Answering the first tab leaves the other tab unread")
    desk.leave()
    if not await _visit(slot,second,route,"second"): return
    check(second.reviewed,"The other tab is acknowledged only on its own visit")
    desk.leave()
    until = Time.get_ticks_msec()+3500
    while Time.get_ticks_msec()<until and crew.for_app(token): await process_frame
    check(not crew.for_app(token) and game.feeds.info(slot).get("token")==token,
        "Both reviewed root workers retire without closing their terminal")

func _showing(route: String, label: String) -> bool:
    return FileAccess.file_exists(route) and FileAccess.get_file_as_string(route)==label

func _visit(slot: int, work, route: String, label: String) -> bool:
    var visitor: String = work.name
    game.use("@"+visitor)
    var until := Time.get_ticks_msec()+3500
    while Time.get_ticks_msec()<until:
        await process_frame
        if work.selected and _showing(route,label): break
    await create_timer(.7).timeout
    var correct: bool = game.feeds.active==slot and game.feeds.info(slot).get("token")==work.token \
        and game.modules.crew.by_visitor.get(visitor)==work and work.selected and _showing(route,label)
    check(correct,"The visitor opens the requested OpenCode conversation ("+label+")")
    return correct
