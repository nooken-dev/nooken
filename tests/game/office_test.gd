extends "res://qa/ui_test.gd"

const OfficeFixture := preload("res://qa/fixtures/office_location.gd")
## Click the actual location controls, walk to a door and a lift, customize a
## desk and reopen the same isolated profile. No player or hardware services.
const U := preload("res://ui/paint.gd")
const OFFICE := "nooken.office"
var DESK := OfficeFixture.furnishing("pc_1_desk")
var DOOR := OfficeFixture.furnishing("door_boardroom")
var _capture := false
var _saw_step := false
var _prepared_desk: Node3D
var _prepared_floor: MeshInstance3D
var _entered_early := false


func _settled() -> void:
    await wait_for_walk()
    var until := Time.get_ticks_msec() + 6000
    while game.busy and Time.get_ticks_msec() < until: await process_frame
    check(not game.busy, "The transition finishes")
    await create_timer(.25).timeout


func _press(parent: Node, key: String) -> bool:
    var button := parent.find_child(key, true, false) as Button
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false, "Missing location control " + key)
        return false
    var ancestor := button.get_parent()
    while ancestor:
        if ancestor is ScrollContainer: ancestor.ensure_control_visible(button)
        ancestor = ancestor.get_parent()
    await process_frame
    button = parent.find_child(key, true, false) as Button
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false, "Location control unavailable after layout " + key)
        return false
    await click(button)
    await create_timer(.28).timeout
    return true


func _open_locations(dock) -> bool:
    if not await _press(dock, "ReturnIsland"): return false
    if not await _press(dock, "DockAllLocations"): return false
    var current: String = game.locations.current().capitalize()
    var pill := dock.bar.find_child("ReturnIsland", true, false) as Button
    var art := pill.find_child(current + "Art", true, false) as TextureRect
    var row := game.ui.overlay.find_child("TravelRow_" + game.locations.current_instance(), true, false) as PanelContainer
    check(row and row.find_child("TravelCurrent", true, false) and art and game.mode == "islands",
        "The Travel window marks the current destination " + current)
    return true


func _choose(destination: String, enter := false) -> void:
    if game.feeds.nested:
        var dock = game.monitors.workspace.dock
        if not await _open_locations(dock): return
    else:
        await keyboard(KEY_T)
        await create_timer(.4).timeout
    var id := "bay" if destination == "Island" else OfficeFixture.destination()
    if not await _press(game.ui.overlay, "TravelDestination_" + id): return
    if enter: await _enter_door()
    await _settled()
    check(game.locations.current() == (OfficeFixture.kind() if destination == "Office" else destination.to_lower()), "Arrive via the location selector · " + destination)


func _screens() -> void:
    if not _capture: return
    var original := U.theme_mode(db.settings)
    var size := root.size
    for pixels in [Vector2i(1920, 1080), Vector2i(1000, 654)]:
        root.size = pixels
        await create_timer(.4).timeout
        for appearance in ["light","dark"]:
            U.apply_theme(appearance)
            for page in ["islands", "location_controls", "build_catalog", "build"]:
                game.open(page)
                await capture("office-%s-%s-%d" % [page, appearance, pixels.x])
                game.close_all()
                await create_timer(.25).timeout
    U.apply_theme(original)
    root.size = size
    await create_timer(.4).timeout


func _hide_ui() -> Array[CanvasLayer]:
    var layers: Array[CanvasLayer] = []
    for canvas: CanvasLayer in game.find_children("*", "CanvasLayer", true, false):
        if canvas.visible:
            layers.append(canvas)
            canvas.hide()
    return layers


func _scene(tag: String) -> void:
    if not _capture: return
    var layers := _hide_ui()
    await create_timer(.35).timeout
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    image.save_webp(OUT + "office-" + tag + ".webp", true, .91)
    for canvas: CanvasLayer in layers: canvas.show()


func _crossing(previous: String, area: String) -> void:
    var origin: String = db.location_of(previous)
    var destination: String = db.location_of(area)
    if origin == destination or "moon" in [origin, destination]: return
    var director = game.stage.travel_director
    if U.reduced_motion:
        check(not director and is_equal_approx(game.ui.fade.modulate.a, 1.), "Reduced motion uses a fade for the Office trip")
    else:
        var spell = game.plugins.plugin(OFFICE)._teleport
        check(director == spell and spell.visible and not game.stage.player.visible
            and is_zero_approx(game.ui.fade.modulate.a) and is_equal_approx(game.ui.play.modulate.a, 1.),
            "The avatar travels from %s to %s in the live view" % [origin, destination])


func _watch_departure(_dt: float) -> void:
    var stage = game.stage
    var incoming = stage._arrival_models
    if incoming and incoming.furnishings.nodes.has(DESK):
        _prepared_desk = incoming.furnishings.nodes[DESK]
    if incoming and incoming.floor: _prepared_floor = incoming.floor
    var spell = stage.travel_director
    if spell and stage.player.visible and db.area == "bay":
        var feet := Vector2(stage.player.position.x, stage.player.position.z)
        _saw_step = _saw_step or (spell._leaf.rotation.y > .65 and feet.distance_to(db.player) > .25)


func _enter_door() -> void:
    var stage = game.stage
    var spell = stage.travel_director
    if not spell: return
    var knob: Vector3 = spell.to_global(Vector3(.5,.90,0.))
    await hit(stage.camera.unproject_position(knob), MOUSE_BUTTON_LEFT, true)
    _entered_early = spell._requested and (spell._crossing or spell._elapsed < spell.AUTO_ENTER_SECONDS)


func _film_teleport() -> void:
    DirAccess.make_dir_recursive_absolute(OUT)
    var layers := _hide_ui()
    for destination: String in [OfficeFixture.destination(), "island"]:
        await create_timer(1.3).timeout
        var origin: String = game.locations.current()
        game.locations.choose(destination)
        var frame := 0
        while game.busy and frame < 180:
            await RenderingServer.frame_post_draw
            if not game.busy: break
            var path := OUT + "teleport-%s-%s-%03d.jpg" % [origin, destination, frame]
            var error := root.get_texture().get_image().save_jpg(path, .94)
            if error != OK:
                check(false, "Record " + path)
                break
            frame += 1
            await process_frame
        check(frame > 0 and game.locations.current() == destination and not game.busy, "Record the spell to " + destination)
    for canvas in layers: canvas.show()


func _door() -> void:
    var stage = game.stage
    stage.arrive(db.area, Vector2(9, -.3), PI)
    await create_timer(.22).timeout
    var threshold := Vector2(9, -4)
    check(not db.native.can_stand(db.area, threshold, stage.RADIUS), "The closed door blocks passage")
    var at: Vector2 = stage.camera.unproject_position(stage.boxes[DOOR].center)
    check(stage.nodes[DOOR].has_node("RoomSign") and stage.pick(at) == DOOR and game.label_for(DOOR) == "Open",
        "Pick the signed boardroom door")
    for part: String in ["Craft", "Left0", "Left1", "Left2", "Right0", "Right1", "Right2"]:
        var mesh := stage.nodes[DOOR].get_node(part) as MeshInstance3D
        var minimum = mesh.get_instance_shader_parameter(&"underpaint_floor")
        check(minimum != null and is_equal_approx(float(minimum), .20), "Bound MSAA door shading on " + part)
    await hit(at)
    await _settled()
    check(db.objects[DOOR].open and db.native.can_stand(db.area, threshold, stage.RADIUS), "Click, walk up and open the door")
    stage.footpath.go(Vector2(9, -5.1))
    await wait_for_walk()
    check(db.player.y < -4.5, "Walk through the opening")
    game.use_world(DOOR)
    await _settled()
    check(not db.objects[DOOR].open and not db.native.can_stand(db.area, threshold, stage.RADIUS),
        "The same door closes and blocks the walk path again")
    game.use_world(DOOR)
    await _settled()
    check(game.label_for(DOOR) == "Close", "Open from the other side")


func _kitchen_back() -> void:
    var stage = game.stage
    for id: String in stage.nodes:
        if db.objects[id].kind != "office_kitchen": continue
        var mesh: Mesh = stage.nodes[id].get_node("Craft").mesh
        var rear := mesh.get_aabb().position.z
        var arrays := mesh.surface_get_arrays(0)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
        var paint: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
        var rear_finishes := {}
        for i in vertices.size():
            if is_equal_approx(vertices[i].z, rear) and is_equal_approx(normals[i].z, -1.):
                rear_finishes[paint[i]] = true
        check(rear_finishes.size() == 1, "The kitchenette backing is the only surface on its rear plane")
        return
    check(false, "The reception kitchenette is present")


func exercise() -> void:
    _capture = DisplayServer.get_name() != "headless" and "--capture-office" in OS.get_cmdline_user_args()
    var path := profile_root().path_join("office-%d" % Time.get_ticks_usec())
    await boot(path)
    game.force_input = true
    game.stage.area_changed.connect(_crossing)
    if DisplayServer.get_name() != "headless" and "--film-teleport" in OS.get_cmdline_user_args():
        await _film_teleport()
        await done()
        return
    var places: Array = game.locations.options()
    var expected := ["island", OfficeFixture.kind()]
    if game.plugins.plugin("nooken.moon"): expected.append("moon")
    var kinds: Array = places.map(func(p): return p.id)
    check(kinds.front() == "island" and kinds.size() == expected.size()
        and expected.all(func(id): return id in kinds) and db.area == "bay", "Island is first and selected")
    check(not game.stage.nodes.has(DESK) and db.objects[DESK].area != "bay",
        "Office furniture stays off the island")
    # Compare the durable representations, including native float precision.
    var saved := path.path_join("island.json")
    var original: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saved))
    var start: Vector2 = db.player
    var avatar: Node3D = game.stage.player
    game.tick.connect(_watch_departure)
    await _choose("Office", true)
    game.tick.disconnect(_watch_departure)
    check(_saw_step and game.stage.player == avatar and avatar.visible and avatar.scale.is_equal_approx(Vector3.ONE),
        "The same avatar walks through the open door at its standing scale")
    check(_entered_early, "Click the door to enter before automatic travel")
    check(is_instance_valid(_prepared_desk) and game.stage.nodes.get(DESK) == _prepared_desk and game.stage.boxes.has(DESK),
        "The decorated desk and its picking bounds are ready before arrival")
    if db.area != OfficeFixture.floor(OfficeFixture.RECEPTION):
        check(false, "Office opens at reception")
        await done()
        return
    if game.feeds.nested and await _open_locations(game.monitors.workspace.dock):
        await keyboard(KEY_ESCAPE)
        check(not game.monitors.workspace.dock.menu and db.area == OfficeFixture.floor(OfficeFixture.RECEPTION), "Dismiss the picker without leaving Office")
    var stage = game.stage
    check(stage.nodes.has(OfficeFixture.furnishing("reception")) and not stage.bay.visible and stage.room_shell.has_node("OfficeSlab"),
        "The furnished office replaces the island scenery")
    for kind in ["office_toilet", "office_sink", "office_elevator", "office_chair", "office_desk", "office_copier"]:
        check(stage.nodes.keys().any(func(id): return db.objects[id].kind == kind), "Rendered " + kind)
    check(not stage.nodes.keys().any(func(id): return db.catalog[db.objects[id].kind].get("yard", false)),
        "No outdoor-only assets in the office")
    _kitchen_back()
    await _scene("reception")
    await _screens()
    await _door()
    stage.arrive(db.area, Vector2(0, 2.5), PI)
    await _scene("workstations")
    game.use_world(OfficeFixture.furnishing("pc_1_seat"))
    await _settled()
    check(stage.sit == OfficeFixture.furnishing("pc_1_seat"), "Approach and sit in the task chair")
    game.tick.connect(_watch_departure)
    game.locations.choose("island")
    check(stage.sit.is_empty() and is_zero_approx(stage.player._sit), "The avatar stands as the spell starts from a chair")
    var step := InputEventKey.new()
    step.keycode = KEY_UP
    step.physical_keycode = KEY_UP
    step.pressed = true
    Input.parse_input_event(step)
    await create_timer(.16).timeout
    step.pressed = false
    Input.parse_input_event(step)
    check(stage.travel_director and stage.travel_director._requested, "Walking toward the door starts entry")
    await _settled()
    game.tick.disconnect(_watch_departure)
    check(is_instance_valid(_prepared_floor) and _prepared_floor == stage.ground,
        "The Island reuses the floor built during departure")
    await _choose("Office")
    game.use_world(OfficeFixture.furnishing("pc_1"))
    check(game.mode == "computer" and game.args.id == OfficeFixture.furnishing("pc_1"), "Open a real work computer")
    game.close_all()
    await keyboard(KEY_B)
    await create_timer(.32).timeout
    var desk: Dictionary = db.objects[DESK].duplicate(true)
    desk.style = 5
    check(game.builder.commit({"put":[desk]}) and db.objects[DESK].style == 5, "Repaint the desk in Builder")
    game.builder.history(true)
    check(db.objects[DESK].style != 5, "Undo in the current location")
    game.builder.history(false)
    game.close_all()
    stage.arrive(db.area, Vector2(0., 9.), PI)
    game.use_world(OfficeFixture.furnishing("lift_west"))
    await _settled()
    check(db.area == OfficeFixture.floor(OfficeFixture.STUDIO) and stage.nodes.has(OfficeFixture.furnishing("gallery", OfficeFixture.STUDIO)) and not stage.nodes.has(DESK),
        "A working elevator takes the player upstairs")
    if db.area != OfficeFixture.floor(OfficeFixture.STUDIO):
        await done()
        return
    var landing: Vector2 = db.player
    check(landing.distance_to(Vector2(-4, 9.18)) < .12, "Arrive outside the matching elevator")
    check(is_equal_approx(stage.nodes[OfficeFixture.furnishing("lift_west", OfficeFixture.STUDIO)].get_node("Left").position.x, -.375), "Cab doors close after arrival")
    await _scene("studio")
    var count: int = db.objects.size()
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await boot(path)
    game.force_input = true
    game.stage.area_changed.connect(_crossing)
    check(db.area == OfficeFixture.floor(OfficeFixture.STUDIO) and db.player.distance_to(landing) < .1, "Restart on the saved floor")
    check(db.objects.size() == count and db.objects[DOOR].open and db.objects[DESK].style == 5,
        "Restore door state and edits without reseeding")
    game.use_world(OfficeFixture.furnishing("lift_west", OfficeFixture.STUDIO))
    await _settled()
    check(db.area == OfficeFixture.floor(OfficeFixture.RECEPTION), "Ride back down")
    await keyboard(KEY_T)
    await create_timer(.38).timeout
    if await _press(game.ui.overlay, "TravelDestination_bay"):
        await _settled()
    check(db.area == "bay" and db.player.distance_to(start) < .12 and game.stage.bay.visible, "Travel restores the island position")
    var restored: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(saved))
    check(original.objects.keys().all(func(id):
        return original.objects[id].area != "bay" or restored.objects.get(id) == original.objects[id]),
        "Every original island object is intact")
    check(restored.tiles == original.tiles and restored.islands == original.islands, "Saved terrain and islands are unchanged")
    await _choose("Office")
    check(db.objects.size() == count and db.objects[DOOR].open, "Revisiting does not reset the office")
    await keyboard(KEY_T)
    await create_timer(.38).timeout
    if not await _press(game.ui.overlay, "TravelDestination_" + OfficeFixture.destination()): return
    if await _press(game.ui.overlay, "OfficeLobby2"): await _settled()
    check(db.area == OfficeFixture.floor(OfficeFixture.STUDIO) and db.player.distance_to(Vector2(0, 9)) < .12,
        "The office directory reaches the studio lobby")
    await keyboard(KEY_T)
    await create_timer(.38).timeout
    if not await _press(game.ui.overlay, "TravelDestination_" + OfficeFixture.destination()): return
    if await _press(game.ui.overlay, "OfficeLobby1"): await _settled()
    check(db.area == OfficeFixture.floor(OfficeFixture.RECEPTION), "The office directory returns to reception")
    game.use_world("@exit")
    await _settled()
    check(db.area == "bay", "The lobby exit returns to Island")
    check(not game.stage.travel_director and not game.plugins.plugin(OFFICE)._teleport.visible
        and game.stage.player.visible and game.stage.player.scale.is_equal_approx(Vector3.ONE),
        "Clear the spell and restore the avatar after arrival")
    db.settings.reduced_motion = true
    game.apply_settings()
    await _choose("Office")
    await process_frame
    var view = game.stage.room_shell.get_node("OfficeSlab/OfficeView")
    check(view._cloth.get_shader_parameter("still") == true and view._city.get_shader_parameter("still") == true,
        "Reduced motion stills the curtains and waterfront on arrival")
    db.settings.reduced_motion = false
    game.apply_settings()
    await process_frame
    await process_frame
    check(view._cloth.get_shader_parameter("still") == false and view._city.get_shader_parameter("still") == false,
        "Curtains and waterfront resume without leaving Office")
    await done()
