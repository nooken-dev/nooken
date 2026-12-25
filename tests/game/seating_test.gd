extends "res://qa/ui_test.gd"
## Run with --headless --script res://qa/seating_test.gd.
const STEP := 1. / 60.
const KINDS := ["sofa", "chair", "desk_chair", "garden_bench", "bed", "sleigh_sofa", "holly_chair"]
const Worker := preload("res://world/worker_walk.gd")
var stage


func exercise():
    await boot()
    game.force_input = true
    game.set_process(false)
    stage = game.stage
    var area: String = "bay_" + db.native.uid()
    var items := []
    for i in KINDS.size():
        items.append(db.create(KINDS[i], KINDS[i], Vector2(-12. + 4. * i, 2.), .46 + .61 * i, i, area))
    var issue: String = db.change({"islands":{area:{"name":"Seat test", "style":"coral"}}, "put":items})
    check(issue.is_empty(), "Place all seat types " + issue)
    if issue.is_empty():
        stage.arrive(area, Vector2(0., 5.), 0.)
        # Roaming residents can intercept cushion clicks and open Help.
        # The shared-seat cases add their own visible visitors below.
        for resident: Dictionary in stage.visitors.values():
            resident.actor.hide()
        for id in KINDS:
            await sit_and_stand(area, id)
        for id in ["sofa", "garden_bench", "bed", "sleigh_sofa"]:
            await click_both_sides(area, id)
        await share_sofa(area)
        check_sofa_availability(area)
        await click_side_view(area)
        await switch_to_walking(area)
        check_desk()
        await open_desk_from_chair()
    await done()


func sit_and_stand(area: String, id: String) -> void:
    var seat: Node3D = stage.nodes[id]
    var entry: Vector2 = stage.seat_entry(id)
    # Start behind the furniture so the click has to walk around it.
    var start := seat.transform * Vector3(0., .0, -2.)
    stage.arrive(area, Vector2(start.x, start.z), seat.rotation.y)
    game.use_world(id)
    check(stage.footpath.active, id + " starts the walk from behind")
    var jumped := .0
    for tick in 360:
        var last: Vector3 = stage.player.position
        stage.walk(STEP, Vector2.ZERO, false)
        stage.footpath.perform()
        jumped = maxf(jumped, stage.player.position.distance_to(last))
        if stage.sit == id: break
        if tick % 12 == 0: await process_frame
    check(stage.sit == id and db.player.distance_to(entry) < .05, id + " approaches the front before sitting")
    if stage.sit != id: return
    var start_position: Vector3 = stage.player.position
    var finish: Vector3 = seat.transform * stage.seat_offset(id)
    check(start_position.distance_to(finish) > .24 and stage._seating.weight == 0., id + " starts in the walking pose")
    var intermediate := 0
    var max_turn := 0.
    for tick in 80:
        var last: Vector3 = stage.player.position
        var heading: float = stage.player.rotation.y
        stage.walk(STEP, Vector2.ZERO, false)
        jumped = maxf(jumped, stage.player.position.distance_to(last))
        max_turn = maxf(max_turn, absf(angle_difference(heading, stage.player.rotation.y)))
        if stage._seating.weight > .05 and stage._seating.weight < .95: intermediate += 1
    check(intermediate > 12 and jumped < .105 and max_turn < .38, id + " turns and lowers through intermediate poses")
    check(stage.player.position.distance_to(finish) < .001 and stage._seating.weight == 1.,
        id + " reaches its fitted position")
    var body: MeshInstance3D = stage.player._part.Body
    var local := seat.to_local(body.global_position)
    var shorts := local.y + body.mesh.get_aabb().position.y
    for z in [local.z - .05, local.z + .05]:
        var surface := cushion_height(seat, Vector3(local.x, shorts + .13, z))
        check(absf(shorts - surface) < .018, id + " supports the shorts across the cushion")
    stage.stand()
    check(not stage.sit and stage.player.position.distance_to(finish) < .001, id + " begins standing without snapping")
    for tick in 50: stage.walk(STEP, Vector2.ZERO, false)
    var landed := Vector2(stage.player.position.x, stage.player.position.z)
    check(stage._seating.weight == 0. and landed.distance_to(entry) < .05
        and db.native.can_stand(area, landed, stage.RADIUS), id + " stands back on open ground")


func cushion_height(seat: Node3D, above: Vector3) -> float:
    var pieces := seat.find_children("*", "MeshInstance3D", true, false)
    if seat is MeshInstance3D: pieces.append(seat)
    var height := -INF
    for mesh: MeshInstance3D in pieces:
        var local := seat.global_transform.affine_inverse() * mesh.global_transform
        var points := local * mesh.mesh.get_faces()
        for i in range(0, points.size(), 3):
            var hit = Geometry3D.ray_intersects_triangle(above, Vector3.DOWN, points[i], points[i + 1], points[i + 2])
            if hit != null: height = maxf(height, hit.y)
    return height


func click_both_sides(area: String, id: String) -> void:
    var seat: Node3D = stage.nodes[id]
    for slot in 2:
        await click_seat(area, seat, id, slot)
        var finish: Vector3 = seat.to_global(stage.seat_offset(id, null, slot))
        check(stage.sit == id and stage.player.position.distance_to(finish) < .001,
            "%s uses clicked seat %d on rotated furniture" % [id, slot + 1])
        var body: MeshInstance3D = stage.player._part.Body
        var hips := seat.to_local(body.global_position) + Vector3.UP * body.mesh.get_aabb().position.y
        var surface := cushion_height(seat, hips + Vector3.UP * .13)
        check(absf(hips.y - surface) < .018, "%s seat %d fits the surface" % [id, slot + 1])
        stage.stand(true)


func click_seat(area: String, seat: Node3D, id: String, slot: int) -> void:
    var start := seat.to_global(Vector3(0., 0., 3.3))
    stage.arrive(area, Vector2(start.x, start.z), seat.rotation.y)
    stage.frame_screens(seat.rotation.y + .58, seat.position + Vector3.UP * .54, 6., 39.)
    var cushion: Vector3 = stage.Seating.SURFACES[id][slot]
    var point: Vector2 = stage.camera.unproject_position(seat.to_global(cushion))
    check(stage.pick(point) == id, id + " cushion is under the pointer")
    await hit(point)
    await finish_approach()


func finish_approach() -> void:
    for tick in 300:
        stage.walk(STEP, Vector2.ZERO, false)
        stage.footpath.perform()
        if not stage.footpath.active and not stage._seating.moving: break
        if tick % 12 == 0: await process_frame


func share_sofa(area: String) -> void:
    var seat: Node3D = stage.nodes.sofa
    for occupied in 2:
        var visitor := sit_visitor(area, "seat_guest", occupied)
        var other := 1 - occupied
        var worker_position: Vector3 = visitor.actor.position
        stage.arrive(area, stage.seat_entry("sofa", other), seat.rotation.y)
        stage.frame_screens(seat.rotation.y, seat.position + Vector3.UP * .54, 6., 39.)
        var arm := Vector3(-.94 if occupied == 0 else .94, .66, .24)
        var click: Vector2 = stage.camera.unproject_position(seat.to_global(arm))
        check(stage.pick(click) == "sofa", "The occupied side is clickable beside the visitor")
        await hit(click)
        for tick in 85: stage.walk(STEP, Vector2.ZERO, false)
        var finish: Vector3 = seat.to_global(stage.seat_offset("sofa", null, other))
        check(stage.sit == "sofa" and stage.player.position.distance_to(finish) < .001,
            "An occupied cushion sends the player to the other side")
        check(visitor.work.props.seated and visitor.actor.position == worker_position
            and worker_position.distance_to(stage.player.position) > .8, "The visitor keeps their cushion")
        stage.stand()
        check(stage.seat_taken("sofa", other), "Keep the cushion occupied during the standing animation")
        for tick in 85: stage.walk(STEP, Vector2.ZERO, false)
        check(not stage.seat_taken("sofa", other), "Standing frees the cushion")
        stage.remove_visitor("seat_guest")


func sit_visitor(area: String, id: String, slot: int) -> Dictionary:
    var worker := Worker.new()
    var entry: Vector2 = stage.seat_entry("sofa", slot)
    var visitor: Dictionary = stage.add_visitor(id, "otter", entry)
    visitor.actor.position.y = stage.altitude(entry)
    visitor.work = worker
    worker.area = area
    worker.outing.seat = "sofa"
    worker.outing.seat_slot = slot
    worker.props._sit_on_island(stage, worker, visitor, true, 1.)
    return visitor


func check_sofa_availability(area: String) -> void:
    var seat: Node3D = stage.nodes.sofa
    var start := seat.to_global(Vector3(0., 0., 3.3))
    stage.arrive(area, Vector2(start.x, start.z), seat.rotation.y)
    game.use_world("sofa", true, 1)
    var visitor := sit_visitor(area, "late_guest", 1)
    check(stage.footpath.reserves_seat("sofa", 1) and not visitor.work.props.island_seat,
        "A visitor cannot take the cushion the player is walking to")
    stage.footpath.cancel()
    stage.remove_visitor("late_guest")
    var first := sit_visitor(area, "first_guest", 0)
    var second := sit_visitor(area, "second_guest", 1)
    game.use_world("sofa")
    check(first.work.props.seated and second.work.props.seated and not stage.sit and not stage.footpath.active,
        "A full sofa keeps both visitors seated and the player standing")
    stage.remove_visitor("first_guest")
    stage.remove_visitor("second_guest")


func click_side_view(area: String) -> void:
    var seat: Node3D = stage.nodes.sofa
    var start := seat.to_global(Vector3(0., 0., 3.3))
    stage.arrive(area, Vector2(start.x, start.z), seat.rotation.y)
    var side = game.modules.island_view
    side.surface = "editor"
    side._build(game.ui.play)
    side.panel.offset_right = 500.
    stage.work_view.clear()
    stage.frame_screens(seat.rotation.y + .58, seat.position + Vector3.UP * .54, 6., 39.)
    await process_frame
    await process_frame
    var cushion: Vector3 = stage.Seating.SURFACES.sofa[1]
    var preview: Vector2 = side.camera.unproject_position(seat.to_global(cushion))
    var local: Vector2 = preview * side.picture.size / Vector2(side.view.size)
    check(side._pick(local) == "sofa", "The right cushion is visible in the side view")
    await hit(side.picture.global_position + local)
    await finish_approach()
    var finish: Vector3 = seat.to_global(stage.seat_offset("sofa", null, 1))
    check(stage.sit == "sofa" and stage.player.position.distance_to(finish) < .001,
        "A click in the side view chooses the right cushion")
    stage.stand(true)
    side._clear()
    side.surface = ""


func switch_to_walking(area: String) -> void:
    var entry: Vector2 = stage.seat_entry("sofa")
    stage.arrive(area, entry, PI)
    stage.settle("sofa")
    for tick in 29: stage.walk(STEP, Vector2.ZERO, false)
    check(stage._seating.weight > .0 and stage._seating.weight < 1., "Interrupt the sit before it finishes")
    for tick in 55: stage.walk(STEP, Vector2.DOWN, false)
    check(not stage.sit and stage._seating.weight == 0. and db.player.distance_to(entry) > .2,
        "Directional input interrupts sitting and walks away")


func check_desk() -> void:
    stage.arrive("bay", Vector2(2., 5.3), 0.)
    stage.settle("shore_seat")
    for tick in 95: stage.walk(STEP, Vector2.ZERO, false)
    var desk = stage.player._desk
    check(stage.sit == "shore_seat" and desk.view and stage.player._work > .95,
        "The original writing desk can still pull in the occupied chair and type")
    if not desk.view: return
    var offset: Vector3 = stage.seat_offset("chair")
    var hips: Vector3 = desk.view.to_local(stage.player.global_position)
    check(hips.distance_to(offset) < .001, "The chair stays aligned to the hips as it slides to the desk")
    stage.stand()
    check(not desk.view, "Standing restores the original desk chair")


func open_desk_from_chair() -> void:
    stage.stand(true)
    var seat: Node3D = stage.nodes.shore_seat
    var side := seat.to_global(Vector3(-1.3, 0., .4))
    stage.arrive("bay", stage.free_spot("bay", Vector2(side.x, side.z)), 0.)
    game.use_world("shore_seat")
    await finish_approach()
    check(stage.sit == "shore_seat" and game.mode == "computer" and game.args.get("id") == "shore",
        "Sitting opens the linked computer menu")
    game.close_all()
    check(stage.sit == "shore_seat", "Closing the computer menu leaves the player seated")
    game.use_world("shore_seat")
    check(stage.sit.is_empty() and game.mode.is_empty(), "Standing does not reopen the computer menu")
    stage.stand(true)
    var chair: Dictionary = db.objects.shore_seat.duplicate(true)
    chair.erase("computer")
    check(db.change({"put": [chair]}).is_empty(), "Place a chair without a computer assignment")
    game.use_world("shore_seat")
    await finish_approach()
    check(stage.sit == "shore_seat" and game.mode == "computer" and game.args.get("id") == "shore",
        "Sitting in a placed chair opens the reachable computer in front of it")
    game.close_all()
    stage.stand(true)
    chair.yaw += PI
    check(db.change({"put": [chair]}).is_empty(), "Turn the chair away from the computer")
    game.use_world("shore_seat")
    await finish_approach()
    check(stage.sit == "shore_seat" and game.mode.is_empty(), "Sitting facing away leaves the computer closed")
