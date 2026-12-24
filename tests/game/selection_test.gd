extends "res://qa/layout_test.gd"

func exercise():
    await boot()
    prepare_pockets()
    for o in db.inside("bag"):
        check(not db.transfer(o.id,db.UNNUMBERED_POCKETS),"Make room for the full desk set")
    b=game.builder
    stage=game.stage
    var ui=game.build_ui
    stage.arrive("bay",Vector2(14.,10.),0.)
    game.open("build")
    stage.plan_center=Vector2(14.,6.)
    stage.plan_pitch=55.
    stage.snap_view()
    await create_timer(.43).timeout
    await keyboard(KEY_F,true)
    await create_timer(.21).timeout
    check(is_instance_valid(ui.find_box) and ui.find_box.has_focus(),"Ctrl F searches the builder catalog")
    if not is_instance_valid(ui.find_box):
        await done()
        return
    ui.find_box.text="desk"
    ui.find_box.text_changed.emit("desk")
    await capture("catalog_find")
    check(ui.visible_choices.has("workbench") and ui.visible_choices.has("desk_chair") and ui.visible_choices.has("station"),"Search matches names and uses across categories")
    check(not ui.visible_choices.has("code") and not ui.visible_choices.has("photo"),"Catalog never creates a dummy file")
    await hit(ui.buttons.workbench.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
    await create_timer(.38).timeout
    check("workbench" in ui.pinned and db.prefs("settings").get("build_pins",[]).has("workbench"),"Right-click to pin across sessions")
    await click(ui.buttons.Pins)
    await capture("catalog_pins")
    check(ui.visible_choices==["workbench"],"Pinned catalog")
    await keyboard(KEY_F,true)
    await create_timer(.2).timeout
    ui.find_box.text="usb"
    ui.find_box.text_changed.emit("usb")
    await keyboard(KEY_ENTER)
    await create_timer(.18).timeout
    check(b.kind=="usb" and b.mode=="place","Enter begins placement")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_ESCAPE)
    await create_timer(.28).timeout
    check(game.mode=="build" and b.section!="Find","Esc leaves search before closing the builder")
    b.choose("station")
    var pc=b.seed
    var point=stage.camera.unproject_position(Vector3(14.,0.,6.))
    b.down(point)
    check(db.objects.has(pc),"Place a test desk")
    if not db.objects.has(pc):
        await done()
        return
    await create_timer(.42).timeout
    var lo=stage.camera.unproject_position(Vector3(12.,2.1,5.))
    var hi=stage.camera.unproject_position(Vector3(16.,0.,8.))
    var prior=stage.pick(lo)
    print("Selecting ",lo," .. ",hi," from ",prior)
    b.down(lo)
    b.motion(hi)
    game.set_process(false)
    await capture("box_select")
    game.set_process(true)
    check(b.marquee.active and b.marquee.frame.visible,"Drag on the lawn starts the marquee")
    b.release(hi,false)
    await capture("selected")
    check(b.selected.size()==3 and pc+"_desk" in b.selected,"Mounts included once through their parent")
    check(b.marquee.marks.size()==3 and not b.marquee.active,"Highlight only the selected furnishings")
    b.marquee.begin(lo,false)
    b.marquee.drag(lo+Vector2(24.,24.))
    await keyboard(KEY_ESCAPE)
    check(not b.marquee.active and b.selected.size()==3,"Cancel marquee restores previous selection")
    b.make_group(false)
    b.reset()
    await drag(lo,hi)
    await create_timer(.27).timeout
    check(b.selected.size()==3 and pc+"_rug" in b.selected,"Real drag selects loose furniture")
    await shift_selection(pc,lo)
    b.moving()
    check(not b.marquee.marks and not stage.nodes[pc].visible,"Moving hides originals and outlines")
    b.reset()
    check(stage.nodes[pc].visible and not b.selected,"Cancel restores the occupied desk")
    var drive=pc+"_stick"
    check(not db.transfer("gift_letter",drive),"Put a real letter on the desk USB")
    b.selected=[pc+"_desk",pc+"_rug",pc+"_seat"]
    b.store_selected()
    check(db.objects[pc].holder=="bag" and db.objects[drive].holder=="bag" and db.objects.gift_letter.holder==drive,"Pack a desk and its tabletop items without emptying the USB")
    b.history(true)
    check(db.objects[drive].on==pc+"_desk" and db.objects.gift_letter.holder==drive,"Undo restores mount and contents")
    var before=db.redo_stack.size()
    game.service.new_note("Wind log.md","Morning wind at the south pier")
    await create_timer(.62).timeout
    check(before>0 and db.redo_stack.size()==before,"Incoming document preserves unrelated redo history")
    b.history(false)
    check(db.objects[drive].holder=="bag","Redo with an occupied pocket slot")
    b.history(true)
    b.selected=[pc+"_desk"]
    b.erase_selected()
    check(not db.objects.has(pc+"_desk") and db.objects[drive].holder=="bag" and db.objects.gift_letter.holder==drive,"Removing a desk preserves its accessories and files")
    b.history(true)
    check(db.objects[drive].on==pc+"_desk","Undo removal restores arrangement")
    game.close_all()
    check(not b.marquee.active and not b.marquee.marks,"No UI remains")
    await done()

func shift_selection(pc:String,top_left:Vector2):
    var corner:Dictionary=db.create("case","selection_corner",Vector2(16.,8.))
    var prior:Dictionary=db.create("case","selection_prior",Vector2(10.75,7.5))
    var issue:String=db.change({"put":[corner,prior]})
    check(issue.is_empty(),"Place two chests for additive selection · "+issue)
    if issue:return
    b.reset()
    await process_frame
    var start:Vector2=stage.camera.unproject_position(stage.boxes.selection_corner.center)+Vector2(3.,3.)
    var outside:Vector2=stage.camera.unproject_position(stage.boxes.selection_prior.center)
    check(stage.pick(start)==corner.id,"Start the box on a chest")
    check(stage.pick(outside)==prior.id,"Pick a chest outside the selection box")
    var revision:int=db.revision
    await drag(outside,outside,true)
    check(b.selected==[prior.id],"Shift-click selects one piece")
    await drag(start,top_left,true)
    var group:=[corner.id,prior.id,pc+"_desk",pc+"_rug",pc+"_seat"]
    check(b.selected.size()==group.size() and group.all(func(id):return id in b.selected),
        "Shift-drag from a chest selects the box and keeps the earlier piece")
    check(db.revision==revision and not b.has_gesture(),"Selection finishes without moving any objects")
    await drag(start,start,true)
    await drag(outside,outside,true)
    check(b.selected.size()==3 and corner.id not in b.selected and prior.id not in b.selected,
        "Shift-click removes individual pieces from the selection")
