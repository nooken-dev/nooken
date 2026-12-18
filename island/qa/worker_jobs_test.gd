extends "res://qa/agent_world_test.gd"
## Only the model and its answer transport are simulated. The island, routes,
## containers, animation, viewport hit test and turn dispatch are live.
var work
var visitor: Dictionary

func exercise():
    await setup_workers()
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

func browsing():
    visitor.passing.place(stage,visitor,Vector2(-2.3,9.7))
    var count: int = db.objects.size()
    streams.reply(1,{"activity":"web"})
    flush()
    check(await wait_until(func():return work.props.seated and visitor.actor.assignment=="browse"),"Unpack the chair and sit down")
    var seat: Node3D = work.props.chair
    var screen: Node3D = work.props.screen
    check(not screen.visible,"The worker sits before casting the panel")
    check(await wait_until(func():return screen.visible and visitor.actor._field.projection>.99),"Unfurl a floating panel with a hand gesture")
    check(not work.props._feed and screen.position.z>1. and db.objects.size()==count,"An unbound search never mirrors the active desktop or places saved furniture")
    streams.reply(1,{"activity":"reply"})
    flush()
    await advance(.21)
    check(work.props.unfolded and is_instance_valid(screen) and screen.scale.x<1.,"Retract the hologram before leaving")
    await advance(.54)
    check(not is_instance_valid(seat) and not is_instance_valid(screen) and not work.props.seated,"Pack both props away when the web task ends")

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
    check(work.seeking and position_of(worker).distance_to(db.player)<1.94 and button.text=="Yes","Approach with the exact affirmative label even when it is second")
    var at: Vector2 = button.get_global_rect().get_center()
    pointer(at,true)
    streams.reply(1,question("second"))
    flush()
    await advance(.12)
    pointer(at,false)
    check(not streams.answers,"A held click cannot answer a replacement question")
    at = button.get_global_rect().get_center()
    pointer(at,true)
    pointer(at,false)
    await advance(.24)
    var answer: Dictionary = streams.answers[0] if streams.answers else {}
    check(streams.answers.size()==1 and answer.id==91001 and answer.request=="second" and answer.answers=={"paint":"Yes"},"Click the actual prop to answer the right job once")
    check(not work.seeking and not ready() and not jobs.question_count(),"Answering stops the approach and dismisses the button")
    crew._accept(worker,91001,"second",true)
    check(streams.answers.size()==1,"An old press cannot submit twice")
