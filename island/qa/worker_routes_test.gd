extends "res://qa/agent_world_test.gd"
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
    await launch("studio","Check the gate location")
    worker = crew.for_corner("studio")
    if not worker:
        check(false,"A worker can enter the new island")
        await done()
        return
    await read_at_rest()
    await barrier()
    await doorway()
    await replace_ground()
    await crowd()
    streams.reply(1,{"error":"Task cancelled."},"failed")
    flush()
    await advance(1.9)
    check(crew.by_visitor.is_empty() and not stage.visitors.otter.has("work"),"Even a cancellation during a traversal cleans up")
    print("ROUTES samples=",steps," outer bend=",max_side," closest pass=",smallest_gap)
    await done()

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
    streams.reply(1,{"activity":"carry"})
    flush()
    await advance(.12)
    var runner = crew.by_visitor[worker]
    runner.elapsed = 1.2
    start_at(worker,db.player + Vector2.DOWN.rotated(-stage.yaw)*1.85)
    streams.reply(1,{"activity":"read"})
    flush()
    await advance(.68)
    var visitor = stage.visitors[worker].actor
    var view: Vector3 = visitor.global_basis.z
    var toward_viewer: Vector3 = stage.camera.global_basis.z
    check(visitor.assignment=="read" and view.dot(toward_viewer)>.37,"A delivered folder stays visible while the worker reads")
    stage.orbit+=1.32
    await advance(.74)
    check(view.dot(visitor.global_basis.z)>.99,"An orbit leaves the worker absorbed in the same page")
    stage.orbit-=1.32

func barrier():
    start_at("puffin",Vector2(5,2))
    start_at(worker,Vector2(0,-2.5))
    streams.reply(1,ask("wall"))
    flush()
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
