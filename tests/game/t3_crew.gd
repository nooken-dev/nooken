extends "res://qa/managed_windows.gd"
## An actual T3 Wayland launch in an isolated home, with synthetic job statuses.
var crew
var token: String

func conversation(session: String):
    for work in crew.workers.values():
        if work.token==token and work.session==session and not work.dismissed: return work
    return null

func step(change: String, expected: String, session := "1") -> bool:
    var errors := []
    var status := OS.execute("/usr/bin/python3",["-I","-B",output.path_join("bin/t3_status.py"),change],errors,true)
    if status:
        printerr(errors)
        check(false,"Replay "+change)
        return false
    var deadline := Time.get_ticks_msec()+4500
    var description := "T3 worker "+session+(" reports "+expected if expected else " leaves automatically")
    while Time.get_ticks_msec()<deadline:
        var work = conversation(session)
        if (work and work.live==expected) or (not work and not expected):
            check(true,description)
            return true
        await process_frame
    check(false,description)
    return false

func wait_review_button(worker) -> bool:
    var deadline := Time.get_ticks_msec()+4000
    while Time.get_ticks_msec()<deadline:
        if worker.badge.review and worker.badge.review.is_visible_in_tree(): return true
        await process_frame
    return false

func check_startup(slot: int) -> void:
    # A hosted app can paint its splash before its main process accepts input.
    # Exercise the host's return chord as soon as the first T3 buffer arrives.
    var leaving := Time.get_ticks_msec()
    await leave_hosted_app()
    check(not desk.is_focused() and Time.get_ticks_msec()-leaving < 2000,
        "The return shortcut leaves the T3 startup window without waiting for T3")
    await keyboard(KEY_F1)
    check(game.mode=="help" and feeds.info(slot).get("token")==token,
        "The island guide opens while the same T3 process keeps running")
    game.close_all()
    desk.focus_screen(slot)
    var restored := await ready_slot("t3",computer_profile("shore"))
    var same_window: bool = restored == slot and feeds.info(slot).get("token")==token
    check(same_window,"The same T3 window can be restored after leaving startup")

func run_desks():
    if not FileAccess.file_exists(output.path_join("t3-crew.fixture")) or OS.get_data_dir()!=output.path_join("data"):
        check(false,"Use --test-t3-crew")
        return
    crew = game.modules.crew
    if not space.launch("t3",computer_profile("shore")):
        check(false,"Launch T3 Code")
        return
    var slot := await ready_slot("t3",computer_profile("shore"))
    if slot<0: return
    token = feeds.info(slot).token
    if "--startup-only" in OS.get_cmdline_user_args():
        await check_startup(slot)
        return
    var narrow := Vector2i(720,620)
    var resize: Dictionary = feeds.resize_client(slot,narrow)
    var view = space.views[slot]
    var resize_deadline := Time.get_ticks_msec() + 4000
    while view.source.size != narrow and Time.get_ticks_msec() < resize_deadline:
        await process_frame
    check(not resize.has("error") and view.source.size == narrow,"T3 starts from a narrow native window")
    await pause(5.)
    check(not crew.for_app(token),"An open idle T3 window has no worker")
    if not await step("start","think"): return
    check(not crew.for_app(token),"Wait for the island before introducing a worker")
    space.minimize(slot)
    if desk.is_focused(): desk.leave()
    var appearing := Time.get_ticks_msec()+3000
    while not crew.for_app(token) and Time.get_ticks_msec()<appearing: await process_frame
    var identity: String = crew.for_app(token)
    if not identity:
        check(false,"T3 receives a worker")
        return
    var worker = crew.by_visitor[identity]
    var actor = game.stage.visitors[identity].actor
    check(worker.computer==computer_profile("shore") and actor.kind=="rabbit","T3 owns the lilac rabbit on the right desk")
    check(worker.passage!=null,"The rabbit arrives through the visible swirl")
    if not await step("web_search","web"): return
    await pause(1.5)
    check(space.hidden(slot) and actor.visible and not worker.seeking,"The rabbit works independently while minimized")
    check(not worker.props.unfolded and not is_instance_valid(worker.props.screen),
        "A T3 search without a controlled browser never projects the chat or opens a chair")
    await shot("t3-working")
    if not await step("parallel","think","2"): return
    if not await step("child","search","3"): return
    var peer = conversation("2")
    var child = conversation("3")
    await pause(1.5)
    check(crew.by_visitor.size()==3 and child.parent_session==worker.session and not peer.parent_session,
        "Two T3 threads and a delegated task have three visitors with the right parent")
    check(worker.source!=peer.source and peer.source!=child.source and worker.live=="web" and actor.visible,
        "Threads keep independent labels and actions")
    check(worker.chat_title=="Ferry timetable" and peer.chat_title=="Lantern inventory" and
        child.chat_title=="Find the harbor map","T3 visitors each receive their own chat title")
    await shot("t3-parallel")
    if not await step("peer_question","question","2"): return
    check(crew.needs_attention(token) and child.live=="search" and worker.live=="web",
        "A background question alerts the dock without interrupting siblings")
    if not await step("child_finish","","3"): return
    check(crew.needs_attention(token) and child.dismissed,"A child leaves while its sibling is still waiting for input")
    var fallen = game.stage.visitors[peer.name].actor
    crew._follow(peer,true)
    if not await step("peer_fail","failed","2"): return
    var fall_deadline := Time.get_ticks_msec()+3500
    while Time.get_ticks_msec()<fall_deadline and (fallen._knockout<1. or peer.badge._action.text!="Task failed"):
        await process_frame
    var body: AABB = fallen.pick_bounds()
    var where: Vector3 = fallen.position
    var up: Vector3 = fallen._model.global_basis.y.normalized()
    check(fallen.visible and fallen._knockout==1. and absf(up.y)<.02 and absf(body.position.y-where.y)<.25
        and fallen.assignment=="" and not peer.seeking and peer.badge._action.text=="Task failed",
        "A terminal T3 failure leaves the affected visitor lying on the ground")
    for frame in 10: peer.review(true,.1)
    await pause(.5)
    check(not peer.reviewed and fallen.position.is_equal_approx(where) and actor._knockout==0.
        and worker.live=="web" and not crew.needs_attention(token),
        "The fallen visitor stays put after chat review while the other thread keeps working")
    await shot("t3-task-failed")
    if not await step("peer_retry","think","2"): return
    var recovery_deadline := Time.get_ticks_msec()+3500
    while Time.get_ticks_msec()<recovery_deadline and fallen._knockout>0.:
        await process_frame
    check(conversation("2")==peer and fallen._knockout==0. and fallen.pick_bounds().size.y>1.,
        "The same visitor gets back up when T3 starts another run")
    crew._follow(peer,false)
    if not await step("peer_finish","done","2"): return
    check(not crew.needs_attention(token) and worker.live=="web","The parent keeps working after both results")
    if not await step("file_change","edit"): return
    if not await step("command_execution","command"): return
    game.stage.arrive(db.area,Vector2(0.,10.2),0.)
    if not await step("approval_request","question"): return
    var deadline := Time.get_ticks_msec()+10000
    while Time.get_ticks_msec()<deadline and (not worker.seeking or actor.position.distance_to(game.stage.player.position)>1.9):
        await process_frame
    check(worker.seeking and actor.position.distance_to(game.stage.player.position)<=1.9,"A pending question brings the rabbit to the player")
    # The player and finished visitor can crowd the question bubble in the default view.
    var orbit: float = game.stage.orbit
    for angle: float in [-.55,.55,0.]:
        if worker.badge.is_visible_in_tree(): break
        game.stage.orbit = orbit+angle
        await pause(.42)
    check(worker.badge.is_visible_in_tree(),"The rabbit has a visible input request")
    check(worker.badge._title.text=="Ferry timetable" and worker.badge._title.get_parent().get_child_count()==2,
        "The question bubble shows the chat title and activity on two lines")
    var has_button := await wait_review_button(worker)
    check(has_button and actor._field.kit.review.is_visible_in_tree()
        and not actor._field.kit.approve.is_visible_in_tree() and not actor._field.kit.decline.is_visible_in_tree(),
        "A T3 approval offers one review button")
    if not has_button: return
    check(worker.badge._action.text == "Review request", "The agent names the action that opens the conversation")
    var options = game.modules.options
    var theme: int = options.theme_index()
    for index in [0,1]:
        options.set_theme_index(index)
        await process_frame
        check(worker.badge.review.is_visible_in_tree(),"Switching appearance keeps the same review action available")
        await shot("t3-request-dark" if index == 0 else "t3-request-light")
    options.set_theme_index(theme)
    await shot("t3-question")
    await click(worker.badge.review)
    check(not game.stage.footpath.approaching(),"Reopening an agent window does not start a walk")
    deadline = Time.get_ticks_msec()+3000
    while (feeds.active!=slot or space.hidden(slot)) and Time.get_ticks_msec()<deadline:
        await process_frame
    check(feeds.active==slot and not space.hidden(slot) and feeds.info(slot).token==token,"The rabbit reopens its own T3 window")
    await wait_agent_buffer(slot)
    check_compact_agent(slot)
    await shot("t3-compact-conversation")
    await leave_hosted_app()
    check(not desk.is_focused(),"The desktop return chord leaves the T3 window")
    check(await wait_review_button(worker) and worker.seeking and crew.needs_attention(token),
        "Returning from T3 leaves the unanswered approval button available")
    if not await step("assistant_message","reply"): return
    await pause(.5)
    check(not worker.badge.review.is_visible_in_tree(),"The review button goes away when the request ends")
    space.minimize(slot)
    if not await step("finish","done"): return
    await pause(4.)
    check(crew.for_app(token)==identity and not worker.reviewed and worker.badge._action.text=="Done"
        and not crew.workers.has(child.identity) and not game.stage.visitors.has(child.name),
        "Unseen root replies show Done after the completed helper disappears")
    await click(worker.badge)
    game.force_input = true
    await pause(1.25)
    # The fixture deliberately inserts projections without creating real
    # chat routes. A successful window focus cannot acknowledge any thread.
    check(not worker.reviewed and not peer.reviewed,
        "A foreground window without a confirmed conversation leaves both root replies unread")
    desk.leave()
    await pause(.4)
    crew._choose({"visitor":peer.name,"job":peer.job},"Archive")
    await pause(.22)
    check(peer.passage!=null,"T3 says goodbye in view")
    await pause(1.5)
    check(not conversation("2") and crew.by_visitor.size()==1 and not conversation("3") and
        conversation("1")==worker and feeds.info(slot).token==token,"Archiving a reply releases only its visitor")
