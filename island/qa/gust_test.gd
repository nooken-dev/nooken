extends "res://qa/ui_test.gd"
## Click the actual item control and time a normal trip with no GPU readbacks.
## Capture reference frames only in a separate --fixed-fps 48 --record-gust run.

func exercise():
    var folder := OS.get_environment("PUFFIN_WORKSPACE_QA")
    if not OS.is_debug_build() or not folder.is_absolute_path() or not folder.get_file().begins_with("workspace.") or DirAccess.dir_exists_absolute(folder.path_join("island")):
        quit(2)
        return
    OUT = folder + "/"
    await boot(folder.path_join("island"))
    var world = game.stage
    var flight = world.flight
    world.arrive("bay",Vector2(3.,6.),0.)
    world.weather.set_weather("Snow")
    world.lighting(.76)
    var tree := ""
    var best := INF
    for id in world.nodes:
        if db.objects[id].kind != "fir": continue
        var p: Vector3 = world.nodes[id].position
        var d := Vector2(p.x,p.z).distance_to(Vector2(-6.7,-13.2))
        if d < best:
            best = d
            tree = id
    var dest: Dictionary = world.destination(tree)
    check(not dest.is_empty(), "The island has a destination tree")
    if not dest:
        await done()
        return
    var start: Vector2 = db.player
    var initial: Vector3 = world.player.position
    var landing: Vector2 = world.free_spot(dest.area,dest.spot)
    var plant: Node3D = world.nodes[tree]
    var still := plant.basis
    game.open("item", {"id":tree})
    await capture("depart")
    var button: Button = game.ui.screen.find_child("GoThere",true,false)
    check(button and button.is_visible_in_tree(), "Go there is reachable from a tree")
    if not button:
        await done()
        return
    var record := "--record-gust" in OS.get_cmdline_user_args()
    var samples: Array[float] = []
    var sample := func():
        samples.append(Time.get_ticks_usec()/1000.)
    process_frame.connect(sample)
    await click(button)
    check(flight.active and game.busy and not game.ui.play.visible, "Click starts the pull and hides the HUD")
    if not flight.active:
        await done()
        return
    var bent := false
    var reached := false
    var inside := false
    var emerged := false
    var frame := 0
    var tags := {.08:"windup",.22:"sail",.286:"pull",.36:"stretch",.420:"entry",
        .492:"portal",.585:"emerge",.621:"exit",.679:"release",.8:"impact",.863:"rebound"}
    var rig: Skeleton3D = flight._skeleton
    var head := rig.find_bone("Head")
    var jacket := rig.find_bone("Body")
    var boot := rig.find_bone("FootR")
    var mouth := rig.find_bone("Worry")
    while flight.active and samples[-1]-samples[0] < 30000.:
        var t: float = flight.elapsed/flight.duration
        if not plant.basis.is_equal_approx(still): bent = true
        if not reached and t>.267 and t<.351:
            reached = true
            check(db.player == start and world.player.position.is_equal_approx(initial) and not world.player.visible,
                "Flight never moves the actual walker through the terrain")
            var body := rig.get_bone_global_pose(jacket)
            var foot := rig.get_bone_global_pose(boot)
            var face := rig.get_bone_global_pose(head)
            check(body.basis.get_scale().z > 2.2 and foot.origin.x > 1.38 and face.origin.x < -.61
                and rig.get_bone_global_pose(mouth).basis.get_scale().x > .96,
                "The imported action leads with the boots, stretches the jacket and changes expression")
            check(face.basis.get_scale().is_equal_approx(Vector3.ONE) or face.basis.get_scale().distance_to(Vector3.ONE)<.01,
                "The head maintains its dimensions during the pull")
            check(flight._face.mesh == world.player._part.Head.mesh and
                flight._face.get_blend_shape_value(flight._face.find_blend_shape_by_name("Worry")) > .9,
                "The portal uses the equipped courier's face and animates its worried expression")
        if t>.495 and t<.513 and game.ui.fade.modulate.a > .94 and rig.get_bone_global_pose(head).basis.get_scale().x < .05:
            inside = true
        if t>.605 and t<.69:
            emerged = emerged or (flight._actor.position.distance_to(initial)>10. and db.player==start
                and rig.get_bone_global_pose(head).basis.get_scale().x > .75)
        if record:
            await RenderingServer.frame_post_draw
            var img := root.get_texture().get_image()
            for mark in tags.keys():
                if t>=mark:
                    img.save_png(OUT+tags[mark]+".png")
                    tags.erase(mark)
            img.save_jpg(OUT+"gust-%03d.jpg"%frame,.96)
        frame += 1
        await process_frame
    process_frame.disconnect(sample)
    check(reached and inside and emerged,"Enter the eye and reappear across the bay before landing")
    if not record:
        var delta: Array[float] = []
        for i in range(1,samples.size()): delta.append(samples[i]-samples[i-1])
        delta.sort()
        print("Go there timing %d frames, %.0f ms elapsed, %.2f ms p95, %.2f ms worst" %
            [delta.size(), samples[-1]-samples[0],delta[int(delta.size()*.95)],delta[-1]])
        check(delta.size() >= 40 and delta[-1] < 150., "Continuous real-time playback including the first click")
    check(not flight.active and not game.busy and game.ui.play.visible, "Landing restores control")
    check(landing.is_equal_approx(db.player) and is_equal_approx(db.heading,dest.yaw+PI), "Lands in the original safe spot facing the object")
    check(bent and plant.basis.is_equal_approx(still), "The gust bends the tree and restores its transform")
    check(world.player.visible and world.player._part.ThighL.scale.is_equal_approx(Vector3.ONE) and not flight.visible, "Walker and wind reset")
    await capture("land")
    game.set_visor(true,false)
    game.modules.pockets.visit(tree)
    flight.advance(flight.duration*.5)
    check(not world.player._part.Visor.is_visible_in_tree() and not world.player.is_visible_in_tree(),
        "The visor stays clear of the expression and portal")
    await keyboard(KEY_ESCAPE)
    check(not flight.active and not game.busy and plant.basis.is_equal_approx(still)
        and world.player._part.Visor.is_visible_in_tree() and world.player._courier.suit.is_visible_in_tree(),
        "Escape restores Kitt, the visor, hands and trees")
    game.set_visor(false,false)
    samples.clear()
    process_frame.connect(sample)
    game.modules.pockets.visit("wall_notes")
    await create_timer(2.75).timeout
    process_frame.disconnect(sample)
    if not record:
        var worst := 0.
        for i in range(1,samples.size()): worst = maxf(worst,samples[i]-samples[i-1])
        print("Room transfer %d frames, %.2f ms worst" % [samples.size(),worst])
        check(samples.size() >= 40 and worst < 150., "No long stall while entering a room")
    check(not flight.active and not game.busy and db.area == db.objects.wall_notes.area and is_zero_approx(game.ui.fade.modulate.a),
        "Real time travel across rooms restores the view")
    await done()
