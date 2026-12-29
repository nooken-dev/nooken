extends "res://qa/ui_test.gd"
## A click on the same object can have a different meaning after a hotkey.
## Cancellation must never modify a held object or publish a stale drag.
func settle():
    await create_timer(.28).timeout

func clear_move()->bool:
    var b=game.builder
    return (b.mode=="select" and not b.selected and not b.has_gesture() and not b.base
        and not b.patch and b.ghosts.get_child_count()==0 and not game.stage.carried_by_builder)

func grass_preview(lawn:Vector2):
    var b=game.builder
    var s=game.stage
    var grass: ShaderMaterial=s.bay.grass.paint
    b.choose("bed")
    b.motion(lawn)
    check(grass.get_shader_parameter("preview_count")==1 and grass.get_shader_parameter("feet")==db.player,
        "The Quilt bed presses the lawn without moving the player's footsteps")
    var moved: Vector2=s.camera.unproject_position(Vector3(-1.96,0.,1.04))
    b.rotate(true)
    b.motion(moved)
    if DisplayServer.get_name()!="headless":
        var boxes: Texture2D=grass.get_shader_parameter("preview_boxes")
        var image:=boxes.get_image()
        var box:=image.get_pixel(0,0)
        var axes:=image.get_pixel(1,0)
        check(Vector2(box.r,box.g).is_equal_approx(Vector2(-2.,1.))
            and (Vector2(box.b,box.a)*2.).is_equal_approx(b.overlays[0].mesh.size)
            and Vector2(axes.r,axes.g).is_equal_approx(Vector2.RIGHT.rotated(-b.angle)),
            "Grass follows the snapped position, size and fine rotation of the visible footprint")
    b.motion(moved,true)
    check(grass.get_shader_parameter("preview_count")==0,"Grass recovers when the preview leaves the island view")
    b.motion(moved)
    check(grass.get_shader_parameter("preview_count")==1,"The same spot bends again when the preview returns")
    b.reset()
    check(grass.get_shader_parameter("preview_count")==0,"Canceling releases the lawn")
    b.choose("station")
    b.motion(lawn)
    check(grass.get_shader_parameter("preview_count")==3,"Only the desk, chair and rug press the grass in a workstation set")
    b.choose("plant")
    b.motion(lawn)
    b.raise_by(.5)
    b.motion(lawn)
    check(grass.get_shader_parameter("preview_count")==0,"Lifting a potted palm releases the lawn")

func terrain_rules():
    var b=game.builder
    var s=game.stage
    var land: String="bay_"+db.native.uid()
    check(not db.change({"islands":{land:{"name":"Builder test","style":"bay"}},"tiles":{
        land+":-1:-1":{"kind":"water","style":0},
        land+":2:-1":{"kind":"path","style":0}
    }}),"Set up a stream and a path on an empty island")
    s.arrive(land,Vector2(0.,5.),0.)
    game.open("build")
    s.plan_center=Vector2.ZERO
    s.plan_pitch=56.
    s.snap_view()
    await settle()
    var wet: Vector2=s.camera.unproject_position(Vector3(-.5,0.,-.5))
    var path: Vector2=s.camera.unproject_position(Vector3(2.5,0.,-.5))
    var lawn: Vector2=s.camera.unproject_position(Vector3(-2.5,0.,.5))
    grass_preview(lawn)
    b.choose("plant")
    b.motion(wet)
    check(b.reason.contains("in water") and game.build_ui.hint.text==b.reason,"Builder previews a potted palm as invalid in water")
    if "--capture-placement" in OS.get_cmdline_user_args():
        var U=preload("res://ui/paint.gd")
        game.set_process(false)
        for appearance in ["light","dark"]:
            U.apply_theme(appearance)
            await settle()
            b.motion(wet)
            await capture("placement-%d-%s"%[root.size.x,appearance])
        game.set_process(true)
    var revision: int=db.revision
    b.down(wet)
    b.release(wet,false)
    check(db.revision==revision,"Clicking the blocked preview changes nothing")
    b.choose("tulips")
    b.motion(path)
    check(b.reason.contains("needs soil"),"Rooted plants reject a paved path")
    b.motion(lawn)
    check(not b.reason,"Rooted plants preview on the lawn")
    var planted: String=b.patch.put[0].id
    b.down(lawn)
    b.release(lawn,false)
    check(db.objects.has(planted),"Plant tulips on dry soil")
    check(s.bay.grass.paint.get_shader_parameter("preview_count")==0,"Placing the item retires temporary grass pressure")
    b.choose("water")
    b.motion(lawn)
    check(b.reason.contains("in water") and game.build_ui.hint.text==b.reason,"The Stream brush explains why it cannot flood the tulips")
    revision=db.revision
    b.down(lawn)
    b.release(lawn,false)
    check(db.revision==revision and db.objects.has(planted),"A blocked paint stroke keeps the plant and terrain")
    b.choose("stepping_stones")
    b.motion(wet)
    check(not b.reason,"River steps can span the stream and its bank")
    var steps: String=b.patch.put[0].id
    b.down(wet)
    b.release(wet,false)
    check(db.objects.has(steps),"Commit water-safe River steps through Builder")
    game.close_all()

func erase_while_moving():
    var b=game.builder
    var s=game.stage
    # The stereo normally sits beside the table. Give the drag an unobstructed start.
    var original=db.objects.wireless.duplicate(true)
    original.x=1.42
    original.z=5.93
    check(not db.change({"put":[original]}),"Set up the stereo drag on open ground")
    game.open("build",{"id":"wireless"})
    s.snap_view()
    var dest=s.camera.unproject_position(Vector3(-1.,0.,5.2))
    b.motion(dest)
    check(not b.reason and b.patch.get("put",[]) and b.patch.put[0].id=="wireless" and b.ghosts.get_child_count()>0,"Move has a placeable Stereo preview")
    await keyboard(KEY_DELETE)
    check(clear_move() and not db.objects.has("wireless"),"Delete also retires the movement preview")
    var revision=db.revision
    b.down(dest)
    b.release(dest,false)
    check(not db.objects.has("wireless") and db.revision==revision,"The next click cannot recreate an erased object")
    await keyboard(KEY_Z,true)
    check(db.objects.get("wireless")==original and clear_move(),"Undo restores the original stereo at its starting position")

    if not s.boxes.has("wireless"):
        game.close_all()
        return

    # The USB fills the only slot. Pocket requires numbers, while Remove can use overflow.
    prepare_pockets([],1)
    revision=db.revision
    b.selected=["deck"]
    b.store_selected()
    check(db.revision==revision and db.objects.has("deck") and db.objects.daylight.on=="deck"
        and db.inside("bag").size()==db.pocket_slots,"Full pockets block packing without separating a frame from its table")
    b.erase_selected()
    check(not db.objects.has("deck") and db.pocket_bar()==["pocket_usb"]
        and db.objects.daylight.holder==db.UNNUMBERED_POCKETS and db.objects.debug_console.holder==db.UNNUMBERED_POCKETS
        and db.objects.gift_picture.holder=="daylight","Remove keeps both tabletop items in unnumbered pockets and the photo in its frame")
    b.history(true)
    check(db.objects.has("deck") and db.objects.daylight.on=="deck" and db.objects.debug_console.on=="deck","Undo restores both tabletop items")

    # A marquee can cover both a table and its contents. Dragging it treats
    # them as one unit, even if Delete lands before the mouse is released.
    # Free a slot for every tabletop item, including the debug console.
    var required: int = db.inside("bag").size() + db.mounted("deck").size()
    check(not db.change(db.pocket_resize(required)), "Make room for all mounted items")
    b.selected=["deck","daylight","wireless"]
    var origin=s.camera.unproject_position(s.boxes.wireless.center)
    b.down(origin)
    b.drag(dest)
    check(b.drag_move and b.base.size()==2 and s.carried_by_builder.has("daylight"),"Drag two roots with a mounted photo frame")
    await keyboard(KEY_DELETE)
    revision=db.revision
    b.release(dest,false)
    check(clear_move() and db.revision==revision and not db.objects.has("deck") and not db.objects.has("wireless"),"Late drag release cannot replay either deletion")
    check(db.objects.daylight.holder=="bag" and db.objects.get("gift_picture",{}).get("holder")=="daylight","A mounted frame and its photo survive in pockets")
    await keyboard(KEY_Z,true)
    check(clear_move() and db.objects.has("deck") and db.objects.daylight.on=="deck" and db.objects.get("wireless")==original,"Undo restores the complete arrangement together")

    b.choose("erase")
    b.down(origin)
    check(b.mode=="erase" and not db.objects.has("wireless"),"The repeated Remove tool stays active")
    b.choose("select")
    b.selected=["deck"]
    b.moving()
    b.motion(dest)
    await keyboard(KEY_Z,true)
    check(clear_move() and db.objects.get("wireless")==original and s.nodes.deck.visible and s.nodes.daylight.visible,"Undo while moving cancels the preview and restores the prior edit")

    b.down(origin)
    b.drag(dest)
    revision=db.revision
    check(b.drag_move,"Stereo drag is active before focus loss")
    game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
    b.release(dest,false)
    check(clear_move() and db.revision==revision and db.objects.get("wireless")==original,"Refocusing cannot drop an interrupted drag")
    game.close_all()

func exercise():
    await boot()
    var b=game.builder
    var s=game.stage
    var hud=game.ui
    var mouse:=Vector2(872,432)
    hud.hover("shore","",mouse)
    var before=hud.info_text.text
    check(before=="Open desktop","A nearby computer offers to open the desktop")
    game.hotkey(0)
    hud.hover("shore","",mouse)
    check(db.hand=="pocket_usb" and hud.info_text.text==before,"A held USB drive leaves the work prompt available")
    game.equip("")
    hud.hover("shore","",mouse)
    check(hud.info_text.text==before,"Put the USB away to restore the work prompt")
    game.hotkey(0)
    var serial=db.revision
    await keyboard(KEY_X)
    await settle()
    check(game.mode=="build" and b.only_place and b.base[0].id==db.hand,"Placement has the held item as its only base")
    await keyboard(KEY_Z,true)
    await keyboard(KEY_Y,true)
    await keyboard(KEY_DELETE)
    await keyboard(KEY_F,true)
    await settle()
    check(game.mode=="build" and b.only_place and b.base.size()==1 and b.mode=="move" and db.revision==serial,"Placement cannot erase, search, undo or detach the item")
    await hit(mouse,MOUSE_BUTTON_RIGHT)
    await settle()
    check(game.mode=="" and not s.editing and db.hand=="pocket_usb" and db.revision==serial,"Right-click cancels placement without modifying the USB")
    await keyboard(KEY_X)
    await settle()
    await keyboard(KEY_ESCAPE)
    check(game.mode=="" and not s.editing and db.hand=="pocket_usb","Escape has the same safe result")
    game.open("build",{"only":true,"id":"not_here"})
    await settle()
    check(game.mode=="" and not s.editing,"An expired placement request never opens an empty tray")
    game.equip("")
    await erase_while_moving()
    s.arrive("bay",Vector2(14.,10.),0.)
    game.open("build")
    s.plan_center=Vector2(14.,6.)
    s.plan_pitch=56.
    s.snap_view()
    await settle()
    var start=s.camera.unproject_position(Vector3(11.,0.,4.))
    var finish=s.camera.unproject_position(Vector3(16.9,0.,4.1))
    var revision=db.revision
    for kind in ["wall","roof","meadow","select"]:
        b.choose(kind)
        b.down(start)
        b.motion(finish)
        check(b.has_gesture(),"Live gesture for "+kind)
        if kind=="wall":check(b.patch.get("put",[]).size()==4,"A stroke can preview four wall panels")
        game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
        check(not b.has_gesture() and b.patch.is_empty() and s.carried_by_builder.is_empty(),"Window focus loss rolls back "+kind+" preview")
        b.release(finish,false)
        check(db.revision==revision,"A delayed mouse release cannot commit "+kind)
    b.choose("wall")
    b.down(start)
    b.motion(finish)
    b.release(finish,false)
    check(db.revision==revision+1,"The next intentional wall stroke still works")
    game.close_all()
    await terrain_rules()
    await done()
