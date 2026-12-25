extends "res://qa/strokes_test.gd"
## Builder edits stay atomic when changing supports, crossing the UI,
## or taking an entire cottage and its flooring out of the world.

func exercise():
    await boot()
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
    await selection_finishes()
    await display_moves()
    remove_cottage(tiles)
    await cancel_brush(ground)
    await visible_mounts()
    game.close_all()
    await done()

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
