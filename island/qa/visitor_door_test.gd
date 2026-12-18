extends "res://qa/agent_world_test.gd"
## Real room transitions, click dispatch and pathfinding. Only the agents'
## conversations are offline, so the test never authorizes a real task.

func exercise() -> void:
    await setup_workers()
    crew = game.modules.crew
    await launch("studio","Check the garden gate")
    worker = crew.for_corner("studio")
    var guest: Dictionary = stage.visitors[worker]
    streams.reply(1,ask("outside"))
    flush()
    await advance(.65)
    check(guest.work.seeking and guest.actor.visible,"A visitor has a question outside")
    await game.enter_room("cottage")
    await advance(.38)
    check(not guest.actor.visible and not door_button(),"There is time to get inside before the knock")
    var knock := false
    var ring := false
    var limit := Time.get_ticks_msec()+4000
    while not door_button() and Time.get_ticks_msec()<limit:
        await process_frame
        for voice: AudioStreamPlayer in game.sound._voices:
            if not voice.stream: continue
            if voice.stream.resource_path.ends_with("/knock.ogg"): knock = true
            if knock and voice.stream.resource_path.ends_with("/doorbell.ogg"): ring = true
    check(knock and ring,"The wooden knocks precede the two-note bell")
    check(not guest.actor.visible and not guest.work.badge.is_visible_in_tree() and guest.work.area!="cottage",
        "Waiting outside never places a body or work controls in the room")
    if not door_button():
        check(false,"The door offers a choice")
        await done()
        return
    await photo("door")
    game.open("phone")
    await advance(.17)
    check(not door_button() and not guest.actor.visible,"The invitation never covers another panel")
    game.close_all()
    await answer_door(worker,false)
    stage.rebuild()
    await advance(2.6)
    check(not guest.actor.visible and not door_button() and jobs.question_count()==1,"Not now leaves the question pending without a repeat knock")
    stage.home()
    await advance(.45)
    check(guest.actor.visible and guest.work.area=="bay","Meet the same agent outside")
    stage.arrive("cottage",Vector2(0,.15),PI)
    if await answer_door(worker):
        var before := Time.get_ticks_msec()
        while not guest.actor.visible and Time.get_ticks_msec()-before<2200: await process_frame
        var start := position_of(worker)
        check(guest.actor.visible and absf(start.x)<.95 and start.y>=db.dimensions(db.area).y-.5 and not guest.work.passage,
            "A permitted visitor starts at the actual threshold without a summoning spell")
        var prev := start
        var continuous := true
        while Time.get_ticks_msec()-before<4000 and not guest.work._reached:
            await process_frame
            var here := position_of(worker)
            continuous = continuous and here.distance_to(prev)<.62 and guest.actor.visible
            prev = here
        check(continuous and guest.work._reached and start.distance_to(prev)>1.6 and prev.distance_to(db.player)<1.8,
            "The visitor walks through the entrance to the player")
        check(not streams.answers and jobs.question_count()==1,"Admission never answers an agent's question")
        await photo("welcomed")
    stage.home()
    await advance(.35)
    await launch("paper","Prepare a second route")
    var second: String = crew.for_corner("paper")
    streams.reply(2,ask("second"))
    flush()
    await advance(.44)
    stage.arrive("cottage",stage.entrance("cottage"),PI)
    if await answer_door(worker):
        await advance(1.6)
        check(guest.actor.visible and not stage.visitors[second].actor.visible,"Approving one visitor never admits their companion")
        if await answer_door(second):
            await advance(2.3)
            check(stage.visitors[second].actor.visible and guest.actor.visible and position_of(worker).distance_to(position_of(second))>.83,
                "Two guests can file through while the player stands at the entrance")
    stage.home()
    await advance(.42)
    stage.arrive("cottage",stage.entrance("cottage"),PI)
    await advance(2.7)
    check(door_button()!=null and not guest.actor.visible,"Returning to the same house needs a fresh invitation")
    streams.reply(1,{"question":{},"activity":"think","state":"Working"})
    streams.reply(2,{"question":{},"activity":"think","state":"Working"})
    flush()
    await advance(.36)
    check(not door_button() and not guest.actor.visible and not stage.visitors[second].actor.visible,"Withdrawn requests close the door prompt")
    streams.reply(1,ask("late"))
    flush()
    stage.arrive("cottage",Vector2(0,db.dimensions("cottage").y-.4),PI)
    if await answer_door(worker):
        await advance(.86)
        check(not guest.actor.visible,"Even an invited guest waits for a blocked threshold")
        stage.footpath.go(Vector2(0,1.4))
        await wait_for_walk()
        await advance(1.6)
        check(guest.actor.visible and guest.work.area=="cottage","The guest can come in once the player steps aside")
    stage.home()
    await advance(.34)
    stage.arrive("cottage",stage.entrance("cottage"),PI)
    await advance(2.8)
    var stale := door_button()
    check(stale!=null,"A pending visit belongs to this stay")
    stage.home()
    if stale: stale.pressed.emit()
    stage.arrive("cottage",stage.entrance("cottage"),PI)
    await advance(2.8)
    check(door_button()!=null and not guest.actor.visible,"A click from an earlier stay cannot let a visitor in")
    await done()
