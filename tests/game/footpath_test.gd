extends "res://qa/ui_test.gd"
## Real save, island, geometry, camera and native collision sweeps. The tests
## inject game events only and drive stage.walk() at multiple frame rates.

const StarChime := preload("res://plugins/bundled/star_chime.gd")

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
    if gallery and OS.get_environment("PUFFIN_WORKSPACE_QA").is_absolute_path():
        OUT = OS.get_environment("PUFFIN_WORKSPACE_QA") + "/"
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
    _gestures()
    await _draw_walk()
    await _trail_limit()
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
    var end := Vector2(2.5,3.8)
    _button(_screen(Vector2(2.,4.8)),true)
    for i in range(1,9):
        _motion(_screen(Vector2(2.,4.8).lerp(end,i/8.)))
        await process_frame
    check(path.held and path._trail.visible and db.player.x > 1.,"Draw and walk through the live input loop")
    _button(_screen(end),false)
    await wait_for_walk()
    check(not path.held and db.player.distance_to(end)<.02,"Finish the live drag after mouse up")


func _button(pixel: Vector2, down: bool) -> void:
    var event := InputEventMouseButton.new()
    event.position = pixel
    event.global_position = pixel
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = down
    event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
    root.push_input(event,true)


func _motion(pixel: Vector2) -> void:
    var event := InputEventMouseMotion.new()
    event.position = pixel
    event.global_position = pixel
    event.button_mask = MOUSE_BUTTON_MASK_LEFT
    root.push_input(event,true)


func _draw_walk() -> void:
    var start := Vector2(.0,6.25)
    var first := Vector2(-1.1,4.85)
    var last := Vector2(3.26,2.46)
    stage.arrive(land,start,0.)
    var press_at := _screen(first)
    _button(press_at,true)
    _motion(press_at+Vector2(3.,-1.))
    stage.walk(1./60.,Vector2.ZERO,false)
    check(path.held and not path._drawing and not path._trail.visible,"Small hand jitter stays a click")
    var close_tip := first + Vector2.LEFT * .16
    _motion(_screen(close_tip))
    for i in 6: stage.walk(1./60.,Vector2.ZERO,false)
    check(path._marker.distance_to(close_tip)<.02 and path._route.size()==1,
        "The compass follows fine movements between path samples")
    # Feed a winding line through the viewport, finishing to the right of
    # the player. The first turn is deliberately well to the left.
    var points := PackedVector2Array([Vector2(-1.65,4.3),Vector2(-1.74,3.94),
        Vector2(-1.57,3.49),Vector2(-1.12,3.24),Vector2(-.61,3.3),
        Vector2(.46,3.99),Vector2(.96,4.12),Vector2(1.41,4.0),Vector2(1.83,3.53),
        Vector2(2.05,2.99),Vector2(2.42,2.6),Vector2(2.91,2.43),last])
    for p in points:
        _motion(_screen(p))
        stage.walk(1./60.,Vector2.ZERO,false)
    check(path.held and path._trail.visible and path.target.distance_to(last)<.01,"Dragging draws a terrain trail to the pointer")
    check(db.player.x < -.1,"Start following the stroke before release")
    var end_pixel := _screen(last)
    for i in 15: stage.tick(1./60.,Vector2.ZERO,false)
    _button(end_pixel,false)
    check(not path.held and path.active and path.target.distance_to(last)<.01,"Release keeps the world endpoint as the camera follows")
    if gallery: await capture("drawn_route")
    var corner := 0
    var bends := [first,points[2],points[6],last]
    for i in 500:
        if not path.active: break
        stage.walk(1./60.,Vector2.ZERO,false)
        if corner < bends.size() and db.player.distance_to(bends[corner]) < .21: corner+=1
    check(corner == bends.size() and not path.active and db.player.distance_to(last)<.02,
        "Visit the bends in order without cutting across to the endpoint")
    check(not path._trail.visible and path._trail.mesh == null,"Release the trail on arrival")

    stage.arrive(land,start,0.)
    path.press(_screen(first))
    for i in 130: stage.walk(1./60.,Vector2.ZERO,false)
    check(path.held and db.player.distance_to(first)<.02,"Pause with the button held")
    path.drag(_screen(Vector2(-2,4.8)))
    stage.walk(1./60.,Vector2.ZERO,false)
    check(path._trail.visible and stage.velocity.x<0.,"Resume the same stroke after catching up")
    stage.walk(1./60.,Vector2.DOWN,false)
    check(not path.active and not path.held and not path._trail.visible,"Manual movement interrupts the stroke")

    stage.arrive(land,start,0.)
    path.press(_screen(first))
    path.drag(_screen(last))
    await keyboard(KEY_ESCAPE)
    _motion(_screen(first))
    check(not path.active and not path.held and not path._trail.visible,"Escape ignores further motion until a new press")

    stage.arrive(land,Vector2(0,4),0.)
    stage.toggle("swing")
    path.press(_screen(Vector2(0,2)))
    path.drag(_screen(Vector2.ZERO))
    path.drag(_screen(Vector2(2.,2.)))
    path.release()
    stage.walk(1./60.,Vector2.ZERO,false)
    stage.toggle("swing")
    var crossed := false
    var bent := false
    for i in 550:
        if not path.active: break
        stage.walk(1./60.,Vector2.ZERO,false)
        if path._pending_since >= 0: await process_frame
        if db.player.y < 1.4: crossed=true
        if db.player.distance_to(Vector2(0,2))<.21: bent=true
    check(bent and not crossed and not path.active and db.player.distance_to(Vector2(2,2))<.025,
        "A closing gate skips an unreachable bend and keeps the rest of the stroke")

    stage.arrive(land,Vector2(-5.4,4.),0.)
    path.press(_screen(Vector2(-5.,2.)))
    path.drag(_screen(Vector2(-3,2)))
    check(path.target.distance_to(Vector2(-5,2)) < .01,"Drawing over a bench does not target the solid seat")
    path.drag(_screen(Vector2(-1.5,2.)))
    path.release()
    var safe := true
    for i in 500:
        if not path.active: break
        stage.walk(1./60.,Vector2.ZERO,false)
        if path._pending_since >= 0: await process_frame
        if not db.native.can_stand(land,db.player,stage.RADIUS): safe=false
    check(safe and not path.active and db.player.distance_to(Vector2(-1.5,2))<.025,
        "Rejoin the drawn route around a solid obstacle")
    path.cancel()
    for dt in [1./144., 1./60., 1./30., .066]:
        stage.arrive(land,Vector2(.0,8.2),0.)
        var center := Vector2(0,6.35)
        var finish := center+Vector2.DOWN*1.4
        path.press(_screen(finish))
        for i in range(1,97):
            path.drag(_screen(center+Vector2.DOWN.rotated(i*TAU/96.)*1.4))
        path.release(_screen(finish))
        var visited := false
        for i in 1200:
            if not path.active: break
            stage.walk(dt,Vector2.ZERO,true)
            if db.player.y < 5.15: visited=true
        check(visited and not path.active and db.player.distance_to(finish)<.02,
            "Follow a dense loop all the way around at %d FPS" % roundi(1./dt))


func _pointer_button(at: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
    var event := InputEventMouseButton.new()
    event.button_index = button
    event.pressed = pressed
    event.position = at
    event.global_position = at
    root.push_input(event, true)


func _trace(points: PackedVector2Array, release := true) -> void:
    _pointer_button(points[0], true)
    for i in range(1, points.size() - 1):
        var event := InputEventMouseMotion.new()
        event.position = points[i]
        event.global_position = points[i]
        event.button_mask = MOUSE_BUTTON_MASK_LEFT
        root.push_input(event, true)
    if release: _pointer_button(points[-1], false)


func _gestures() -> void:
    stage.arrive(land, Vector2(0, 8.2), 0.)
    var start := _screen(Vector2(0, 6.7))
    var center := start + Vector2(0, 68)
    var star := PackedVector2Array()
    for i in 6:
        star.append(center + Vector2.UP.rotated(i * TAU * 2. / 5.) * 68.)
    star[-1] = star[0]
    var outline := PackedVector2Array()
    var circle := PackedVector2Array()
    for i in 11:
        outline.append(center + Vector2.UP.rotated(i * TAU / 10.) * (68. if i % 2 == 0 else 32.))
        circle.append(center + Vector2.UP.rotated(i * TAU / 10.) * 68.)
    check(StarChime.is_star(outline), "Recognize an outlined five-point star")
    check(not StarChime.is_star(circle), "A closed ring is not a star")
    var strokes: Array[PackedVector2Array] = []
    var capture_stroke := func(points: PackedVector2Array): strokes.append(points)
    path.walking_path_drawn.connect(capture_stroke)
    _pointer_button(start, true)
    _pointer_button(start, false)
    check(strokes.is_empty(), "A click walks without sending a gesture")
    var chime: AudioStream = game.sound._FX.star_chime
    _trace(star)
    check(strokes.size() == 1 and strokes[0][0] == Vector2.ZERO and strokes[0][-1] == Vector2.ZERO
        and strokes[0][1] == (star[1] - star[0]).round(), "Release sends ordered pointer samples relative to the press")
    check(game.sound._voices.any(func(voice): return voice.stream == chime and voice.playing),
        "A drawn star plays the built-in chime")
    for voice in game.sound._voices:
        if voice.stream == chime: voice.stop()
    check(game.plugins.set_enabled(StarChime.ID, false).is_empty(), "Disable Star Chime")
    star.reverse()
    _trace(star)
    check(strokes.size() == 2 and StarChime.is_star(strokes[-1])
        and not game.sound._voices.any(func(voice): return voice.stream == chime and voice.playing),
        "A reverse star still sends a stroke with Star Chime disabled")
    _trace(star, false)
    _pointer_button(star[-2], true, MOUSE_BUTTON_RIGHT)
    _pointer_button(star[-2], false, MOUSE_BUTTON_RIGHT)
    _pointer_button(star[-1], false)
    _trace(star, false)
    game.open("phone")
    _pointer_button(star[-1], false)
    game.close_all()
    check(strokes.size() == 2, "Orbiting and opening the phone cancel the gesture")
    path.walking_path_drawn.disconnect(capture_stroke)


func _distance_ahead() -> float:
    var at: Vector2 = db.player
    var metres := 0.
    for i in range(path._step,path._route.size()):
        metres += at.distance_to(path._route[i])
        at = path._route[i]
    for p in path._queue:
        metres += at.distance_to(p)
        at = p
    return metres


func _trail_limit() -> void:
    const LIMIT := 160.
    var start := Vector2(0,8)
    var left := Vector2(-2,7)
    var right := Vector2(2,7)
    var completed: Array[int] = []
    var sample_count := func(points: PackedVector2Array): completed.append(points.size())
    path.walking_path_drawn.connect(sample_count)
    for samples: int in [1, 24]:
        stage.arrive(land,start,0.)
        path.press(_screen(left))
        for i in 42:
            for j in range(1,samples+1):
                var t := float(j)/samples
                path.drag(_screen(left.lerp(right,t if i%2==0 else 1.-t)))
            if i == 37:
                check(path.held and _distance_ahead() > 150.,
                    "Still drawing after 150 metres of swipes")
        var end: Vector2 = path.target
        var distance := _distance_ahead()
        check(distance >= LIMIT-path.SPACING and distance <= LIMIT+.001,
            "Bound a scribble by distance at %d samples per swipe" % samples)
        for i in 45:
            stage.walk(1./60.,Vector2.ZERO,true)
            path.drag(_screen(Vector2(3.,6.+i*.02)))
        check(path.target.is_equal_approx(end) and _distance_ahead()<distance-1.,
            "Continuing a full stroke while walking leaves its endpoint fixed")
        path.release(_screen(right))
        check(path.target.distance_to(end)<.02 and _distance_ahead()<=LIMIT+.02,
            "Release cannot queue a hidden tail past the compass")
        for i in 4800:
            if not path.active: break
            stage.walk(1./60.,Vector2.ZERO,true)
        check(not path.active and db.player.distance_to(end)<.025,"Stop at the clipped end of the stroke")
    check(completed.size() == 2 and completed.all(func(count: int): return count <= 256),
        "Each capped drag sends a single bounded stroke")
    path.walking_path_drawn.disconnect(sample_count)

    # Exercise a lower limit using the same live configuration loader as the game.
    var override := GameConfig.active().profile_patch
    var file := FileAccess.open(override, FileAccess.WRITE)
    check(file != null, "Write a walking limit in the isolated profile")
    if not file: return
    file.store_string("[world.walking_guide]\nmax_trail_metres = 40.0\n")
    file.close()
    await create_timer(.8).timeout
    await _shorter_trail_limit()
    DirAccess.remove_absolute(override)


func _shorter_trail_limit() -> void:
    const LIMIT := 40.
    var start := Vector2(0,8)
    var right := Vector2(2,7)
    # From the pier, the other side of the island is over 40 metres away.
    var pier := Vector2(0.,27.)
    stage.arrive(land,pier,0.)
    var far := Vector2(-10.,-14.)
    path.press(_screen(far))
    check(path.target.distance_to(far)<.02 and not path._drawing,"A long single click still reaches its destination")
    path.drag(_screen(far+Vector2.RIGHT*2.))
    stage.walk(1./60.,Vector2.ZERO,false)
    await _wait_path()
    check(not path.held and path._trail.visible and _distance_ahead()<=LIMIT+.02 and path._marker.distance_to(pier)<=LIMIT+.02,
        "Switching from a distant click to a drag also limits the first leg")
    var clipped: Vector2 = path.target
    for i in 30: stage.walk(1./60.,Vector2.ZERO,false)
    path.drag(_screen(far))
    check(path.target.is_equal_approx(clipped), "A clipped first leg stays clipped while walking")
    for i in 1000:
        if not path.active: break
        stage.walk(1./60.,Vector2.ZERO,false)
        if path._pending_since >= 0: await process_frame
    path.drag(_screen(right))
    check(not path.active and not path._trail.visible and db.player.distance_to(clipped)<.025,
        "Finish a full drag even before the button comes up")
    path.release(_screen(right))
    path.press(_screen(Vector2(9.,8.)))
    path.drag(_screen(Vector2(8.,7.)))
    check(path.active and path.target.distance_to(Vector2(8.,7.))<.02,
        "A fresh press can draw again immediately")
    path.cancel()

    # Walk while drawing 8 metres right, 16 left, then beyond 16 right.
    stage.arrive(land,start,0.)
    path.press(_screen(Vector2(.4,8.)))
    for i in range(2,112):
        var x := pingpong(i*.4+8.,16.)-8.
        path.drag(_screen(Vector2(x,8.)))
        for frame in 6: stage.walk(1./60.,Vector2.ZERO,false)
    check(not path.held and path.target.distance_to(Vector2(8.,8.))<.025,
        "Walking during a slow drag does not extend its forty metres")
    path.cancel()

    # Leave just under ten metres for a leg that would fit in a straight
    # line but needs a longer detour around the cottage.
    stage.arrive(land,Vector2(10,-4),0.)
    path.press(_screen(Vector2(9.8,-4.)))
    for i in 3:
        path.drag(_screen(Vector2(9.8,-9.)))
        path.drag(_screen(Vector2(9.8,-4.)))
    check(path.held and _distance_ahead() < 31., "Room for one last leg past the cottage")
    path.drag(_screen(Vector2(2.,-7.3)))
    stage.walk(1./60.,Vector2.ZERO,false)
    stage.walk(1./60.,Vector2.ZERO,false)
    for i in 60:
        if path._pending_since < 0: break
        await process_frame
        stage.walk(1./60.,Vector2.ZERO,false)
    check(path.active and not path.held and _distance_ahead()<=LIMIT+.02
        and path.target.distance_to(Vector2(2.,-7.3))>.1,"Include planned detours in the trail limit")
    var detour: Vector2 = path.target
    for i in 20: stage.walk(1./60.,Vector2.ZERO,false)
    path.drag(_screen(Vector2(1.,-7.)))
    path.release(_screen(Vector2(1.,-8.)))
    check(path.target.is_equal_approx(detour),"A detour that fills the stroke also stops drawing")
    path.cancel()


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

