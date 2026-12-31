extends "res://qa/ui_test.gd"
## Click the actual item control and time a normal trip with no GPU readbacks.
## Capture reference frames only in a separate --fixed-fps 48 --record-gust run.

func exercise():
    var folder := OS.get_environment("NOOKEN_WORKSPACE_QA")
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
    var precursor := false
    var afterglow := false
    var inside := false
    var emerged := false
    var frame := 0
    var tags := {.08:"windup",.22:"sail",.286:"pull",.36:"stretch",.420:"entry",
        .492:"portal",.585:"emerge",.621:"exit",.679:"release",.8:"impact",.863:"rebound"}
    var rig: Skeleton3D = flight._skeleton
    var head := rig.find_bone("Head")
    var skin := rig.find_bone("Red_Root")
    var jacket := rig.find_bone("Body")
    var boot := rig.find_bone("FootR")
    var mouth := rig.find_bone("Worry")
    var wide: int = flight._face.find_blend_shape_by_name("EyeWide.L")
    var look: int = flight._face.find_blend_shape_by_name("TrackGate")
    var gasp: int = flight._face.find_blend_shape_by_name("Gasp")
    var surprised := false
    var looks_back := false
    var holds_fear := false
    while flight.active and samples[-1]-samples[0] < 30000.:
        var t: float = flight.elapsed/flight.duration
        if not plant.basis.is_equal_approx(still): bent = true
        var alarm: bool = flight._face.get_blend_shape_value(wide) > .8 and flight._face.get_blend_shape_value(gasp) > .71
        if t < .12 and alarm: surprised = true
        if t > .19 and t < .31 and alarm and flight._face.get_blend_shape_value(look) > .8:
            looks_back = true
        if t>.397 and t<.454 and alarm: holds_fear = true
        if t<.09 or t>.89:
            var lens: ShaderMaterial = flight._wind.throat.material_override
            var wave: Vector2 = lens.get_shader_parameter("wavefront")
            if lens.get_shader_parameter("strength")<.01 and wave.y>.25:
                if t<.09: precursor = true
                elif wave.x>2.: afterglow = true
        if not reached and t>.267 and t<.351:
            reached = true
            check(db.player == start and world.player.position.is_equal_approx(initial) and not world.player.visible,
                "Flight never moves the actual walker through the terrain")
            var stretch := rig.get_bone_pose_scale(rig.find_bone("Red_Thigh_L"))
            check(stretch.y > 1.25 and stretch.x < .94 and stretch.z < .94,
                "The visible leg stretches toward the portal and narrows across it")
            var body := rig.get_bone_global_pose(jacket)
            var foot := rig.get_bone_global_pose(boot)
            var face := rig.get_bone_global_pose(head)
            check(body.basis.get_scale().z > 2.2 and foot.origin.x > 1.38 and face.origin.x < -.61
                and rig.get_bone_global_pose(mouth).basis.get_scale().x > .96,
                "The imported action leads with the boots, stretches the jacket and changes expression")
            check(face.basis.get_scale().is_equal_approx(Vector3.ONE) or face.basis.get_scale().distance_to(Vector3.ONE)<.01,
                "The attachment frame for the head remains rigid")
            check(flight._face.mesh == world.player._courier.face.mesh and
                flight._face.get_blend_shape_value(gasp) > .52,
                "The portal uses the equipped courier's face and animates its worried expression")
        if t>.49 and t<.511 and rig.get_bone_global_pose(head).basis.get_scale().x < .05:
            var throat: Node3D = flight._wind.throat
            inside = rig.get_bone_pose_scale(skin).length() < .12 and throat.is_visible_in_tree() and world.camera.position.distance_to(throat.global_position)<.75 and is_zero_approx(game.ui.fade.modulate.a)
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
    check(surprised, "He gasps and opens his eyes before catching himself")
    check(holds_fear, "He stays alert when crossing the rim")
    check(looks_back, "He looks back and cries out when the vortex pulls his feet")
    check(precursor and afterglow,"The wave reaches the scene before the aperture opens and travels on after it closes")
    check(reached and inside and emerged,"Enter the eye and reappear across the bay before landing")
    if not record:
        var delta: Array[float] = []
        for i in range(1,samples.size()): delta.append(samples[i]-samples[i-1])
        delta.sort()
        print("Go there timing %d frames, %.0f ms elapsed, %.2f ms p95, %.2f ms worst" %
            [delta.size(), samples[-1]-samples[0],delta[int(delta.size()*.95)],delta[-1]])
        check(delta.size() >= 40 and delta[-1] < 150., "Continuous real-time playback including the first click")
    check(rig.get_bone_pose_scale(skin).is_equal_approx(Vector3.ONE) and world.player._courier.skeleton.get_bone_pose_scale(skin).is_equal_approx(Vector3.ONE),
        "Both the flight mesh and the walker are back to normal proportions")
    check(not flight.active and not game.busy and game.ui.play.visible, "Landing restores control")
    check(landing.is_equal_approx(db.player) and is_equal_approx(db.heading,dest.yaw+PI), "Lands in the original safe spot facing the object")
    check(bent and plant.basis.is_equal_approx(still), "The gust bends the tree and restores its transform")
    check(world.player.visible and world.player._part.ThighL.scale.is_equal_approx(Vector3.ONE) and not flight.visible, "Walker and wind reset")
    await capture("land")
    game.open("item",{"id":tree})
    await process_frame
    check(not game.ui.screen.find_child("GoThere",true,false), "The landmark at our feet has no travel shortcut")
    game.modules.pockets.visit(tree)
    check(not flight.active and not game.busy and game.mode=="item","A stale shortcut cannot launch a second trip on the spot")
    game.close_all()
    world.arrive("bay",start,0.)
    game.set_visor(true,false)
    var visor: Node3D = world.player.get_accessory(&"nooken.visor")
    game.modules.pockets.visit(tree)
    flight.advance(flight.duration*.5)
    check(visor and not visor.is_visible_in_tree() and not world.player.is_visible_in_tree(),
        "The visor stays clear of the expression and portal")
    await keyboard(KEY_ESCAPE)
    check(not flight.active and not game.busy and plant.basis.is_equal_approx(still)
        and visor and visor.is_visible_in_tree() and world.player._courier.suit.is_visible_in_tree(),
        "Escape restores Kitt, the visor, hands and trees")
    game.set_visor(false,false)
    samples.clear()
    process_frame.connect(sample)
    game.modules.pockets.visit("wall_notes")
    await create_timer(flight.duration+.15).timeout
    process_frame.disconnect(sample)
    if not record:
        var worst := 0.
        for i in range(1,samples.size()): worst = maxf(worst,samples[i]-samples[i-1])
        print("Room transfer %d frames, %.2f ms worst" % [samples.size(),worst])
        check(samples.size() >= 40 and worst < 150., "No long stall while entering a room")
    check(not flight.active and not game.busy and db.area == db.objects.wall_notes.area and is_zero_approx(game.ui.fade.modulate.a),
        "Real time travel across rooms restores the view")
    if not record:await _short_trips(world)
    await done()


func _short_trips(world):
    # Place the obstacle and its destination in the west clearing, independent of starter plants.
    var garden := Vector2(-12.5,10.9)
    var flowers := "walk_sunflowers"
    var issue: String = db.change({"put":[
        db.create("windmill","walk_windmill",garden+Vector2(-.88,-1.57),.36,2,"bay"),
        db.create("sunflowers",flowers,garden,.1,0,"bay")]})
    check(issue.is_empty(),"Place the west garden walk fixture "+issue)
    if issue:return
    world.arrive("bay",garden+Vector2(-.35,1.25),-.15)
    game.open("item",{"id":flowers})
    await process_frame
    check(not game.ui.screen.find_child("GoThere",true,false),"No travel option beside the sunflowers")
    game.close_all()
    world.arrive("bay",garden+Vector2(.1,-3.42),0.)
    game.open("item",{"id":flowers})
    await create_timer(.3).timeout
    var button: Button = game.ui.screen.find_child("GoThere",true,false)
    check(button and button.text=="Walk over","Short trips offer a walk")
    if not button:return
    await click(button)
    check(world.footpath.approaching() and not world.flight.active and not game.busy,"Walk around the windmill without opening a portal")
    await wait_for_walk()
    check(db.native.in_reach(db.area,db.player,flowers,Vector2.ZERO),"Finish the walk in reach of the flowers")
    game.open("item",{"id":"cottage"})
    await create_timer(.3).timeout
    button = game.ui.screen.find_child("UseEntrance",true,false)
    check(button and button.text=="Travel inside" and game.ui.screen.find_child("GoThere",true,false),
        "Distant house offers the room and the outside entrance")
    if not button:return
    await click(button)
    check(world.flight.active,"Travel inside starts a flight")
    await keyboard(KEY_ESCAPE)
    check(db.area=="cottage" and not game.busy and db.native.can_stand(db.area,db.player,world.RADIUS),
        "Skip a flight and land safely inside the selected house")
    game.open("island_map",{})
    await create_timer(.4).timeout
    var travel = game.modules.travel
    var mapped: bool = game.mode=="island_map" and is_instance_valid(travel.visit_button) and travel.chart.points.has("printshop")
    check(mapped,"The island map opens with a pin for The Bindery")
    if not mapped:return
    check(travel.visit_button.text=="Return","Current room on the map has no travel action")
    await hit(travel.chart.global_position+travel.chart.points.printshop)
    await process_frame
    check(travel.visit_button.text=="Go inside","Map offers direct entry to The Bindery")
    await click(travel.visit_button)
    check(world.flight.active,"Two rooms with similar local coordinates use their real island distance")
    if world.flight.active:await world.flight.finished
    check(db.area=="printshop" and not game.busy and world.player.visible,"Arrive inside The Bindery")
    world.go_to("cottage")
    game.open("item",{"id":"cottage"})
    await create_timer(.3).timeout
    button = game.ui.screen.find_child("UseEntrance",true,false)
    check(button and button.text=="Step inside" and not game.ui.screen.find_child("GoThere",true,false),
        "At the entrance only normal door entry is offered")
    if not button:return
    await click(button)
    await wait_for_walk()
    await create_timer(.85).timeout
    check(db.area=="cottage" and not world.flight.active and not game.busy,"Step inside without flying")
