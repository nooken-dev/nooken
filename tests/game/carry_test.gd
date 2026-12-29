extends "res://qa/ui_test.gd"
## Drive the actual HUD, storage tiles and scene hit testing in a disposable profile.
class Watch extends Node:
    var carry
    func _notification(w):
        if carry and carry.source and w==NOTIFICATION_APPLICATION_FOCUS_OUT:print("Lost focus while carrying ",carry.source)
    func _input(ev):
        if carry.source and ev is InputEventMouseMotion and not (ev.button_mask&MOUSE_BUTTON_MASK_LEFT):
            print("External motion while carrying ",carry.source," at ",ev.position)

var c
var stage
var suffix:=""
var tip:=Vector2.ZERO

func move(p:Vector2,down:=false):
    motion_event(p,down)
    await process_frame

func motion_event(p:Vector2,down:bool):
    var ev:=InputEventMouseMotion.new()
    ev.button_mask=MOUSE_BUTTON_MASK_LEFT if down else 0
    ev.position=p
    ev.global_position=p
    ev.relative=p-tip
    tip=p
    root.push_input(ev,true)

func button(p:Vector2,down:bool,which:=MOUSE_BUTTON_LEFT):
    var ev:=InputEventMouseButton.new()
    ev.button_index=which
    ev.button_mask=MOUSE_BUTTON_MASK_LEFT if down and which==MOUSE_BUTTON_LEFT else 0
    ev.pressed=down
    ev.position=p
    ev.global_position=p
    root.push_input(ev,true)
    await process_frame

func pixel(id:String)->Vector2:
    return stage.camera.unproject_position(stage.boxes[id].center)

func plane(at:Vector3)->Vector2:
    return stage.camera.unproject_position(at)

func quick(id:String)->Vector2:
    var i=game.ui.quick.find(id)
    if i<0:return Vector2.ZERO
    return game.ui.quick_slot(i).get_global_rect().get_center()

func tile(id:String)->Vector2:
    return game.modules.pockets.item_buttons[id].get_global_rect().get_center()

func drag(a:Vector2,b:Vector2):
    await move(a)
    await button(a,true)
    if not c.source:
        print("Not armed at ",a," hit=",stage.pick(a)," hover=",root.gui_get_hovered_control()," mode=",game.mode," focus=",game.focus_id," hand=",db.hand)
        await capture("missed_drag"+suffix)
    await move(a.lerp(b,.22),true)
    await move(a.lerp(b,.69),true)
    await move(b,true)
    await create_timer(.17).timeout
    if not c.dragging or c.preview.has("error"):print("Preview ",c.preview," target=",stage.pick(b)," hover=",root.gui_get_hovered_control()," moving ",a," -> ",b," mode=",game.mode)

func finish():
    await button(tip,false)
    await wait_for_walk()
    await create_timer(.18).timeout

func title(name:String):
    check(c.dragging and c.preview.get("kind","")==name and not c.preview.has("error"),"Preview "+name+" for "+c.source)

func resize_for_drop(size: Vector2i):
    root.size = size
    var deadline := Time.get_ticks_msec() + 3000
    while root.size != size and Time.get_ticks_msec() < deadline:
        await process_frame
    # Let the viewport projection and the nested HUD containers settle together.
    await process_frame
    await process_frame
    check(root.size == size, "Resize the window to %s during the pocket test" % size)

func pocket_grid():
    stage.arrive("bay",Vector2(0.,14.),PI)
    stage.orbit=PI
    stage.pitch=53.
    stage.snap_view()
    var grid:MeshInstance3D=game.builder.lines
    var slot:=quick("gift_tape")
    var ground := Vector3(1.2,0.,14.3)
    var inside:=plane(ground)
    var outside:=plane(Vector3(1.2,0.,15.3))
    await move(slot)
    await button(slot,true)
    check(not grid.visible,"Pressing a pocket slot leaves the grid hidden")
    await move(inside,true)
    title("place")
    check(grid.visible and not stage.editing and grid.mesh.size==db.dimensions(db.area)*2.,"Pocket drag shows the build area in play")
    var grass: ShaderMaterial=stage.bay.grass.paint
    check(grass.get_shader_parameter("preview_count")==1,"Dragging from Pockets bends the grass at the drop spot")
    if c.preview.get("kind","")=="place":
        var footprint:MeshInstance3D=game.builder.overlays[0]
        var model:Node3D=footprint.get_parent().get_child(0)
        var surfaces:=model.find_children("*","GeometryInstance3D",true,false)
        if model is GeometryInstance3D:surfaces.push_front(model)
        check(grid.material_override.render_priority<footprint.material_override.render_priority,"The floor grid draws below the footprint")
        check(not surfaces.is_empty() and surfaces.all(func(surface):return is_zero_approx(surface.transparency)),"The carried model occludes floor markings")
    await move(outside,true)
    check(grid.visible and c.preview.get("error","").begins_with("Keep the full footprint"),"The grid stays visible outside the permitted drop area")
    await capture("drag_pocket_grid"+suffix)
    await keyboard(KEY_ESCAPE)
    await finish()
    check(not grid.visible and db.objects.gift_tape.holder=="bag","Escape hides the grid and keeps the file in its pocket")
    check(grass.get_shader_parameter("preview_count")==0,"Canceling a pocket drag releases the grass")
    var original := root.size
    var resize := "--resize" in OS.get_cmdline_user_args()
    if resize:
        await resize_for_drop(Vector2i(1000,654) if original.x >= 1200 else Vector2i(1600,960))
        check(not quick("gift_tape").is_equal_approx(slot), "The pocket follows the resized window")
    await drag(quick("gift_tape"),plane(ground))
    await finish()
    check(not grid.visible and not db.objects.gift_tape.holder and not db.objects.gift_tape.get("packed",false),"Dropping a file leaves it on open ground and hides the grid")
    await keyboard(KEY_Z,true)
    if resize: await resize_for_drop(original)

func pocket_furniture():
    var id:="pocket_chair"
    var chair:Dictionary=db.at_slot(db.create("chair",id),"bag")
    check(not db.change({"put":[chair]}),"Put a full-size chair in Pockets")
    game.open("bag")
    await create_timer(.38).timeout
    await drag(tile(id),plane(Vector3(1.2,0.,13.5)))
    title("place")
    var previewed:Dictionary=c.preview.get("patch",{}).get("put",[{}])[0]
    await button(tip,false)
    var parcel:Dictionary=db.objects[id].duplicate(true)
    check(parcel==previewed and parcel.get("packed",false) and stage.nodes.has(id),"Release drops a furniture parcel at the previewed position")
    if failures:return
    check(stage.boxes[id].box.size.x<db.catalog.chair.size[0],"A parcel has a smaller footprint than its furniture")
    var saved:Dictionary=JSON.parse_string(db.native.load_island())
    check(saved.objects[id].get("packed",false),"Reloading the island preserves the packed state")
    await capture("pocket_parcel"+suffix)
    await hit(pixel(id))
    check(game.mode=="build" and game.builder.only_place and game.builder.kind=="chair","Click a parcel to open Builder with its chair")
    await keyboard(KEY_ESCAPE)
    check(not game.mode and db.objects[id]==parcel and stage.nodes[id].visible,"Cancel returns the parcel to the same spot")
    await hit(pixel(id))
    await create_timer(.4).timeout
    await capture("pocket_parcel_builder"+suffix)
    await hit(plane(Vector3(1.5,0.,13.5)))
    check(not game.mode and not db.objects[id].get("packed",false) and db.objects[id].kind=="chair","Place the full-size chair using the parcel's original identity")
    game.close_all()
    check(not db.change({"remove":[id]}),"Clear the chair from the test plot")

func exercise():
    await boot()
    prepare_pockets(["frame","travel","globe","gift_tape","gift_record","gift_snap"],8)
    c=game.carry
    var watch=Watch.new()
    watch.carry=c
    game.add_child(watch)
    stage=game.stage
    suffix="_small" if root.size.x<1200 else ""
    await create_timer(.38).timeout
    check(c.portable("gift_code") and not c.portable("shore_desk"),"Files are portable and large furniture stays in Builder")
    await hit(quick("pocket_usb"))
    check(db.hand=="pocket_usb" and not c.dragging and not c.source,"Single click still holds a quick item")
    await keyboard(KEY_ESCAPE)
    check(db.hand=="","Return a held item")
    var order:Array=game.ui.quick.duplicate()
    var unchanged=db.revision
    await drag(quick("gift_tape"),quick("globe"))
    title("slot")
    await finish()
    check(game.ui.quick[3]=="gift_tape" and game.ui.quick[4]=="globe" and db.revision==unchanged+1,"Swap just the two numbered pockets")
    await keyboard(KEY_Z,true)
    check(game.ui.quick==order and db.revision==unchanged+2,"Undo restores both item slots")
    await keyboard(KEY_Y,true)
    check(game.ui.quick[3]=="gift_tape" and db.revision==unchanged+3,"Redo a pocket swap")
    await keyboard(KEY_Z,true)
    if failures:await done();return
    await pocket_grid()
    if failures:await done();return
    await pocket_furniture()
    if failures:await done();return
    stage.arrive("bay",Vector2(-3.06,5.96),PI)
    stage.snap_view()
    await create_timer(.26).timeout
    var base=db.revision
    var original=db.objects.gift_snap.duplicate(true)
    var bytes=FileAccess.get_sha256(db.image_path(original))
    game.open("bag")
    await create_timer(.38).timeout
    await drag(tile("gift_snap"),pixel("daylight"))
    check(c.dragging and c.preview.has("error") and stage.pick(tip)=="lower_pear","A tree intercepts the drop instead of sending a photo through it")
    check(game.builder.lines.visible,"Dragging from the Pockets panel shows the grid")
    await finish()
    check(game.mode=="bag" and game.ui.overlay.visible and db.revision==base and not game.builder.lines.visible,"A blocked drop hides the grid and reopens Pockets")
    stage.pitch=49.
    stage.orbit=.55
    stage.snap_view()
    await create_timer(.28).timeout
    await drag(tile("gift_snap"),pixel("daylight"))
    title("store")
    check(c.preview.get("target")=="daylight" and db.revision==base and db.objects.gift_picture.holder=="daylight","Occupied frame previews without writing")
    check(not game.ui.overlay.visible and game.ui.play.visible,"Drag reveals the whole island")
    await capture("drag_frame"+suffix)
    await finish()
    check(game.mode=="" and db.objects.gift_snap.holder=="daylight" and db.objects.gift_picture.holder=="bag","Drop replaces photo and returns old print to Pockets")
    if failures:await done();return
    check(db.revision==base+1 and FileAccess.get_sha256(db.image_path(db.objects.gift_snap))==bytes,"Move plus replacement is one revision without copying the photo")
    await keyboard(KEY_Z,true)
    check(db.objects.gift_picture.holder=="daylight" and db.objects.gift_snap.holder=="bag","Undo returns both prints")
    await keyboard(KEY_Y,true)
    check(db.objects.gift_picture.holder=="bag" and db.objects.gift_snap.holder=="daylight","Redo rehangs the print")
    game.open("storage",{"id":"trunk"})
    await create_timer(.38).timeout
    var mount=db.world_transform(db.objects.deck)*Vector3(-.52,db.spec("deck").size[2],.46)
    await drag(tile("gift_code"),plane(mount))
    title("place")
    check(c.preview.get("target")=="deck","Drag a real code document from a case to the angled table")
    if failures:await finish();await done();return
    await keyboard(KEY_R)
    await create_timer(.14).timeout
    await capture("drag_table"+suffix)
    if not c.preview.has("patch"):check(false,"Missing table preview");await done();return
    var expected=c.preview.patch.put[0].duplicate(true)
    # Mouse-up and the last move may arrive before another rendered frame.
    var drift=tip+Vector2(5,0)
    var nearby=c._aim(drift)
    check(nearby.get("target")=="deck" and nearby.get("patch",{})!=c.preview.patch,"A few pixels change the snapped projection but stay on the table")
    await button(drift,false)
    await wait_for_walk()
    await create_timer(.18).timeout
    check(db.objects.gift_code==expected and db.objects.gift_code.on=="deck" and not game.mode,"Drop uses the displayed rotated pose")
    var placed:Vector3=db.world_transform(expected).origin
    check(db.player.distance_to(Vector2(placed.x,placed.z))<=1.28,"Walk within reach of the exact tabletop position")
    if failures:await done();return
    var mark=db.revision
    await drag(pixel("gift_code"),pixel("telly"))
    check(c.preview.has("error") and not stage.nodes.gift_code.visible,"Incompatible TV refuses a code document")
    await finish()
    check(db.revision==mark and db.objects.gift_code==expected and stage.nodes.gift_code.visible,"Refused drop restores the same physical file")
    var empty=plane(Vector3(-1.17,0.,4.93))
    await drag(pixel("gift_code"),empty)
    title("place")
    await keyboard(KEY_ESCAPE)
    await finish()
    check(db.revision==mark and stage.nodes.gift_code.visible and not c.source and not game.mode,"Escape cancels without opening settings")
    await drag(pixel("gift_code"),empty)
    game._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
    await finish()
    check(db.revision==mark and stage.nodes.gift_code.visible,"Switching away cancels a gesture")
    await drag(pixel("gift_code"),empty)
    await button(tip,true,MOUSE_BUTTON_RIGHT)
    await button(tip,false,MOUSE_BUTTON_RIGHT)
    await finish()
    check(db.revision==mark and not game.moving_view and not game.mode,"Right-click abort leaves the orbit alone")
    await drag(pixel("gift_code"),empty)
    if not c.preview.has("patch"):check(false,"No ground preview");await done();return
    var last_ground:Dictionary=c.preview.patch.put[0].duplicate(true)
    motion_event(tip+Vector2(100,5),true)
    await button(tip,false)
    await create_timer(.18).timeout
    check(db.revision==mark and db.objects.gift_code==expected,"A long unrendered movement never drops on a stale preview")
    await drag(pixel("gift_code"),empty)
    await button(tip+Vector2(-5,2),false)
    await wait_for_walk()
    await create_timer(.18).timeout
    check(db.objects.gift_code==last_ground,"Small release drift lands on the displayed ground tile")
    check(db.revision==mark+1 and not db.objects.gift_code.on and not db.objects.gift_code.holder and is_zero_approx(db.objects.gift_code.y),"Place directly on the ground")
    if failures:await done();return
    var ground=db.objects.gift_code.duplicate(true)
    var prior=game.ui.quick.duplicate()
    await drag(pixel("gift_code"),game.ui.quickbar.get_child(7).get_global_rect().get_center())
    title("slot")
    await finish()
    check(db.objects.gift_code.holder=="bag" and game.ui.quick[7]=="gift_code","A ground file can go directly into a chosen circle")
    await keyboard(KEY_Z,true)
    check(db.objects.gift_code==ground and game.ui.quick==prior,"Undo returns the file and previous shortcut order together")
    await drag(pixel("gift_code"),quick("pocket_usb"))
    title("store")
    await finish()
    check(db.objects.gift_code.holder=="pocket_usb","Drop a world file onto the drive in a quick slot")
    await drag(quick("pocket_usb"),pixel("trunk"))
    title("store")
    await finish()
    check(db.objects.pocket_usb.holder=="trunk" and db.objects.gift_code.holder=="pocket_usb","Stow a filled USB drive in a case")
    await drag(pixel("trunk"),game.ui.pocket_btn.get_global_rect().get_center())
    title("store")
    await finish()
    check(db.objects.trunk.holder=="bag" and db.outermost("gift_code")=="bag","Bring the case, drive and code to Pockets together")
    await keyboard(KEY_Z,true)
    check(db.objects.pocket_usb.holder=="trunk" and not db.objects.trunk.holder,"Undo keeps nested contents in place")
    var at=db.objects.wall_notes.area
    stage.arrive(at,Vector2(.41,.1),PI)
    await create_timer(.37).timeout
    var root_item=db.objects.gift_tape.duplicate(true)
    await drag(quick("gift_tape"),pixel("wall_notes"))
    title("board")
    await finish()
    var panel:Dictionary=preload("res://features/board/cards.gd").read(db,"studio")
    check(panel.cards.any(func(card):return card.get("item","")=="gift_tape") and db.objects.gift_tape==root_item,"Pin a video reference without moving the original")
    stage.arrive("bay",Vector2(-8.89,7.3),0.)
    stage.pitch=49.
    stage.orbit=0.
    stage.snap_view()
    await create_timer(.27).timeout
    await drag(quick("gift_tape"),pixel("telly"))
    title("store")
    await finish()
    check(db.objects.gift_tape.holder=="telly" and game.mode=="cinema","Drag a tape onto a television to start the movie")
    await done()


