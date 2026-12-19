extends "res://qa/managed_windows.gd"
## Drive two real offline OpenCode windows. Replay status changes so no
## prompt is sent and no provider account is needed to test follow-ups.

var crew

func _option(worker, button: String, body := false) -> bool:
    var at: Vector2 = worker.badge.get_global_rect().get_center()
    if body:
        var actor = game.stage.visitors[worker.name].actor
        at = game.stage.camera.unproject_position(actor.head_center())
        check(game.stage.pick(at)=="@"+worker.name,"A right-click hits the seated model")
    await hit(at,MOUSE_BUTTON_RIGHT)
    await pause(.16)
    check(game.mode=="worker_menu" and game.args.get("visitor")==worker.name,"Options belong to the chosen worker")
    if game.mode!="worker_menu": return false
    if button=="Settle": await shot("agent-options")
    return await tap_named(game.ui,"Agent"+button)

func _only(slot: int, sibling: int) -> bool:
    return feeds.active==slot and space.views[slot].visible and not space.views[sibling].visible \
        and not space.hidden(sibling) and space.zoomed==slot

func run_desks():
    if OS.get_environment("HOME")!=output.path_join("home") or not FileAccess.file_exists(output.path_join("bin/opencode")):
        check(false,"Use --test-agent-visits")
        return
    crew = game.modules.crew
    game.force_input = true
    if not space.launch("opencode","shore"):
        check(false,"Launch OpenCode")
        return
    var first := await ready_slot("opencode","shore")
    if first<0 or not space.launch("opencode","shore",true):
        check(false,"Launch a second OpenCode")
        return
    var second := await ready_slot("opencode","shore")
    if second<0: return
    var a: Dictionary = feeds.info(first)
    var b: Dictionary = feeds.info(second)
    space.set_layout("tiled")
    await pause(.8)
    check(FileAccess.file_exists(output.path_join("offline-opencode/ready")) and FileAccess.file_exists(output.path_join("offline-opencode-2/ready")),"Both OpenCode sessions have private loopback networks")
    check(a.token!=b.token and space.views[first].visible and space.views[second].visible,"Start with two tiled agent windows")
    crew.external(a,"think")
    crew.external(b,"think")
    await pause(.56)
    check(not crew.for_app(a.token) and not crew.for_app(b.token),"No visitor spawns behind tiled windows")
    desk.leave()
    await pause(.61)
    if not crew.for_app(a.token) or not crew.for_app(b.token):
        check(false,"Both couriers arrive")
        return
    var left = crew.by_visitor[crew.for_app(a.token)]
    var right = crew.by_visitor[crew.for_app(b.token)]
    check(left.passage!=null and right.passage!=null,"Both visitors materialize on the island")
    await shot("agent-arrival")
    await pause(.92)
    await click(right.badge)
    await pause(.45)
    check(_only(second,first),"The second worker opens only OpenCode 2")
    check_compact_agent(second)
    await shot("agent-only")
    var view = space.views[second]
    var smaller := Vector2i(view.allocated.size * .5)
    var resized: Dictionary = feeds.resize_client(second,smaller)
    var resize_deadline := Time.get_ticks_msec()+3500
    while view.source.size.x > smaller.x and Time.get_ticks_msec()<resize_deadline:
        await process_frame
    check(not resized.has("error") and view.source.has_area() and view.source.size.x <= smaller.x,
        "The test app returns a buffer narrower than its allocation")
    check_compact_agent(second)
    check(view.display_rect.size.x > view.source.size.x,
        "A small client buffer is enlarged inside the centered agent frame")
    desk.leave()
    await pause(.55)
    await click(right.badge)
    resize_deadline = Time.get_ticks_msec()+3500
    while view.source.size.x < view.allocated.size.x and Time.get_ticks_msec()<resize_deadline:
        await process_frame
    check(_only(second,first) and view.source.size.x == view.allocated.size.x,
        "Reopening the same agent resizes the client to the full frame")
    crew.external(a,"done")
    await pause(.81)
    check(not left.reviewed,"A focused sibling cannot acknowledge a reply")
    space.minimize(second)
    await pause(.36)
    check(not desk.is_focused(),"Minimizing a solo visit returns to the island")
    await click(left.badge)
    await pause(.78)
    check(feeds.active==first and left.reviewed,"Opening the first worker acknowledges only its reply")
    var first_view = space.views[first]
    await click(first_view._maximize)
    check(feeds.active==first and first_view.visible and first_view.bounds==space.room()
        and not space.views[second].visible and space.hidden(second),"The title bar still expands the chosen window")
    crew.external(a,"command")
    desk.leave()
    await pause(1.75)
    check(crew.for_app(a.token)==left.name and not left.reviewed and not left.passage,"A follow-up keeps the same visitor")
    crew.external(b,"question")
    await pause(1.55)
    if not await _option(right,"Settle"): return
    var end := Time.get_ticks_msec()+8500
    while not right.props.seated and Time.get_ticks_msec()<end: await process_frame
    check(right.aside and not right.seeking and right.props.seated and right.live=="question","Settle walks aside and sits without answering")
    check(not crew.needs_attention(b.token) and not is_instance_valid(right.props.screen),"Resting silences the dock and puts the hologram away")
    await pause(.94)
    await shot("agent-settled")
    if not await _option(right,"Snooze",true): return
    check(right.snooze_until>Time.get_ticks_msec()+590000 and not right.seeking,"Snooze quiets this agent for ten minutes")
    right.snooze_until = Time.get_ticks_msec()-1
    await pause(.87)
    check(right.seeking and crew.needs_attention(b.token) and not right.props.seated,"A pending question resumes when snooze expires")
    crew.external(b,"think")
    await pause(.5)
    if not await _option(right,"Archive"): return
    crew.external(b,"edit")
    await pause(.22)
    await shot("agent-departure")
    await pause(1.21)
    check(not crew.for_app(b.token) and space.slot_for(b.token)==second,"Archiving hides this task without closing its window")
    crew.external(b,"done")
    crew.external(b,"start")
    await pause(1.4)
    check(crew.for_app(b.token)!="" and crew.for_app(b.token)!=right.name,"A later task returns after archiving")
    space.attach(b.token)
    await pause(.39)
    check(space.views[first].visible and space.views[second].visible and space.layout_name=="tiled","Normal dock use restores the original split")
    desk.leave()
    crew.external(a,"done")
    await pause(.33)
    var actor = game.stage.visitors[left.name].actor
    var orbit: float = game.stage.orbit
    var point: Vector2
    var aimed := false
    for offset: float in [0.,-.55,.55,-1.1,1.1]:
        if offset != 0.:
            game.stage.orbit = orbit + offset
            await pause(.42)
        point = game.stage.camera.unproject_position(actor.head_center())
        aimed = game.stage.pick(point)=="@"+left.name
        if aimed: break
    check(aimed,"The first model is clickable")
    if not aimed: return
    await hit(point)
    game.stage.orbit = orbit
    await pause(.83)
    check(_only(first,second) and left.reviewed,"The first worker opens just OpenCode and sees its reply")
    check_compact_agent(first)
    desk.leave()
    await pause(.86)
    check(left.passage!=null,"The reviewed visit departs after returning to the island")
    crew.external(a,"think")
    await pause(.95)
    check(crew.for_app(a.token)==left.name and not left.passage and not left.reviewed,"A late follow-up reverses the spell on the same actor")
    crew.external(a,"done")
    space.attach(a.token)
    await pause(.82)
    desk.leave()
    await pause(1.94)
    check(not crew.for_app(a.token) and not crew.for_app(b.token).is_empty(),"Only the reviewed visitor leaves")
