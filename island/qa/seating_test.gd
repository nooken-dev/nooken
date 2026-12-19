extends "res://qa/ui_test.gd"
## Run with --headless --script res://qa/seating_test.gd.
const STEP := 1. / 60.
const KINDS := ["sofa", "chair", "desk_chair", "garden_bench", "bed"]
var stage


func exercise():
    await boot()
    game.set_process(false)
    stage = game.stage
    var area: String = "bay_" + db.native.uid()
    var items := []
    for i in KINDS.size():
        items.append(db.create(KINDS[i], KINDS[i], Vector2(-8. + 4. * i, 2.), .61 * i, i, area))
    var issue: String = db.change({"islands":{area:{"name":"Seat test", "style":"coral"}}, "put":items})
    check(issue.is_empty(), "Place all five seat types " + issue)
    if issue.is_empty():
        for id in KINDS:
            await sit_and_stand(area, id)
        await switch_to_walking(area)
        check_desk()
    await done()


func sit_and_stand(area: String, id: String) -> void:
    if db.area != area:
        stage.arrive(area, Vector2(0., 5.), 0.)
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
