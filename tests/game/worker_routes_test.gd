extends "res://qa/fixtures/worker_fixture.gd"
## Exercise the live collision solver and route queue with deterministic
## starting positions. Nothing moves an actor by hand after each start.
var land := ""
var steps := 0
var max_side := .0
var smallest_gap := INF

func exercise() -> void:
    await setup_workers()
    crew = game.modules.crew
    land = "bay_" + db.native.uid()
    var objects := [
        db.create("wall","west",Vector2(-2,0),0.,1,land),
        db.create("wall","middle",Vector2.ZERO,0.,0,land),
        db.create("wall","east",Vector2(2,0),0.,1,land),
        db.create("house","annex",Vector2(6,-6),.28,3,land),
        db.create("wall","left",Vector2(-1,0),PI*.5,1,"annex"),
        db.create("wall","right",Vector2(1,0),PI*.5,1,"annex"),
        db.create("wall","back",Vector2(0,-1),PI,2,"annex"),
        db.create("door","front",Vector2(0,1),0.,1,"annex")]
    var issue: String = db.change({"islands":{land:{"name":"Breakwater","style":"coral"}},"put":objects})
    check(not issue,"Build a continuous partition and an enclosed room "+issue)
    if issue:
        await done()
        return
    stage.arrive(land,Vector2(0,2.75),0.)
    side_passes()
    worker = await launch("studio")
    if not worker:
        check(false,"A worker can enter the new island")
        await done()
        return
    if "--follow" in OS.get_cmdline_user_args():
        await follow_preference()
        await done()
        return
    await read_at_rest()
    await work_walks()
    await bench_stop()
    await wildlife_stop()
    await barrier()
    await doorway()
    await replace_ground()
    await crowd()
    close_worker(1)
    await advance(1.9)
    check(crew.by_visitor.is_empty() and not stage.visitors.otter.has("work"),"Closing an app during traversal removes its visitor")
    print("ROUTES samples=",steps," outer bend=",max_side," closest pass=",smallest_gap)
    await done()

class CountedPassing extends "res://world/courtesy.gd":
    var probes := 0

    func _same_side(world, start: Vector2, at: Vector2) -> bool:
        probes += 1
        return super._same_side(world, start, at)

func side_passes() -> void:
    var resident: Dictionary = stage.add_visitor("crossing", "fox", db.player)
    var passing := CountedPassing.new()
    resident.passing = passing
    var neighbors := CountedPassing.Crowd.new()
    var start: Vector2 = db.player
    var at := start + Vector2(1.2, .29)
    var goal := start + Vector2.DOWN * .16
    passing.place(stage, resident, at)
    neighbors.begin([resident])
    var result := passing.advance(stage, resident, start, goal, goal, .066, neighbors)
    check(result == goal and resident.vel == Vector2.ZERO and passing.probes == 0,
        "A bystander outside the walking lane leaves the path clear without a sightline sweep")
    for speed in [5.3, 4.42]:
        passing.place(stage, resident, at)
        resident.vel = Vector2.LEFT * speed
        neighbors.begin([resident])
        result = passing.advance(stage, resident, start, goal, goal, .066, neighbors)
        var current := position_of("crossing")
        check(current.x < at.x - .16 and current.distance_to(start) > 1.023 and current.distance_to(result) > 1.023,
            "A fast side approach keeps both ends of the player's step clear at %.2f m/s" % speed)
    var held: String = db.hand
    db.hand = "travel"
    stage._hold()
    passing.place(stage, resident, start + Vector2(1.2, .9))
    neighbors.begin([resident])
    passing.advance(stage, resident, start, goal, goal, .066, neighbors)
    check(stage.hands != null and resident.vel.x > .0, "Carrying a chest widens the lane for a sidestep")
    db.hand = held
    stage._hold()
    start = Vector2(0., .6)
    goal = start + Vector2.UP * .16
    passing.place(stage, resident, Vector2(0., -.6))
    neighbors.begin([resident])
    result = passing.advance(stage, resident, start, goal, goal, .066, neighbors)
    check(result == goal and resident.vel == Vector2.ZERO, "A wall keeps the resident from yielding to the player")
    stage.remove_visitor("crossing")


func worker_action(runner, action: String) -> bool:
    check(runner.badge.is_visible_in_tree(), "The worker has a visible label")
    if not runner.badge.is_visible_in_tree(): return false
    await hit(runner.badge.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
    await advance(.16)
    var option := game.ui.overlay.find_child("Agent"+action,true,false) as Button
    check(game.mode=="worker_menu" and game.args.visitor==runner.name and option!=null, "Find "+action+" on this worker")
    if not option: return false
    await click(option)
    await advance(.13)
    return true

func catch_up(who: String, seconds: float) -> bool:
    var until := Time.get_ticks_msec()+int(seconds*1000.)
    var prev := position_of(who)
    var safe := true
    while Time.get_ticks_msec()<until:
        await process_frame
        var at := position_of(who)
        safe = safe and at.distance_to(prev)<.66 and db.native.can_stand(db.area,at,.295)
        prev = at
        if not stage.footpath.active and at.distance_to(db.player)<2.49:
            check(safe,"The follower walks continuously on clear ground")
            return safe
    return false

func follow_preference():
    var runner = crew.by_visitor[worker]
    report(1,"think")
    await advance(1.15)
    if not await worker_action(runner,"Follow"): return
    check(runner.follows_player() and not runner.seeking, "Following is independent of a question or tool action")
    start_at("puffin",Vector2(6,4))
    start_at(worker,Vector2(0,-2.5))
    var target := Vector2(0,6.5)
    check(stage.footpath.go(target),"Walk away while the follower is separated by a wall")
    check(await catch_up(worker,8.),"The worker routes around the wall and catches the moving player")
    await advance(.58)
    var idle := position_of(worker)
    await advance(.68)
    check(idle.distance_to(position_of(worker))<.24 and runner.pace==0., "The follower settles nearby when the player stops")
    if not await worker_action(runner,"Settle"): return
    check(runner.aside and runner.follow_player and not runner.follows_player(),"Settle pauses following")
    if not await worker_action(runner,"Resume"): return
    check(runner.follows_player(),"Resume brings the follower back")
    stage.home()
    await advance(1.32)
    check(runner.area=="bay" and stage.visitors[worker].actor.visible,"The same worker travels to another island")
    stage.arrive("annex",Vector2(0,3.),PI)
    if not await answer_door(worker,false): return
    report(1,"command")
    await advance(2.7)
    check(not stage.visitors[worker].actor.visible and not door_button(), "Declining keeps the follower outside even when its activity changes")
    stage.arrive(land,Vector2(2.,5.),0.)
    await advance(.51)
    stage.arrive("annex",Vector2(0,3.),PI)
    if not await answer_door(worker): return
    await advance(1.85)
    check(runner.area=="annex" and runner.entry==runner.Entry.LOCAL and stage.visitors[worker].actor.visible,
        "Let in walks the same worker through the threshold")
    report(1,"done")
    await advance(.3)
    runner.reviewed = true
    await advance(1.84)
    check(crew.by_visitor.get(worker)==runner and runner.follows_player() and not runner.passage,
        "Reading the reply keeps an explicitly following worker beside you")
    if not await worker_action(runner,"StopFollowing"): return
    check(not runner.follows_player(),"Turn off following from the same menu")
    await advance(1.96)
    check(not crew.for_app(clients[0].token),"Normal departure resumes after Stop following")

func start_at(who: String, point: Vector2) -> void:
    var v: Dictionary = stage.visitors[who]
    v.passing.place(stage,v,point)
    v.actor.visible = true
    v.timer = 30.
    if v.has("work"): v.work.reset_route()

func follow(seconds: float, watch_peer := false) -> bool:
    var end := Time.get_ticks_msec()+int(seconds*1000.)
    var prev := position_of(worker)
    var ok := true
    while Time.get_ticks_msec()<end:
        await process_frame
        var at := position_of(worker)
        steps += 1
        max_side=maxf(max_side,absf(at.x))
        if watch_peer: smallest_gap=minf(smallest_gap,at.distance_to(position_of("puffin")))
        if not db.native.can_stand(db.area,at,.295) or prev.distance_to(at)>.65 or not stage.visitors[worker].actor.visible: ok=false
        prev = at
        if at.distance_to(db.player)<1.61 and stage.nearby()=="@"+worker: break
    check(ok,"Every visible step stays on clear ground without teleporting")
    return position_of(worker).distance_to(db.player)<1.68 and stage.nearby()=="@"+worker

func read_at_rest():
    start_at("puffin",Vector2(5,2))
    report(1,"carry")
    await advance(.12)
    var runner = crew.by_visitor[worker]
    runner.elapsed = 1.2
    start_at(worker,db.player + Vector2.DOWN.rotated(-stage.yaw)*1.85)
    report(1,"read")
    await advance(1.1)
    var visitor = stage.visitors[worker].actor
    var view: Vector3 = visitor.global_basis.z
    var toward_viewer: Vector3 = stage.camera.global_basis.z
    check(visitor.assignment=="read" and view.dot(toward_viewer)>.37,"A delivered folder stays visible while the worker reads")
    stage.orbit+=1.32
    await advance(.74)
    check(view.dot(visitor.global_basis.z)>.99,"An orbit leaves the worker absorbed in the same page")
    stage.orbit-=1.32

func work_walks() -> void:
    var runner = crew.by_visitor[worker]
    var start := Vector2(3.,3.6)
    start_at("puffin",Vector2(6.,5.))
    var second := await launch("paper")
    check(not second.is_empty(),"A second worker joins the same island")
    if second.is_empty(): return
    var peer = crew.by_visitor[second]
    start_at(second,Vector2(4.61,3.6))
    start_at(worker,start)
    report(1,"think")
    report(2,"think")

    var deadline := Time.get_ticks_msec()+4500
    while Time.get_ticks_msec()<deadline and (runner.action!="think" or not runner.goal.is_finite() or not peer.goal.is_finite()):
        await process_frame
    check(runner.goal.is_finite() and peer.goal.is_finite() and runner.goal.distance_to(peer.goal)>=2.8,
        "Workers starting together choose separate destinations")
    check(runner.goal.distance_to(start)>5.6,"The first walk reaches beyond the starting cluster")

    var safe := true
    deadline = Time.get_ticks_msec()+16000
    var previous := position_of(worker)
    while Time.get_ticks_msec()<deadline and not runner._reached:
        await process_frame
        var at := position_of(worker)
        safe = safe and previous.distance_to(at)<.68 and db.native.can_stand(db.area,at,.30)
        previous = at
    check(safe,"A thinking worker uses continuous, collision-checked steps")
    check(runner._reached and position_of(worker).distance_to(start)>5.4,"The worker reaches a distinct part of the island")
    var stop := position_of(worker)
    report(1,"command")
    await advance(2.5)
    check(runner.action=="command" and runner._reached and runner.pace==0. and position_of(worker).distance_to(stop)<.25,
        "An activity change keeps the worker resting at the stop")
    close_worker(2)
    await advance(1.85)

func outing_pattern(runner, pattern: int) -> void:
    runner.reset_route()
    runner._taking_walk = true
    runner._turn = posmod(pattern-runner.identity.hash(),5)

func bench_stop() -> void:
    var runner = crew.by_visitor[worker]
    var bench: Dictionary = db.create("garden_bench","outing_bench",Vector2(7.,6.),PI*.5,1,land)
    var issue: String = db.change({"put":[bench]})
    check(not issue,"Place a bench for a working visitor")
    if issue: return
    await advance(.2)
    start_at(worker,Vector2(3.,6.))
    outing_pattern(runner,0)
    var until := Time.get_ticks_msec()+7500
    while Time.get_ticks_msec()<until and not runner.props.seated: await process_frame
    check(runner.props.island_seat==bench.id and runner.props.seated and runner.live=="command",
        "A working visitor sits on the island bench")
    if runner.props.seated:
        await advance(.65)
        var actor = stage.visitors[worker].actor
        var slot: int = runner.props.seat_slot
        var expected: Vector3 = stage.nodes[bench.id].transform*stage.seat_offset("garden_bench",actor,slot)
        check(actor.position.distance_to(expected)<.08,"The worker stays in the seat while working")
        stage.settle(bench.id,false,slot)
        check(stage.sit==bench.id and stage._seat_slot!=slot and runner.props.island_seat==bench.id and runner.props.seated,
            "The worker and player use different spots on the same bench")
        stage.stand()
        stage.arrive(land,Vector2(0,2.75),0.)
    db.change({"remove":[bench.id]})
    await advance(.23)

func wildlife_stop() -> void:
    var runner = crew.by_visitor[worker]
    var life = stage.ecology
    life.set_process(false)
    life.show()
    for bird: Node3D in life.birds: bird.hide()
    for wing: Node3D in life.butterflies: wing.hide()
    var wing: Node3D = life.butterflies[0]
    wing.position = Vector3(6.7,.67,4.5)
    wing.show()
    start_at(worker,Vector2(3.,4.5))
    outing_pattern(runner,1)
    var until := Time.get_ticks_msec()+2500
    while Time.get_ticks_msec()<until and not runner.goal.is_finite(): await process_frame
    var first: Vector2 = runner.goal
    check(runner.outing.wildlife==wing and first.is_finite(),"A butterfly gives the worker somewhere to go")
    if first.is_finite():
        wing.position += Vector3(3.3,0.,0.)
        until = Time.get_ticks_msec()+5500
        while Time.get_ticks_msec()<until and runner.goal==first: await process_frame
        var second: Vector2 = runner.goal
        check(runner.outing.wildlife==wing and second.is_finite() and second.distance_to(first)>2.5,
            "The visitor follows a butterfly for one more leg")
        wing.position += Vector3(3.6,0.,0.)
        until = Time.get_ticks_msec()+5800
        while Time.get_ticks_msec()<until and not runner._reached: await process_frame
        check(runner._reached and runner.goal==second and runner.pace==0.,"The visitor stops to watch instead of chasing endlessly")
    life.set_process(true)
    life._process(0.)

func barrier():
    start_at("puffin",Vector2(5,2))
    start_at(worker,Vector2(0,-2.5))
    ask_worker(1,"Check the wall?")
    var arrived := await follow(6.4)
    print("BEND ",position_of(worker)," lateral ",max_side)
    check(arrived and max_side>3.22,"Run around the outside of a six-metre wall to ask the player")

func doorway():
    stage.arrive("annex",Vector2(0,3.28),0.)
    if not await answer_door(worker): return
    await advance(1.5)
    start_at(worker,Vector2.ZERO)
    await advance(1.45)
    var current := position_of(worker)
    check(current.length()<.85 and stage.nearby()!="@"+worker,"A closed door keeps the worker inside and blocks E")
    check(stage.toggle("front")=="","Open the gate")
    await advance(.16)
    check(position_of(worker).y<.92,"The worker waits for the moving door panel")
    check(await follow(5.),"Opens a new path when the door clears")

func replace_ground():
    start_at(worker,Vector2(2.85,-1.9))
    var block: Dictionary = db.create("chair","occupied",Vector2(2.85,-1.9),0.,1,"annex")
    var issue: String = db.change({"put":[block]})
    check(not issue,"Place a chair on an agent's former spot "+issue)
    await advance(.72)
    var at := position_of(worker)
    check(stage.visitors[worker].actor.visible and at.distance_to(Vector2(block.x,block.z))>.61 and db.native.can_stand(db.area,at,.3),"Re-enter safely after an interior build")

func crowd():
    stage.arrive(land,Vector2(0,10),0.)
    await advance(.48)
    start_at("puffin",Vector2(-.8,7.5))
    start_at(worker,Vector2(-1.07,4.5))
    check(await follow(5.,true),"Run past a stationary resident on the approach")
    check(smallest_gap>.85,"Pip and the other resident never overlap")
