extends "res://qa/agent_world_test.gd"
## The model, answer transport and browser frames are simulated. The island,
## routes, containers, animation, viewport hit test and turn dispatch are live.
var work
var visitor: Dictionary

func exercise():
    await setup_workers()
    game.force_input = true
    crew = game.modules.crew
    stage.arrive("bay",Vector2(.45,4.34),0.)
    check(not db.transfer("gift_snap","trunk"),"Place a test photo inside the chest")
    await launch("studio","Please find the photograph")
    worker = crew.for_corner("studio")
    work = crew.by_visitor[worker]
    visitor = stage.visitors[worker]
    await search()
    await browsing()
    await confirmation()
    streams.reply(1,{"response":"Ready."},"done")
    flush()
    await done()

func wait_until(condition: Callable, seconds := 6.) -> bool:
    var deadline := Time.get_ticks_msec()+roundi(seconds*1000.)
    while not condition.call() and Time.get_ticks_msec()<deadline:
        await process_frame
    return condition.call()

func search():
    streams.reply(1,{"activity":"read","file":db.objects.gift_snap.filename})
    flush()
    check(await wait_until(func():return work.props.opened=="trunk"),"Choose the chest containing this photo")
    await advance(.52)
    var lid: Node3D = stage.nodes.trunk.get_node("Lid")
    check(lid.rotation.x < -1.3 and visitor.actor.assignment=="rummage","Open the real lid and sort through the file")
    check(await wait_until(func():return visitor.actor.assignment=="read",2.),"Take a page out to read it")
    var at := position_of(worker)
    stage.arrive("bay",Vector2(.16,10.25),0.)
    await advance(1.36)
    check(position_of(worker).distance_to(at)<.18 and not work.seeking,"Walking away leaves a reader working at the chest")
    stage.open_case("trunk")
    streams.reply(1,{"activity":"think"})
    flush()
    await advance(.64)
    check(not work.props.opened and lid.rotation.x < -1.3,"Worker releases the chest without closing it on the player")
    stage.open_case("")
    await advance(.42)
    check(absf(lid.rotation.x)<.01 and db.objects.gift_snap.holder=="trunk","Last reader closes it without moving the file")
    stage.arrive("cottage",Vector2(-.16,2.73),PI)
    await advance(.26)
    check(not visitor.actor.visible and work.area=="bay","A busy worker stays behind when the player changes rooms")
    stage.arrive("bay",Vector2(.16,10.25),0.)
    await advance(.32)
    check(visitor.actor.visible and not work.seeking,"Worker is still in the original room on return")

func blocked_seat() -> void:
    # A visitor can be sidestepping another resident at walking speed without
    # getting any closer to a seat. Feed that motion to a separate route.
    var probe = preload("res://world/worker_walk.gd").new()
    var guest := visitor.duplicate()
    guest.passing = {"speed":.8}
    probe.live = "web"
    probe.set_browsing(true)
    probe._revision = db.revision
    probe._reset = false
    probe.points = PackedVector2Array([position_of(worker)+Vector2.UP*1.6])
    for i in 24: probe.tick(stage,guest,.05)
    check(probe._reached and probe.look_at.is_finite() and probe.points.is_empty(),
        "A worker who keeps sidestepping a blocked seat sets up the browser in place")

func browsing():
    visitor.passing.place(stage,visitor,Vector2(-2.3,9.7))
    visitor.actor.rotation.y = -PI*.75
    blocked_seat()
    var count: int = db.objects.size()
    streams.reply(1,{"activity":"web"})
    flush()
    await advance(1.4)
    check(visitor.actor.assignment=="web" and not work.props.unfolded and not is_instance_valid(work.props.screen),
        "A search with no browser keeps both the chair and hologram packed")
    if not game.feeds.nested: return
    game.monitors.prepare_screens()
    var slot := 0
    var token := "b".repeat(32)
    var browser := {"token":token,"kind":"chrome","state":"live","computer":work.computer}
    game.feeds.clients[slot] = browser
    streams.reply(1,{"activity":"web","browser":token.sha256_text().left(24)})
    flush()
    await advance(.54)
    check(work.browser_token==token and not work.props.unfolded,"Even a linked Chrome window needs a live frame")
    var image := ImageTexture.create_from_image(Image.create_empty(160,90,false,Image.FORMAT_RGBA8))
    visitor.passing.place(stage,visitor,Vector2(-2.3,9.7))
    visitor.actor.rotation.y = -PI*.75
    var facing: Vector3 = visitor.actor.global_basis.z
    game.feeds.images[slot] = image
    if not await wait_until(func():return work.props.seated and visitor.actor.assignment=="browse"):
        check(false,"Unpack the chair and sit down")
        game.feeds.clients.erase(slot)
        game.feeds.images.erase(slot)
        return
    var seat: Node3D = work.props.chair
    var screen: Node3D = work.props.screen
    check(not screen.visible,"The worker sits before casting the panel")
    check(await wait_until(func():return screen.visible and visitor.actor._field.projection>.99),"Unfurl a floating panel with a hand gesture")
    check(work.props._feed==image and screen.position.z>1. and db.objects.size()==count,"Only the linked page appears and no furniture is saved")
    var normal := screen.global_basis.z.normalized()
    var eyes: Vector3 = visitor.actor._part.EyeL.global_position.lerp(visitor.actor._part.EyeR.global_position,.5)
    check(visitor.actor.global_basis.z.dot(facing)>.999,"Keep the worker's heading when the ground ahead is clear")
    check(absf(screen.position.x)<.005 and absf(screen.basis.z.x)<.001 and absf(screen.basis.x.y)<.001,"Center the panel squarely across the chair")
    check(normal.y<0. and normal.dot(screen.global_position.direction_to(eyes))>.99,"Tilt the glass toward seated eyes")
    var orbit: float = stage.orbit
    stage.orbit += PI*.75
    var field = visitor.actor._field
    var lead: int = field.lead
    var rest: Vector3 = visitor.actor._palms[lead]
    check(await wait_until(func():return field.gesture.z>.95),"Reach toward the browser during the swipe")
    check(rest.distance_to(visitor.actor._palms[lead])>.17 and work.props._paint.get_shader_parameter("gesture")==field.gesture,"Pip's moving arm and the glass follow the same swipe")
    var other: Vector3 = visitor.actor._palms[1-lead]
    check(await wait_until(func():return field.gesture.w>.95 and other.distance_to(visitor.actor._palms[1-lead])>.17),"The second paw joins the spread gesture")
    check(cos(stage.yaw-orbit)<0. and screen.global_basis.z.normalized().dot(normal)>.999,"Orbiting the camera leaves the projection facing the worker")
    stage.orbit = orbit
    game.feeds.clients[slot] = {"token":"other","kind":"firefox","state":"live","computer":work.computer}
    await process_frame
    await process_frame
    check(not work.props._feed and not screen.visible and not work.props._paint.get_shader_parameter("page"),
        "Reusing a slot drops the old image immediately without projecting a different browser")
    await advance(.72)
    check(not is_instance_valid(seat) and not is_instance_valid(screen) and not work.props.seated,"Pack both props away when the source disappears")
    game.feeds.clients.erase(slot)
    game.feeds.images.erase(slot)

func question(id: String) -> Dictionary:
    return {"activity":"question","state":"Question","question":{"request":id,"blocking":true,
        "questions":[{"id":"paint","question":"Use the teal shutters?","isOther":false,
            "options":[{"label":"No"},{"label":"Yes"}]}]}}

func ready() -> bool:
    return work.badge.accept!=null and work.badge.accept.is_visible_in_tree()

func pointer(at: Vector2, down: bool):
    var event := InputEventMouseButton.new()
    event.position = at
    event.global_position = at
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = down
    db.native = streams
    root.push_input(event,true)
    db.native = streams.real

func confirmation():
    check(not crew.Activity.confirmation(ask("multi")),"Multiple questions need the full form")
    var pair := question("other")
    pair.question.questions[0].options[0].label = "Blue"
    check(not crew.Activity.confirmation(pair),"Never guess an affirmative in an ambiguous choice")
    streams.reply(1,question("first"))
    flush()
    if not await wait_until(ready):
        check(false,"Present an answer in reach")
        return
    var button: Button = work.badge.accept
    var kit = visitor.actor._field.kit
    check(work.seeking and position_of(worker).distance_to(db.player)<1.94 and kit.check.is_visible_in_tree(),"Bring the buttons within reach")
    check(kit.approve.get_parent().position.x<0. and kit.decline.get_parent().position.x>0.
        and not kit.review.is_visible_in_tree(),"Each paw holds its own quick-choice button")
    check(button.text.is_empty() and button.accessibility_name.ends_with("  Yes") and work.badge.decline.accessibility_name.ends_with("  No"),"Use the actual choice labels without drawing a UI button")
    var at: Vector2 = button.get_global_rect().get_center()
    var center: Vector2 = stage.camera.unproject_position(kit.approve.to_global(Vector3.BACK*kit.TOP))
    check(at.distance_to(center)<2. and not button._has_point(Vector2.ZERO),"Pick just the projected keycap")
    pointer(at,true)
    await advance(.09)
    check(kit.approve.position.z<kit.CAP_Z-.04 and is_equal_approx(kit.decline.position.z,kit.CAP_Z)
        and not streams.answers,"Only the held plunger moves and a press alone never answers")
    streams.reply(1,question("second"))
    flush()
    await advance(.12)
    pointer(at,false)
    check(not streams.answers,"A held click cannot answer a replacement question")
    at = button.get_global_rect().get_center()
    pointer(at,true)
    pointer(work.badge.decline.get_global_rect().get_center(),false)
    await advance(.08)
    check(not streams.answers and kit.held==0,"Dragging across to the other key cancels the press")
    at = button.get_global_rect().get_center()
    pointer(at,true)
    pointer(at,false)
    check(game.sound._voices.any(func(voice):return voice.playing and voice.stream==game.sound._FX.switch),"Play the mechanical switch sound on a successful answer")
    await advance(.06)
    check(kit.check.is_visible_in_tree() and kit.approve.position.z<kit.CAP_Z-.01,"A quick tap drives a visible click after dispatch")
    await advance(.29)
    check(is_equal_approx(kit.approve.position.z,kit.CAP_Z),"The key springs back to rest")
    var answer: Dictionary = streams.answers[0] if streams.answers else {}
    check(streams.answers.size()==1 and answer.id==91001 and answer.request=="second" and answer.answers=={"paint":"Yes"},"Click the actual prop to answer the right job once")
    check(not work.seeking and not ready() and not jobs.question_count(),"Answering stops the approach and dismisses the button")
    crew._accept(worker,91001,"second",true)
    check(streams.answers.size()==1,"An old press cannot submit twice")
