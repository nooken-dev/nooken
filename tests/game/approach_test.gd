extends "res://qa/ui_test.gd"
## Real input, native collision and the normal frame loop. No teleport or
## direct inventory writes between clicking an action and checking the result.

const U := preload("res://ui/paint.gd")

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
    if game.mode=="storage":
        var details := game.ui.overlay.find_child("StorageDetails",true,false) as Button
        check(details != null, "Storage offers item details")
        if not details: return
        await click(details)
        await create_timer(.26).timeout
    var option := _button(label)
    check(game.mode == "item" and game.args.get("id") == id and option != null, "Inspect and choose " + label)
    if option:
        await click(option)


func _count() -> void:
    actions += 1


func _orbit_over(at: Vector2) -> void:
    # Return to the starting pixel to catch menus opened on release.
    for down in [true, false]:
        var button := InputEventMouseButton.new()
        button.position = at
        button.button_index = MOUSE_BUTTON_RIGHT
        button.pressed = down
        root.push_input(button, true)
        if not down: break
        for delta in [Vector2(18,0), Vector2(-18,0)]:
            var motion := InputEventMouseMotion.new()
            motion.position = at + Vector2(maxf(0., delta.x), 0.)
            motion.relative = delta
            motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
            root.push_input(motion, true)
    await process_frame
    check(not game.mode and not game.moving_view, "Orbiting back over a prop leaves its menu closed")


func _context_popup(id: String, storage:=false) -> void:
    var old_size := root.size
    var page:="storage" if storage else "item"
    for size in [Vector2i(1920,1080), Vector2i(1000,654)]:
        root.size = size
        await process_frame
        for appearance in ["light", "dark"]:
            U.apply_theme(appearance)
            var point: Vector2 = stage.camera.unproject_position(stage.boxes[id].center)
            await hit(point, MOUSE_BUTTON_RIGHT)
            var popup := game.ui.overlay.find_child("StorageWindow" if storage else "ItemDetails", true, false) as PanelContainer
            check(game.mode == page and game.args.get("id") == id and popup != null
                and not game.ui.overlay.find_child("MenuRail", true, false),
                "Right-click opens a standalone %s window at %s in %s appearance" % [page, size, appearance])
            if popup:
                var bounds := popup.get_global_rect()
                var viewport := root.get_visible_rect()
                check(viewport.encloses(bounds) and bounds.get_center().distance_to(viewport.get_center()) < 1.,
                    "The item window fits in the center of the viewport")
                var close := popup.find_child("WindowClose", true, false) as Button
                check(close and close.has_focus(), "The item window opens with Close focused")
                await keyboard(KEY_TAB, false, true)
                var focus := root.gui_get_focus_owner()
                check(game.mode == page and focus and focus != close and popup.is_ancestor_of(focus),
                    "Shift + Tab wraps to the last action")
                await keyboard(KEY_TAB)
                check(game.mode == page and close and close.has_focus(), "Tab wraps to Close")
                if DisplayServer.get_name() != "headless" and "--capture-item-details" in OS.get_cmdline_user_args():
                    await capture("%s-window-%d-%s" % [page, root.size.x, appearance])
            await keyboard(KEY_ESCAPE)
            check(not game.mode, "Escape closes the item window")
    U.apply_theme(U.theme_mode(db.settings))
    root.size = old_size
    await process_frame


func _side_view() -> void:
    var side = game.modules.island_view
    side.surface = "editor"
    side._build(game.ui.play)
    side.panel.offset_right = 500.
    stage.work_view.yaw = 0.
    stage.snap_view()
    await create_timer(.2).timeout
    var point: Vector2 = side.camera.unproject_position(stage.boxes.paradise.center) * side.picture.size / Vector2(side.view.size)
    check(side._pick(point) == "paradise", "The same plant is visible in the smaller island view")
    point += side.picture.global_position
    await hit(point)
    check(not game.mode and not path.active, "Left-click in the side view leaves a decoration alone")
    await _orbit_over(point)
    await hit(point, MOUSE_BUTTON_RIGHT)
    check(game.mode == "item" and game.args.get("id") == "paradise" and game.ui.overlay.find_child("ItemDetails", true, false),
        "Right-click in the side view opens the standalone item window")
    game.close_all()


func exercise():
    await boot()
    # Leave room for the two stones in the pickup checks below.
    prepare_pockets([], 8)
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
        db.create("floor_plant", "paradise", Vector2(9,3), 0., 0, land),
        db.create("plant", "palm", Vector2(11,3), 0., 0, land),
        db.create("house", "turn_home", Vector2(-9,-8), -.75, 0, land),
    ]
    var problem: String = db.change({"islands":{land:{"name":"River stones", "style":"alpine"}}, "put":put})
    check(not problem, "Set up the rocks, fence and locked yard " + problem)
    if problem:
        await done()
        return
    _view(Vector2(9,4.1))
    await create_timer(.3).timeout
    for id in ["paradise", "palm"]:
        var at: Vector2 = stage.camera.unproject_position(stage.boxes[id].center)
        check(stage.pick(at) == id, "Pick the " + db.title(id))
        await hit(at)
        check(not game.mode and not path.active and not game.carry.source,
            "Left-click leaves " + db.title(id) + " alone without a menu or a pending walk")
        if game.mode: game.close_all()
        path.cancel()
        await hit(at, MOUSE_BUTTON_RIGHT)
        check(game.mode == "item" and game.args.get("id") == id and not path.active,
            "Right-click opens the actions for " + db.title(id))
        game.close_all()
    await _context_popup("paradise")
    game.mouse_id = "paradise"
    await keyboard(KEY_F)
    check(game.mode == "item" and game.args.get("id") == "paradise" and game.ui.overlay.find_child("ItemDetails", true, false),
        "The inspect shortcut also opens the standalone item window")
    game.close_all()
    await _orbit_over(stage.camera.unproject_position(stage.boxes.paradise.center))
    await _side_view()
    _view(Vector2(0,4.2))
    await create_timer(.3).timeout
    var before: int = db.revision
    await hit(stage.camera.unproject_position(stage.boxes.stone.center))
    check(not path.active and not game.mode, "Clicking a distant decoration never queues a delayed menu")
    path.cancel()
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
    await _context_popup("case_a",true)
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
