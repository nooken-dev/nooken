extends "res://qa/ui_test.gd"
## Called only in opencode_loopback.py's isolated child, with no external
## network, credentials or user data and a temporary OpenCode installation.

func exercise() -> void:
    var folder := OS.get_environment("PUFFIN_OPENCODE_QA")
    var home := OS.get_environment("HOME")
    if not OS.is_debug_build() or OS.get_environment("PUFFIN_OPENCODE_LOOPBACK")!="1" or not folder.is_absolute_path() or folder!=home.get_base_dir().path_join("project") or FileAccess.get_file_as_string(folder.path_join("local.txt"))!="Blue wave\n":
        quit(2)
        return
    await boot(home.path_join("fixture"))
    game.force_input = true
    var crew = game.modules.crew
    var desk = game.monitors
    var feeds = game.feeds
    var space = desk.workspace
    db.projects.paper.path = folder
    game.modules.studio.activate("paper")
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
    for letter in [KEY_A,KEY_B,KEY_C,KEY_ENTER]: await keyboard(letter)
    var seen := []
    var name_ := ""
    var hidden := false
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
        if work.seeking and work.elapsed>1.6: break
    print("OPENCODE activities ",seen)
    check(hidden and space.hidden(slot),"The real client keeps reporting while minimized")
    for kind in ["search","read","command","edit","question"]: check(kind in seen,"OpenCode reports "+kind)
    check(name_ and crew.by_visitor[name_].project=="paper","The worker belongs to Field Notes")
    if not name_ or not crew.by_visitor[name_].seeking:
        await done()
        return
    var actor = game.stage.visitors[name_].actor
    check(actor.kind=="red_panda" and name_!="otter","The first OpenCode job gets the red panda and leaves Pip free")
    check(actor.assignment=="question" and actor.position.distance_to(game.stage.player.position)<1.82,"OpenCode approaches the player to request input")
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
