extends "res://qa/ui_test.gd"
## Real save, island, geometry, camera and native collision sweeps. The tests
## inject game events only and drive stage.walk() at multiple frame rates.

var stage
var path
var land := ""
var notices: Array[String] = []
var swept := 0
var timing := PackedInt32Array()
var elapsed := PackedInt32Array()
var gallery := false


func exercise():
    var scratch := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
    if scratch.ends_with("/target/footpath"):
        OUT = scratch + "/"
    gallery = OS.get_cmdline_user_args().has("gallery")
    await boot()
    game.force_input = true
    stage = game.stage
    path = stage.footpath
    path.blocked.connect(func(reason): notices.append(reason))
    if not _build():
        await done()
        return
    stage.arrive(land, Vector2(.0,5.9), 0.)
    await create_timer(.28).timeout
    await _interaction()
    var sound = stage.sound
    stage.sound = null
    game.set_process(false)
    await _yard()
    await _shore()
    await _indoors()
    await _seeded()
    if OS.get_cmdline_user_args().has("stress"):
        await _stress()
    stage.sound = sound
    game.set_process(true)
    timing.sort()
    elapsed.sort()
    if timing.size() > 0:
        print("Footpath " , swept, " collision checks. Click submission (us) typical ",
            timing[timing.size() / 2], ", worst ", timing[-1],
            ". Worker wait including render frames (ms) typical ", elapsed[elapsed.size()/2],
            ", worst ", elapsed[-1])
    await done()


func _build() -> bool:
    land = "bay_" + db.native.uid()
    var tiles := {}
    for x in range(3,9):
        tiles[land + ":%d:1" % x] = {"kind":"water","style":4 if x == 6 else 0}
    var put := [
        db.create("gate", "swing", Vector2(0,1), 0., 0, land),
        db.create("wall", "panel", Vector2(-1,0), PI*.5, 2, land),
        db.create("window", "panes", Vector2(0,-1), PI, 1, land),
        db.create("fence", "rail", Vector2(1,0), PI*.5, 1, land),
        db.create("wall", "slant", Vector2(-4,-1), PI*.24, 0, land),
        db.create("house", "shell", Vector2(6,-6), .28, 3, land),
        db.create("garden_bench", "seat", Vector2(-3,2), .21, 1, land),
        db.create("wall", "inside", Vector2.ZERO, -.63, 2, "shell"),
        db.create("door", "roomdoor", Vector2(-2,2), 0., 1, "shell"),
    ]
    var issue: String = db.change({"islands":{land:{"name":"Tideline", "style":"coral"}},
        "put":put, "tiles":tiles})
    check(not issue, "Build mixed collision types, a second shore and a real interior " + issue)
    return not issue


func _screen(at: Vector2) -> Vector2:
    return stage.camera.unproject_position(Vector3(at.x,stage.altitude(at),at.y))


func _interaction():
    var p := Vector2(1.7,2.9)
    var pixel := _screen(p)
    check(not stage.pick(pixel), "Empty ground under the mouse")
    await hit(pixel)
    check(path.active and path.target.distance_to(p) < .005 and path._cursor.visible,
        "Clicking actual terrain starts a walk and shows its destination")
    var start: Vector2 = db.player
    # Real-time acceleration depends on elapsed time. Five frames at
    # 240 Hz are too short to cover three centimetres from rest.
    await create_timer(.155).timeout
    check(db.player.distance_to(start) > .03 and db.player.distance_to(p)<start.distance_to(p), "Walking through the real update loop")
    if gallery:
        await capture("footpath_island")
    game.open("phone")
    check(not path.active and not path._cursor.visible, "Phone takes priority")
    game.close_all()
    path.go(Vector2(2.3,4.6))
    var gate: Vector2 = stage.camera.unproject_position(stage.boxes.swing.center)
    check(stage.pick(gate)=="swing", "Gate is under the pointer")
    await hit(gate)
    check(path.approaching() and not db.objects.swing.open, "Selecting the gate replaces the ground route without opening it remotely")
    await wait_for_walk()
    check(db.objects.swing.open and db.player.distance_to(Vector2(0,1)) < 1.4, "Reach the gate before opening it")
    await create_timer(.39).timeout
    if db.objects.swing.open:
        stage.toggle("swing")
    path.go(Vector2(0,10))
    stage.walk(1./60., Vector2.RIGHT, false)
    check(not path.active and stage.velocity.x > .01, "Directional input overrides walking")
    path.go(Vector2(0,10))
    await keyboard(KEY_ESCAPE)
    check(not path.active and not game.mode, "Escape stops travel without opening a menu")
    path.go(Vector2(0,10))
    stage.settle("seat")
    check(not path.active and stage.sit=="seat", "Sitting cancels a walk")
    check(path.go(Vector2(-4.3,5.6)) and not stage.sit, "Walk away from a seat")
    path.cancel()
    game.equip("pocket_usb")
    check(not path.go(Vector2(-4.3,5.3)), "A held item has priority")
    game.equip("")
    path.go(Vector2(.3,10.))
    game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
    check(not path.active, "Focus loss stops the walk")
    stage.arrive(land, Vector2(0,4), 0.)
    path.go(Vector2(.3,10.))
    stage.arrive(land, Vector2(1,4), 0.)
    check(not path.active, "Same-area teleport cancels")
    await create_timer(.35).timeout


func _wait_path():
    var now := Time.get_ticks_msec()
    while path.active and path._route.is_empty() and Time.get_ticks_msec() - now < 3500:
        await process_frame
        stage.walk(1./60., Vector2.ZERO, false)
    elapsed.append(Time.get_ticks_msec() - now)


func _sweep(to: Vector2, run := false, dt := 1./60.) -> bool:
    var stamp := Time.get_ticks_usec()
    if not path.go(to):
        return false
    timing.append(Time.get_ticks_usec() - stamp)
    await _wait_path()
    var safe := true
    var outside: bool = db.outdoors(db.area)
    for i in 3000:
        if not path.active:
            break
        if path._route.is_empty():
            await _wait_path()
        var old: Vector2 = db.player
        stage.yaw += .035
        stage.walk(dt, Vector2.ZERO, run)
        var p: Vector2 = db.player
        if not db.native.can_stand(db.area, p, stage.RADIUS) or (outside and not stage.bay.can_walk(p)):
            print("Unsafe ", old, " -> ",p)
            safe = false
            break
        if p.distance_to(old) > (5.45 if run else 2.94)*dt + .003:
            print("Sudden displacement ", old, " -> ", p)
            safe = false
            break
        swept += 1
    if not safe or path.active or db.player.distance_to(to) > .02:
        print("Route failed, player ", db.player, ", target ",to, ", active ",path.active,
            ", retries ", path._retries, ", route ",path._route)
        path.cancel()
        return false
    return stage.velocity.is_zero_approx()


func _yard():
    stage.arrive(land, Vector2(.1,4.4), 0.)
    notices.clear()
    path.go(Vector2.ZERO)
    await _wait_path()
    check(not path.active and notices.size()==1 and db.player.distance_to(Vector2(.1,4.4)) < .01,
        "Unreachable perimeter reports once without moving through a closed gate")
    check(not path.go(Vector2(-1,0)) and notices.size()==2, "Solid wall rejects a destination")
    path.go(Vector2.ZERO)
    path.go(Vector2(2.4,3.8))
    check(path.active and path.target==Vector2(2.4,3.8) and path._route.size()==1,
        "A new click supersedes a pending search immediately")
    path.cancel()

    stage.arrive(land, Vector2(.0,1.55), 0.)
    var issue: String = stage.toggle("swing")
    path.go(Vector2.ZERO)
    for i in 12:
        stage.walk(1./60., Vector2.ZERO, false)
    check(not issue and db.player.y >= 1.446, "No early passage during the opening animation")
    await create_timer(.4).timeout
    check(await _sweep(Vector2.ZERO), "Walk through the open gate")
    check(await _sweep(Vector2(-3,-2.9),true,1./30.), "Sprint through a portal around the angled wall")
    stage.arrive(land, Vector2(0,4), 0.)
    path.go(Vector2.ZERO)
    stage.toggle("swing")
    stage.walk(1./60., Vector2.ZERO, false)
    await _wait_path()
    check(not path.active and db.player.y>3.95, "Closing a gate invalidates a queued route")

    var ok := true
    for step in [1./144.,1./60.,1./30.,.066]:
        stage.arrive(land,Vector2(-6.4,.4),0.)
        ok = await _sweep(Vector2(3.5,-1.8),true,step) and ok
        ok = await _sweep(Vector2(-6.4,.4),false,step) and ok
    check(ok, "Run and walk detours at 15 to 144 FPS with a moving camera")
    stage.arrive(land, Vector2(4.5,3.5), 0.)
    check(await _sweep(Vector2(4.5,1.5)) and stage.ground.streams.step(db.player)=="water",
        "Wade through shallow, painted streams")
    check(await _sweep(Vector2(6.5,1.5)) and stage.ground.streams.step(db.player)=="wood",
        "Cross the actual raised bridge")
    stage.arrive(land, Vector2(10,-4), 0.)
    check(await _sweep(Vector2(2,-7.3),true), "Follow a rotated cottage footprint")


func _shore():
    stage.arrive(land, Vector2(-4,18.), 0.)
    var n := 0
    for i in range(-16,17):
        for j in range(155,235):
            var p := Vector2(i,j) * .125
            n += int(stage.bay.can_walk(p) != Geometry2D.is_point_in_polygon(p, path._shore))
    check(n==0, "Sampled outline matches both jetty rails, approach posts and deck")
    var spot := Vector2(.23,21.)
    check(path.ground(_screen(spot)).distance_to(spot) < .005, "Camera projects onto the real lower pier")
    check(not path.go(Vector2(3,29)) and not path.go(Vector2(1.3,24)), "No route in deep water or over the rope")
    if gallery:
        await _photo("pier", land, Vector2(-.26,23.5), Vector2(1.4,27.5), PI)
        stage.arrive(land, Vector2(-4,18.), 0.)
    check(await _sweep(Vector2(1.43,27.58),true), "Round the beach posts and turn onto the landing")
    check(await _sweep(Vector2(3.8,18.6)), "Return from the pier without cutting across the sea")
    stage.arrive(land, Vector2(2,17.7), 0.)
    var shore := Vector2(4.,19.95)
    check(path.ground(_screen(shore)).distance_to(shore) < .01, "Sand slope click projection")


func _indoors():
    path.go(Vector2(2,13))
    stage.arrive("shell", Vector2(0,3), PI)
    check(not path.active, "Area transition cancels")
    check(not path.go(Vector2(0,-5.2)), "Room boundaries enforced")
    check(await _sweep(Vector2(.12,-3.75),true), "Indoor route around a rotated partition")
    check(await _sweep(Vector2(-2,3.8)), "Walk around a closed indoor door")
    stage.toggle("roomdoor")
    await create_timer(.37).timeout
    check(await _sweep(Vector2(-2,.3)), "Open indoor doorway")


func _photo(label: String, area: String, start: Vector2, goal: Vector2, angle: float):
    game.ui.wipe()
    stage.arrive(area, start, angle + PI)
    stage.orbit = angle
    stage.snap_view()
    path.go(goal)
    await _wait_path()
    for i in 17:
        stage.tick(1./60.,Vector2.ZERO,false)
    await capture("footpath_" + label)


func _seeded():
    if gallery:
        await _photo("village", "bay", Vector2(.32,6.2), Vector2(.33,1.08), -.18)
    stage.home()
    var items: int = stage.nodes.size()
    var ok := true
    for p in [Vector2(-10,-8),Vector2(11,-7),Vector2(-6,6),Vector2(.2,5.)]:
        ok = await _sweep(stage.free_spot("bay",p), true, 1./30.) and ok
    check(ok and items>10, "Routes through the furnished home island")


func _stress():
    var gamepad := RandomNumberGenerator.new()
    gamepad.seed = 1234
    var failure := 0
    stage.arrive(land,Vector2(0,18),0.)
    for i in 96:
        var p := Vector2.ZERO
        if i % 2 == 0:
            p = Vector2(gamepad.randf_range(-1.72,1.72),gamepad.randf_range(26.611,28.634))
        else:
            p = Vector2(gamepad.randf_range(-7.,7.),gamepad.randf_range(16.,20.))
        p = stage.free_spot(land,p)
        var before: Vector2 = db.player
        if not await _sweep(p,true,.066):
            print("Pier fail ",i," ",before," -> ",p)
            failure += 1
    check(failure==0,"Stress test pier side turns")
    failure = 0
    stage.arrive(land,Vector2(0,8),0.)
    for i in 120:
        var p := Vector2(gamepad.randf_range(-7.,9.),gamepad.randf_range(-7.,7.))
        p = stage.free_spot(land,p)
        if absf(p.x) < 1. and absf(p.y) < 1.:
            continue
        var before: Vector2 = db.player
        if not await _sweep(p,true,.066):
            print("Garden fail ",i," ",before," -> ",p)
            failure += 1
    check(failure==0,"Stress test randomized destinations")
    # Nearest representable float on the safe side of the deck limit.
    var edge := Vector2(1.1,28.633999)
    stage.arrive(land,Vector2(0,27.3),0.)
    check(await _sweep(edge),"Reach the very end of the pier")
    stage.arrive(land,edge,0.)
    check(await _sweep(Vector2(-.4,27.2)),"Start at the very end of the pier")

