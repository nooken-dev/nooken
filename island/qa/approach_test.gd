extends "res://qa/ui_test.gd"
## Real input, native collision and the normal frame loop. No teleport or
## direct inventory writes between clicking an action and checking the result.

var stage
var path
var land := ""
var notices: Array[String] = []
var actions := 0


func _view(from: Vector2) -> void:
    stage.arrive(land, from, PI)
    stage.pitch = 42.
    stage.zoom = 13.
    stage.snap_view()


func _button(label: String) -> Button:
    for node in game.ui.overlay.find_children("*", "Button", true, false):
        if node.text == label and node.is_visible_in_tree():
            return node
    return null


func _choose(id: String, label: String) -> void:
    var at: Vector2 = stage.camera.unproject_position(stage.boxes[id].center)
    check(stage.pick(at) == id, "Object is visible under the pointer · " + id)
    await hit(at, MOUSE_BUTTON_RIGHT)
    await create_timer(.26).timeout
    var option := _button(label)
    check(game.mode == "item" and game.args.get("id") == id and option != null, "Inspect and choose " + label)
    if option:
        await click(option)


func _count() -> void:
    actions += 1


func exercise():
    await boot()
    game.force_input = true
    stage = game.stage
    path = stage.footpath
    path.blocked.connect(func(reason): notices.append(reason))
    land = "bay_" + db.native.uid()
    var put := [
        db.create("rock", "stone", Vector2(0,-2), .24, 0, land),
        db.create("rock", "next_stone", Vector2(3.8,-1), -.4, 0, land),
        db.create("fence", "rail_w", Vector2(-1,0), 0., 0, land),
        db.create("fence", "rail_e", Vector2(1,0), 0., 0, land),
        db.create("gate", "latch", Vector2(5,2), 0., 0, land),
        db.create("rock", "sealed", Vector2(-6,0), 0., 0, land),
        db.create("wall", "north", Vector2(-6,-1), 0., 0, land),
        db.create("gate", "south", Vector2(-6,1), 0., 0, land),
        db.create("wall", "west", Vector2(-7,0), PI*.5, 0, land),
        db.create("fence", "east", Vector2(-5,0), PI*.5, 0, land),
        db.create("case", "case_a", Vector2(6,-2), 0., 0, land),
        db.create("house", "turn_home", Vector2(-9,-8), -.75, 0, land),
    ]
    var problem: String = db.change({"islands":{land:{"name":"River stones", "style":"alpine"}}, "put":put})
    check(not problem, "Set up the rocks, fence and locked yard " + problem)
    if problem:
        await done()
        return
    _view(Vector2(0,4.2))
    await create_timer(.3).timeout
    var before: int = db.revision
    await _choose("stone", "Hold")
    check(path.approaching() and not game.mode and not db.hand and db.revision == before,
        "Hold starts a run and leaves the distant rock in place")
    var fastest := 0.
    var detour := 0.
    var safe := true
    var deadline := Time.get_ticks_msec() + 6500
    while path.active and Time.get_ticks_msec() < deadline:
        fastest = maxf(fastest, stage.velocity.length())
        detour = maxf(detour, absf(db.player.x))
        safe = safe and not db.hand and db.revision == before and db.native.can_stand(land, db.player, stage.RADIUS)
        await process_frame
    check(safe and fastest > 5. and detour > 2.32, "Run around the fence at full speed without clipping or picking up early")
    check(db.hand == "stone" and db.objects.stone.holder == "bag" and db.revision == before+1 and
        db.player.distance_to(Vector2(0,-2)) < 1.7, "Only pick up the rock on arrival, exactly once")
    if failures:
        await done()
        return
    _view(Vector2(3.8,4))
    await _choose("next_stone", "Pocket")
    check(path.approaching() and db.hand == "stone", "Run to a second rock with hands occupied")
    await keyboard(KEY_ESCAPE)
    check(not path.active and db.hand == "stone" and not db.objects.next_stone.holder, "Escape cancels the pending action first")
    await _choose("next_stone", "Pocket")
    await wait_for_walk()
    check(db.objects.next_stone.holder == "bag" and db.hand == "stone", "Pocket the second rock and keep the first in hand")
    game.equip("")
    _view(Vector2(5,6))
    var tap: Vector2 = stage.camera.unproject_position(stage.boxes.latch.center)
    await hit(tap)
    check(path.approaching() and not db.objects.latch.open, "Direct click queues a switch")
    stage.walk(.02, Vector2.LEFT, false)
    check(not path.active and not db.objects.latch.open, "Manual movement cancels the switch")
    game.mouse_id = "latch"
    await keyboard(KEY_E)
    check(path.approaching() and not db.objects.latch.open, "Keyboard interaction uses the same range check")
    await wait_for_walk()
    check(db.objects.latch.open, "Open the gate after approaching")
    await create_timer(.4).timeout
    game.use_world("latch")
    check(not db.objects.latch.open and not path.active, "An adjacent gate responds immediately")

    _view(Vector2(6,4))
    game.equip("pocket_usb")
    game.use_world("case_a")
    check(path.approaching() and db.hand == "pocket_usb", "Keep the drive in hand on the way to a case")
    await wait_for_walk()
    check(not db.hand and db.objects.pocket_usb.holder == "case_a", "Insert the drive on arrival")
    _view(Vector2(6,4))
    await _choose("case_a","Manage contents")
    check(path.approaching() and not game.mode, "The inspector waits before opening storage")
    await wait_for_walk()
    check(game.mode == "storage" and game.args.id == "case_a", "Open the chosen case beside Kitt")
    game.close_all()
    game.deliver("case_a","@drop",_count,Vector2(2,5))
    await create_timer(.2).timeout
    check(path.carried == "case_a" and stage.held == "case_a" and not stage.nodes.case_a.visible,
        "The second leg visibly carries the item")
    path.go(Vector2(7,2))
    await wait_for_walk()
    check(actions == 0 and not path.carried and stage.nodes.case_a.visible and db.objects.pocket_usb.holder == "case_a",
        "A new ground click cancels delivery and restores the whole case")

    _view(Vector2(-6,4))
    notices.clear()
    game.approach("sealed", _count)
    await wait_for_walk()
    check(actions == 0 and notices.size() == 1 and db.player.is_equal_approx(Vector2(-6,4)),
        "An enclosed target reports one failure without walking into a wall or acting")
    game.use_world("south")
    await wait_for_walk()
    game.approach("sealed", _count)
    await wait_for_walk()
    check(actions == 1 and db.player.y < 1.4, "A newly opened gate makes the same rock reachable")

    _view(Vector2(6,5))
    game.approach("case_a", _count)
    await create_timer(.2).timeout
    var shifted: Dictionary = db.objects.case_a.duplicate(true)
    shifted.x = 9.
    check(not db.change({"put":[shifted]}), "Move a destination mid-run")
    await wait_for_walk()
    check(actions == 2 and db.native.in_reach(land,db.player,"case_a",Vector2.ZERO), "Replan to the new location")
    _view(Vector2(6,5))
    game.approach("case_a", _count)
    await create_timer(.2).timeout
    check(not db.transfer("case_a","bag"), "Remove the destination before arrival")
    await wait_for_walk()
    check(actions == 2 and not path.active, "Discard a stale action if its target disappears")
    var house: Dictionary = db.objects.turn_home
    _view(Vector2(house.x,house.z) + Vector2(0,-4).rotated(-house.yaw))
    game.use_world("turn_home")
    check(path.approaching() and not game.busy, "Starting behind a house does not enter through its back wall")
    await wait_for_walk()
    check(game.busy and db.native.in_reach(land,db.player,"turn_home",Vector2.ZERO), "Arrive at the rotated front door")
    await create_timer(.85).timeout
    check(db.area == "turn_home", "Walk inside after reaching the entrance")
    if db.area == "turn_home":
        stage.arrive(db.area,Vector2(2,-2),0.)
        game.use_world("@exit")
        check(path.approaching() and not game.busy, "Run to the interior exit")
        await wait_for_walk()
        await create_timer(.85).timeout
        check(db.area == land, "Return outside through the door")
    await done()
