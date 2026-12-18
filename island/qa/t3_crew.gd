extends "res://qa/managed_windows.gd"
## An actual T3 Wayland launch in an isolated home, with synthetic job statuses.
var crew
var token: String

func step(change: String, expected: String) -> bool:
    var errors := []
    var status := OS.execute("/usr/bin/python3",["-I","-B",output.path_join("bin/t3_status.py"),change],errors,true)
    if status:
        printerr(errors)
        check(false,"Replay "+change)
        return false
    var deadline := Time.get_ticks_msec()+4500
    while Time.get_ticks_msec()<deadline and crew.reported_activity(token)!=expected:
        await process_frame
    var received: bool = crew.reported_activity(token)==expected
    check(received,"T3 Code reports "+expected)
    return received

func run_desks():
    if not FileAccess.file_exists(output.path_join("t3-crew.fixture")) or OS.get_data_dir()!=output.path_join("data"):
        check(false,"Use --test-t3-crew")
        return
    crew = game.modules.crew
    if not space.launch("t3","shore"):
        check(false,"Launch T3 Code")
        return
    var slot := await ready_slot("t3","shore")
    if slot<0: return
    token = feeds.info(slot).token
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
    check(worker.computer=="shore" and actor.kind=="rabbit","T3 owns the lilac rabbit on the right desk")
    check(worker.passage!=null,"The rabbit arrives through the visible swirl")
    if not await step("web_search","web"): return
    await pause(1.5)
    check(space.hidden(slot) and actor.visible and not worker.seeking,"The rabbit works independently while minimized")
    check(not worker.props.unfolded and not is_instance_valid(worker.props.screen),
        "A T3 search without a controlled browser never projects the chat or opens a chair")
    await shot("t3-working")
    if not await step("file_change","edit"): return
    if not await step("command_execution","command"): return
    if not await step("user_input_request","question"): return
    var deadline := Time.get_ticks_msec()+10000
    while Time.get_ticks_msec()<deadline and (not worker.seeking or actor.position.distance_to(game.stage.player.position)>1.9):
        await process_frame
    check(worker.seeking and actor.position.distance_to(game.stage.player.position)<=1.9,"A pending question brings the rabbit to the player")
    await shot("t3-question")
    check(worker.badge.is_visible_in_tree(),"The rabbit has a visible input request")
    await click(worker.badge)
    check(not game.stage.footpath.approaching(),"Reopening an agent window does not start a walk")
    deadline = Time.get_ticks_msec()+3000
    while (feeds.active!=slot or space.hidden(slot)) and Time.get_ticks_msec()<deadline:
        await process_frame
    check(feeds.active==slot and not space.hidden(slot) and feeds.info(slot).token==token,"The rabbit reopens its own T3 window")
    if not await step("assistant_message","reply"): return
    space.minimize(slot)
    if not await step("finish","done"): return
    await pause(4.)
    check(crew.for_app(token)==identity and not worker.reviewed,"Unseen T3 replies survive the old timer")
    await click(worker.badge)
    game.force_input = true
    await pause(.77)
    check(worker.reviewed and not worker.passage,"Viewing the reply waits for a return to the island")
    desk.leave()
    await pause(.75)
    check(worker.passage!=null,"T3 says goodbye in view")
    await pause(1.25)
    check(not crew.for_app(token) and feeds.info(slot).token==token,"A reviewed reply releases only its visitor")
