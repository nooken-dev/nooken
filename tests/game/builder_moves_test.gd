extends "res://qa/strokes_test.gd"
## Builder edits stay atomic when changing supports, crossing the UI,
## or taking an entire cottage and its flooring out of the world.

class CountedBuilder extends "res://runtime/build.gd":
    var placements := 0

    func placement(p: Vector2, mouse: Variant = null, fine := false) -> Dictionary:
        placements += 1
        return super.placement(p, mouse, fine)

class CountedState extends "res://runtime/state.gd":
    var mount_queries := 0
    var content_queries := 0

    func mounted(on: String) -> Array:
        mount_queries += 1
        return super.mounted(on)

    func mounted_by_support(ids: Array) -> Dictionary:
        if ids.size() > 1: mount_queries += 1
        return super.mounted_by_support(ids)

    func inside(holder: String) -> Array:
        content_queries += 1
        return super.inside(holder)

    func contents_by_holder(ids: Array) -> Dictionary:
        if ids: content_queries += 1
        return super.contents_by_holder(ids)

func exercise():
    await boot("", func(app):
        app.db = CountedState.new()
        app.builder.lines.free()
        app.builder.ghosts.free()
        app.builder.free()
        app.builder = CountedBuilder.new())
    b=game.builder
    stage=game.stage
    var land="bay_"+db.native.uid()
    check(not db.change({"islands":{land:{"name":"Bluebell","style":"bay"}}}),"An empty island to build on")
    stage.arrive(land,Vector2(0.,4.),PI)
    var source=db.create("display_rack","rack",Vector2(-2.,-.5),PI*.5)
    var target=db.create("display_rack","dest",Vector2(2.,-.5))
    var left=db.create("usb","left",Vector2(-.32,0.),0.,1)
    var right=db.create("usb","right",Vector2(.32,0.),PI,4)
    for item in [left,right]:
        item.on="rack"
        item.y=1.74
    var home=db.create("house","studio",Vector2(9.,-6.))
    var other=db.create("house","studio_two",Vector2(-9.,-6.))
    var floor_tile={"kind":"floor","style":2}
    var ground=land+":0:0"
    var tiles={"studio:0:0":floor_tile,"studio:-1:0":floor_tile,"studio_two:0:0":floor_tile,ground:floor_tile}
    var error=db.change({"put":[source,target,left,right,home,other],"tiles":tiles})
    check(not error,"Furnished display and cottages "+error)
    if error:
        await done()
        return
    game.open("build")
    stage.plan_center=Vector2.ZERO
    stage.plan_pitch=56.
    stage.snap_view()
    await create_timer(.35).timeout
    grouped_mounts()
    group_preview()
    await selection_finishes()
    await group_tray()
    await localized_tray_hints()
    await display_moves()
    remove_cottage(tiles)
    await cancel_brush(ground)
    await visible_mounts()
    game.close_all()
    await done()

func grouped_mounts() -> void:
    var shelf: Dictionary = db.create("shelf", "preview_shelf", Vector2(0., -4.))
    var frame: Dictionary = db.create("frame", "preview_frame", Vector2(-.41, 0.))
    frame.on = "dest"
    frame.y = db.catalog.display_rack.shelves.levels[2]
    var first: Dictionary = db.at_slot(db.create("usb", "first_stick"), shelf.id, 2)
    var last: Dictionary = db.at_slot(db.create("usb", "last_stick"), shelf.id, 5)
    # Rebuild left after right on stage, without changing their order in the save.
    var problem: String = db.change({"put":[shelf, last, frame, first, db.objects.left]}, true)
    check(not problem, "Set up two mounted displays and an occupied shelf " + problem)
    if problem: return
    var revision: int = db.revision
    var history_size: int = db.undo_stack.size()
    var siblings := ["left", "right"]
    var pieces := ["dest", frame.id, shelf.id, "rack"] + siblings
    var studio_visible: bool = stage.nodes.studio.visible
    b.selected = ["right", "dest", frame.id, shelf.id, "left", "rack", "dest"]
    var before: int = db.mount_queries
    b.moving()
    check(db.mount_queries == before + 1 and b.selected == ["dest", shelf.id, "rack"]
        and stage.carried_by_builder.keys() == pieces and pieces.all(func(id): return not stage.nodes[id].visible)
        and stage.nodes.studio.visible == studio_visible,
        "Carry each root in selection order followed by its direct mounts in save order")
    var stored_before: int = db.content_queries
    b.motion(screen(2., -.25))
    check(not b.reason and b.ghosts.visible and b.supports.size() == 3
        and db.mount_queries == before + 2 and db.content_queries == stored_before + 1,
        "Build all ghost models with one query each for mounts and stored contents")
    if b.supports.size() == 3:
        var rack: Node3D = b.supports[2]
        check(b.supports[0].get_child_count() == 3 and rack.get_child_count() == 4,
            "Only the owning display includes each mounted model")
        for i in siblings.size():
            var item: Dictionary = db.objects[siblings[i]]
            var pose := Transform3D(Basis(Vector3.UP, item.yaw), Vector3(item.x, item.y, item.z))
            var mounted: Node3D = rack.get_child(i + 1) if rack.get_child_count() > i + 1 else null
            check(mounted and mounted.transform.is_equal_approx(pose),
                "Preserve the local pose and order of " + item.id)
        var miniatures := []
        for model in b.supports[1].get_child(0).get_children():
            if model.has_meta(&"stored_id"): miniatures.append(model.get_meta(&"stored_id"))
        check(miniatures == [first.id, last.id], "Show stored items in slot order across gaps")
    b.reset()
    check(db.mount_queries == before + 3, "Pickup, first ghost and cancel each query mounts once")
    check(pieces.all(func(id): return stage.nodes[id].visible) and stage.nodes.studio.visible == studio_visible
        and not stage.carried_by_builder and not b.ghosts.get_child_count() and not b.supports and not b.overlays
        and db.revision == revision and db.undo_stack.size() == history_size,
        "Cancel restores the entire selection and leaves the save and history alone")
    b.history(true)
    check(not db.objects.has(frame.id) and not db.objects.has(shelf.id), "Undo the fixture after cancel")

func group_preview() -> void:
    b.selected = ["rack", "dest"]
    b.moving()
    var messages := []
    var record := func(text: String, valid: bool): messages.append([text, valid])
    b.feedback.connect(record)
    var point := screen(.1, 0.)
    var before: int = b.placements
    var stored_before: int = db.content_queries
    b.motion(screen(0., 0.))
    b.motion(point)
    check(b.placements == before + 1 and messages.size() == 1 and not b.reason
        and b.cursor.distance_to(Vector2(.1, 0.)) < .001 and b.patch.put[1].x == 4.,
        "Sub-cell motion tracks the pointer without rebuilding an unchanged group")
    check(b.supports[1].get_child_count() == 2 and db.content_queries == stored_before,
        "After undo the racks carry only USB drives and need no storage lookup")
    var valid_ink: Color = b.overlays[0].material_override.get_shader_parameter("ink")
    b.base[1].style = 4
    b.motion(point)
    check(b.patch.put[1].style == 4 and db.objects.dest.style == 0 and messages.size() == 2,
        "Changing a held piece in place refreshes the preview without editing the island")
    b.base[1].slot = 1
    b.motion(point)
    check(b.patch.put[1].slot == 0 and messages.size() == 2,
        "A pocket slot discarded by placement does not trigger duplicate feedback")
    b.cycle_grid()
    b.motion(point)
    check(is_equal_approx(b.patch.put[0].x, .1), "The finer grid snaps the same pointer again")
    b.step_index = 1
    b.set_grid(false)
    b.drag_offset = Vector2(.25, 0.)
    b.motion(point)
    check(b.patch.put[0].x == .25 and b.supports[1].position.x == 4.25,
        "The drag offset moves both ghosts to the next cell")
    b.fingerprint = ""
    messages.clear()
    b.motion(point)
    check(messages.size() == 1, "Refreshing the controls repopulates feedback in the same cell")
    b.motion(point, true)
    check(not b.ghosts.visible and not b.patch and messages.back() == ["", true],
        "Leaving the canvas clears the group preview")
    b.motion(point)
    check(b.ghosts.visible and b.patch.put[0].x == .25 and messages.size() == 3,
        "Returning to the same cell restores the group preview")

    var block: Dictionary = db.create("chair", "obstacle", Vector2(.25, 0.))
    check(not db.change({"put":[block]}), "Occupy the preview cell during a group move")
    var revision: int = db.revision
    before = b.placements
    b.motion(point)
    var issue: String = b.reason
    b.down(point)
    check(issue and b.reason == issue and messages.back() == [issue, false]
        and b.overlays[0].material_override.get_shader_parameter("ink") != valid_ink
        and db.revision == revision and b.placements == before + 1,
        "A changed island rejects the move and repeated samples retain the invalid preview")
    check(not db.change({"remove":["obstacle"]}), "Clear the preview cell")
    b.motion(point)
    check(not b.reason and b.overlays[0].material_override.get_shader_parameter("ink") == valid_ink,
        "The next island change restores the valid group tint")
    b.rotate()
    b.motion(point)
    var shown: Array = b.patch.put.duplicate(true)
    b.down(point)
    check(is_equal_approx(shown[1].z, -4.) and db.objects.rack == shown[0] and db.objects.dest == shown[1]
        and b.mode == "select" and not stage.carried_by_builder, "Commit the rotated preview as a group")
    b.feedback.disconnect(record)
    b.history(true)

func selection_finishes() -> void:
    var note: Dictionary = db.create("paper","finish_note",Vector2(4.,2.))
    check(not db.change({"put":[note]}),"Place a file beside the furniture")
    var furniture := ["rack","dest","left","right","studio","studio_two"]
    var before := {}
    for id: String in furniture: before[id] = db.objects[id].duplicate(true)
    var other: Dictionary = db.objects.shore.duplicate(true)
    db.settings.debug_log = {"minimized":true,"dock":[.96,.17]}
    var diagnostics = game.modules.debug_console
    diagnostics._activate(true)
    b.choose("paint")
    await process_frame
    await keyboard(KEY_A,true)
    check(b.mode == "select" and b.selected.size() == 5
        and b.selected.has("finish_note") and not b.selected.has("shore"),
        "Ctrl + A selects placed pieces only on the current island, including outside the camera view")
    var selection := game.ui.action.find_child("BuilderSelection",true,false) as Control
    var badge := game.ui.screen.find_child("DebugBadge",true,false) as Control
    check(selection and badge and badge.is_visible_in_tree()
        and not selection.get_global_rect().intersects(badge.get_global_rect()),
        "A docked log badge beside Builder leaves the selection panel clear")
    var swatch := game.ui.action.find_child("BuilderFinish4",true,false) as Button
    check(swatch != null and swatch.is_visible_in_tree(),"Builder selection offers a shared finish")
    if not swatch: return
    var revision: int = db.revision
    await click(swatch)
    for id: String in furniture:
        var expected: Dictionary = before[id].merged({"style":3},true)
        check(db.objects[id] == expected,"Repaint %s in place" % id)
    check(db.revision == revision + 1 and db.objects.finish_note == note and db.objects.shore == other,
        "One saved edit skips files and other areas")
    var selected_finish := game.ui.action.find_child("BuilderFinish4",true,false) as Button
    check(selected_finish.has_node("ChoiceMark") and selected_finish.get_node("ChoiceMark").visible,
        "The shared finish is marked on the selection")
    await click(selected_finish)
    check(db.revision == revision + 1,"Choosing the current finish leaves history alone")
    await keyboard(KEY_Z,true)
    check(furniture.all(func(id): return db.objects[id] == before[id]),"One undo restores the individual finishes")
    await keyboard(KEY_Y,true)
    check(furniture.all(func(id): return db.objects[id].style == 3),"Redo reapplies the shared finish")
    await keyboard(KEY_Z,true)
    await keyboard(KEY_F,true)
    await process_frame
    var search: LineEdit = game.build_ui.find_box
    search.text = "desk"
    search.deselect()
    await keyboard(KEY_A,true)
    check(search.get_selected_text() == "desk" and b.selected.is_empty(),
        "Ctrl + A selects text while the catalog search has focus")
    await keyboard(KEY_ESCAPE)
    diagnostics._activate(false)

func group_tray() -> void:
    var ui = game.build_ui
    var point := screen(.25, 0.)
    var pointer := InputEventMouseMotion.new()
    pointer.position = point
    pointer.global_position = point
    root.push_input(pointer, true)
    ui._pick_category("Homes")
    b.tint_to(int(db.objects.rack.style))
    await process_frame
    await process_frame
    var tray := game.ui.action.get_node("BuilderTray") as PanelContainer
    var listeners := tray.minimum_size_changed.get_connections().size()
    var room: Button = ui.buttons.room
    var keys: Array = ui.buttons.keys()
    var choices: Array = ui.visible_choices.duplicate()
    ui.dock.scroll_horizontal = int(ui.dock.get_h_scroll_bar().max_value)
    var offset: int = ui.dock.scroll_horizontal
    b.selected = ["rack", "dest"]
    b.moving()
    b.motion(point)
    await process_frame
    var angle: String = ui.rotation_readout.text
    check(is_instance_valid(room) and ui.buttons.room == room and offset > 0 and ui.dock.scroll_horizontal == offset,
        "Moving a group keeps the unchanged tile and the scrolled row")
    b.rotate()
    await process_frame
    check(ui.rotation_readout.text != angle and is_instance_valid(room) and ui.buttons.room == room,
        "Rotation updates its readout without rebuilding the tray")
    var revision: int = db.revision
    b.down(point)
    await process_frame
    var redo := _redo_button()
    var committed: bool = b.mode == "select" and db.revision == revision + 1
    check(committed and redo and redo.disabled and is_instance_valid(room) and ui.buttons.room == room,
        "Commit keeps the tray and disables Redo")
    if not committed:
        b.reset()
        return
    b.history(true)
    await process_frame
    redo = _redo_button()
    check(redo and not redo.disabled and is_instance_valid(room) and ui.buttons.room == room
        and ui.buttons.keys() == keys and ui.visible_choices == choices and ui.dock.scroll_horizontal == offset
        and is_instance_valid(tray) and tray.minimum_size_changed.get_connections().size() == listeners,
        "Undo enables Redo and preserves tray order, scrolling and a single set of layout listeners")
    ui.buttons.room.pressed.emit()
    await process_frame
    check(b.mode == "room" and ui.buttons.room.get_meta(&"paint_component") == "button.primary",
        "The retained action opens room placement with an active tile")
    b.reset()

func _redo_button() -> Button:
    for button: Button in game.ui.action.find_children("*", "Button", true, false):
        if button.get_meta(&"button_symbol", "") == "redo": return button
    return null

func localized_tray_hints() -> void:
    var ui = game.build_ui
    var original := TranslationServer.get_locale()
    for locale in ["pt_BR", "zh_CN"]:
        TranslationServer.set_locale(locale)
        b.refresh.emit()
        await process_frame
        var tray := game.ui.action.get_node("BuilderTray") as PanelContainer
        var shell: Rect2 = ui.hint_shell.get_global_rect()
        var label: Rect2 = ui.hint.get_global_rect()
        b.refresh.emit()
        await process_frame
        check(is_instance_valid(tray) and game.ui.action.get_node("BuilderTray") == tray
            and ui.hint_shell.get_global_rect() == shell and ui.hint.get_global_rect() == label,
            "Retaining the tray preserves the exact hint and label bounds in " + locale)
    TranslationServer.set_locale(original)
    b.refresh.emit()

func display_moves():
    b.selected=["left","right"]
    b.moving()
    await create_timer(.21).timeout
    var controls=game.build_ui.root.find_children("*","Button",true,false)
    var styling=controls.any(func(c):return c.tooltip_text.begins_with("Finish ") or c.tooltip_text.begins_with("Raise "))
    check(not styling,"A group move only offers controls that apply to the selection")
    var origin=screen(0.,0.)
    b.down(origin)
    var a=db.objects.left
    var c=db.objects.right
    check(not a.on and not c.on and is_zero_approx(a.y) and is_zero_approx(c.y),"A pair from the top shelf stands on the ground")
    check(absf(a.x-c.x)<.01 and absf(a.z-c.z-.64)<.01 and a.style==1 and c.style==4,"Preserve world spacing, orientation and independent finishes")
    b.history(true)
    check(db.objects.left.on=="rack" and db.objects.right.on=="rack" and is_equal_approx(db.objects.left.y,1.74),"Undo restores the shelf")
    b.selected=["left","right"]
    b.moving()
    b.rotate(false,-1.)
    var edge=screen(2.6,-.5,1.74)
    b.motion(edge)
    check(b.reason!="","Reject a pair overhanging the edge without changing its spacing")
    var shelf=screen(1.68,-.5,1.74)
    b.motion(screen(1.73,-.5,1.74))
    var local_x: float = b.patch.put[0].x
    b.motion(shelf)
    check(not b.reason and b.patch.put[0].on == "dest" and is_equal_approx(local_x - b.patch.put[0].x, .05),
        "A tabletop group follows the shelf grid even within one floor cell")
    b.down(shelf)
    a=db.objects.left
    c=db.objects.right
    check(a.on=="dest" and c.on=="dest" and is_equal_approx(a.y,1.74) and is_equal_approx(c.y,a.y),"Move both pieces to another real shelf")
    check(absf(c.x-a.x-.64)<.01 and absf(c.z-a.z)<.01 and cos(c.yaw-a.yaw)<-.99,"Set rotation preserves each item's orientation")
    b.history(true)
    b.selected=["left","right","rack"]
    b.moving()
    b.down(origin)
    check(db.objects.left.on=="rack" and db.objects.right.on=="rack" and is_zero_approx(db.objects.rack.x),"Moving the rack includes its mounted pair exactly once")
    b.history(true)

func cancel_brush(ground:String):
    for tool in ["meadow","scrub"]:
        b.choose(tool)
        await create_timer(.25).timeout
        var original=db.tiles.duplicate(true)
        var revision=db.revision
        var history=db.undo_stack.size()
        var start=screen(.5,.5)
        var over_ui=game.build_ui.buttons.Grid.get_global_rect().get_center()
        await drag(start,over_ui)
        check(game.blocks_pointer() and not b.dragging and not b.cells and not b.patch,"Release over a Builder button cancels "+tool)
        check(db.tiles==original and db.revision==revision and db.undo_stack.size()==history,"Canceled "+tool+" leaves no edits or history")
        b.down(start)
        b.release(start,false)
        check(db.tiles.get(ground,{}).get("kind","")=="meadow" if tool=="meadow" else not db.tiles.has(ground),"Next "+tool+" stroke still works")
        b.history(true)

func remove_cottage(tiles:Dictionary):
    b.selected=["studio"]
    b.erase_selected()
    check(not db.objects.has("studio") and not db.tiles.has("studio:0:0") and not db.tiles.has("studio:-1:0"),"Remove cottage and all custom flooring together")
    check(db.tiles.has("studio_two:0:0") and db.tiles.has(db.area+":0:0"),"Preserve the neighbouring cottage and outdoor paths")
    b.history(true)
    check(db.objects.has("studio") and db.tiles.has_all(tiles.keys()) and db.tiles["studio:0:0"].style==2,"Undo restores the home and its chosen flooring")
    b.history(false)
    check(not db.objects.has("studio") and not db.tiles.has("studio:0:0"),"Redo removes the whole cottage again")

func visible_mounts():
    var desk=db.create("desk","desk_behind",Vector2(-6.,0.))
    var panel=db.create("wall","barrier",Vector2(-6.,1.))
    var problem=db.change({"put":[desk,panel]})
    check(not problem,"Put a desk behind an opaque panel "+problem)
    if problem:return
    stage.plan_center=Vector2(-6.,0.)
    stage.plan_pitch=22.
    stage.snap_view()
    var ui=game.build_ui
    await keyboard(KEY_F,true)
    await create_timer(.24).timeout
    if not is_instance_valid(ui.find_box):
        check(false,"Search the Builder catalog")
        return
    ui.find_box.text="usb"
    ui.find_box.text_changed.emit("usb")
    await keyboard(KEY_ENTER)
    await create_timer(.25).timeout
    check(b.kind=="usb" and b.mode=="place","Start USB placement from the Builder tray")
    var point=screen(-6.,0.,.86)
    var id=b.seed
    var before=db.revision
    check(stage.pick(point)=="barrier","The point covers the desk behind a wall")
    await hit(point)
    check(not db.objects.has(id) and db.revision==before,"Clicking the wall cannot put a drive on a hidden surface")
    panel.kind="door"
    check(not db.change({"put":[panel]}),"Replace the panel with a closed door")
    before=db.revision
    await hit(point)
    check(not db.objects.has(id) and db.revision==before,"The closed door still blocks placement")
    check(not stage.toggle("barrier"),"Open the door")
    await create_timer(.45).timeout
    check(stage.pick(point)=="barrier","The opening remains easy to select in Builder")
    await hit(point)
    check(db.objects.get(id,{}).get("on")=="desk_behind","An open passage allows placing on the now-visible desk")
    if not db.objects.has(id):return
    await keyboard(KEY_ESCAPE)
    stage.plan_pitch=72.
    stage.snap_view()
    await create_timer(.21).timeout
    point=stage.camera.unproject_position(stage.boxes[id].center)
    await hit(point)
    await keyboard(KEY_M)
    check(b.mode=="move" and b.selected==[id],"Select the mounted drive from above and press M")
    before=db.revision
    await hit(point)
    check(b.mode=="select" and db.revision==before+1 and db.objects[id].on=="desk_behind","A moving object cannot block its own destination")
