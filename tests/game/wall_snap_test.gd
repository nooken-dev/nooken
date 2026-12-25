extends "res://qa/ui_test.gd"
## Exercise the Builder preview and save the same transform through placement.

func preview_floor(at: Vector2) -> Vector2:
    var pointer: Vector2 = game.stage.camera.unproject_position(Vector3(at.x, 0., at.y))
    game.builder.motion(pointer)
    return pointer

func exercise():
    await boot()
    var b = game.builder
    var s = game.stage
    var land: String = "bay_" + db.native.uid()
    var panels := [
        db.create("wall", "snap_panel", Vector2(1., -2.), 0., 0, land),
        db.create("window", "snap_window", Vector2(3., -2.), 0., 0, land),
        db.create("door", "snap_door", Vector2(-1., -2.), 0., 0, land),
        db.create("house", "snap_home", Vector2(8., -6.), 0., 0, land),
    ]
    check(not db.change({"islands": {land: {"name": "Wall placement", "style": "bay"}}, "put": panels}),
        "Set up a wall, window, doorway and unfurnished cottage")
    s.arrive(land, Vector2(0., 2.), 0.)
    game.open("build", {"kind": "shelf"})
    s.plan_center = Vector2(1., -2.)
    s.plan_pitch = 66.
    s.snap_view()
    await create_timer(.28).timeout

    var point := preview_floor(Vector2(1.12, -1.5))
    var pose: Dictionary = b.patch.put[0].duplicate()
    check(not b.reason and is_zero_approx(pose.yaw) and is_equal_approx(pose.x, 1.)
        and is_equal_approx(pose.z, -1.62), "The shelf uses the grid along the wall and faces out")
    check(is_equal_approx(b.supports[0].position.z, pose.z)
        and game.build_ui.hint.text.contains("Snapped to wall"), "The visible preview shows the snapped pose")

    var alt := InputEventKey.new()
    alt.keycode = KEY_ALT
    alt.pressed = true
    Input.parse_input_event(alt)
    await process_frame
    b.motion(point)
    check(is_equal_approx(b.patch.put[0].z, -1.5), "Alt temporarily gives free floor placement")
    alt = alt.duplicate()
    alt.pressed = false
    Input.parse_input_event(alt)
    await process_frame
    b.motion(point)
    check(b.patch.put[0] == pose, "Releasing Alt restores the snapped preview")
    b.down(point)
    check(db.objects.get(pose.id) == pose, "Placement saves the preview transform")
    b.history(true)
    check(not db.objects.has(pose.id), "Undo removes the snapped shelf")

    b.choose("shelf")
    preview_floor(Vector2(2.03, -2.5))
    pose = b.patch.put[0]
    check(not b.reason and cos(pose.yaw) < -.999 and is_equal_approx(pose.z, -2.38)
        and is_equal_approx(pose.x, 2.), "The opposite face of a panel run turns the shelf around")
    check(game.build_ui.rotation_readout.text == "-180°", "Builder displays the angle of the snapped preview")
    preview_floor(Vector2(3.25, -3.))
    check(is_zero_approx(b.patch.put[0].yaw), "Floor placement away from the wall keeps its original angle")
    preview_floor(Vector2(-1., -1.5))
    check(not b._wall_pose and is_equal_approx(b.patch.put[0].z, -1.5), "A doorway does not attract furniture")
    point = preview_floor(Vector2(1.1, -2.5))
    b.rotate()
    b.motion(point)
    check(not b._wall_pose and is_equal_approx(b.patch.put[0].yaw, -PI * .5), "Rotate starts from the shown angle and overrides alignment")
    game.close_all()

    s.arrive("snap_home", Vector2.ZERO, 0.)
    game.open("build", {"kind": "shelf"})
    var half: Vector2 = db.dimensions(db.area)
    s.plan_center = Vector2(half.x - 1.8, -2.)
    s.orbit = -PI * .5
    s.snap_view()
    await create_timer(.28).timeout
    point = preview_floor(Vector2(half.x - .55, -2.37))
    pose = b.patch.put[0].duplicate()
    check(not b.reason and is_equal_approx(pose.yaw, -PI * .5) and is_equal_approx(pose.z, -2.25)
        and pose.x + .275 < half.x, "The cottage wall faces the shelf into the room with clearance")
    b.down(point)
    check(db.objects.get(pose.id) == pose, "The cottage shelf keeps the snapped orientation on placement")
    b.selected = [pose.id]
    b.moving()
    point = preview_floor(Vector2(half.x - .65, -3.18))
    b.down(point)
    check(is_equal_approx(db.objects[pose.id].yaw, pose.yaw)
        and is_equal_approx(db.objects[pose.id].z, -3.25), "Moving a saved shelf also follows the wall")
    game.close_all()
    await done()
