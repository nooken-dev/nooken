extends "res://qa/ui_test.gd"
var b
var stage
var plans

func drag(start:Vector2,end:Vector2,shift:=false):
    var e=InputEventMouseButton.new()
    e.button_index=MOUSE_BUTTON_LEFT
    e.button_mask=MOUSE_BUTTON_MASK_LEFT
    e.pressed=true
    e.shift_pressed=shift
    e.position=start
    e.global_position=start
    root.push_input(e,true)
    await process_frame
    for i in 9:
        var m=InputEventMouseMotion.new()
        m.position=start.lerp(end,float(i+1)/9.)
        m.global_position=m.position
        m.button_mask=MOUSE_BUTTON_MASK_LEFT
        m.shift_pressed=shift
        m.relative=(end-start)/9.
        root.push_input(m,true)
        await process_frame
    var up=InputEventMouseButton.new()
    up.button_index=MOUSE_BUTTON_LEFT
    up.position=end
    up.global_position=end
    root.push_input(up,true)
    await process_frame

func exercise():
    await boot()
    prepare_pockets()
    stage=game.stage
    b=game.builder
    plans=game.modules.plans
    check(not db.objects.values().any(func(o):return o.kind=="keypad"),"Fresh island has no keypads")
    var item=db.create("case","island_case",Vector2(14.,7.))
    check(not db.change({"put":[item]}),"Fixture case")
    db.transfer("gift_letter","island_case")
    stage.arrive("bay",Vector2(14,10),0.)
    game.open("build")
    await create_timer(.52).timeout
    var start=stage.camera.unproject_position(Vector3(14.,.36,7.))
    var end=stage.camera.unproject_position(Vector3(11.8,.36,7.))
    await drag(start,end)
    check(db.objects.island_case.x<12.5 and db.objects.gift_letter.holder=="island_case","Drag occupied chest without losing its document")
    check(not b.drag_move and not b.hold_candidate and b.mode=="select","Release ends move")
    await keyboard(KEY_Z,true)
    check(absf(db.objects.island_case.x-14.)<.01,"Undo drag")
    await hit(start)
    check(b.selected==["island_case"],"Select by click")
    await keyboard(KEY_D,true)
    check(b.kind=="case" and b.mode=="place" and b.seed!="island_case","Ctrl D copies an empty chest")
    b.reset()
    game.close_all()
    game.stage.arrive("bay",Vector2(1.,4.75),PI)
    db.transfer("gift_letter","shore_stick")
    game.open("build")
    b.selected=["shore_desk","shore_seat","shore_rug"]
    b.refresh.emit()
    await capture("layout_select")
    await keyboard(KEY_S,true)
    await create_timer(.32).timeout
    check(game.mode=="name_layout" and game.args.plan.pieces.size()==7,"Three furnishings automatically include mounted accessories")
    if game.mode!="name_layout":await done();return
    check(game.args.plan.omitted==1,"File contents excluded")
    plans.name_box.text="Map room"
    await capture("layout_name")
    await click(plans.submit)
    await create_timer(.35).timeout
    check(game.mode=="build" and b.selected.size()==3 and b.section=="Sets","Selection and pan restored after naming")
    var saved=db.prefs("journal").layouts[0]
    check(saved.name=="Map room" and saved.pieces.size()==7,"Layout saved to real journal")
    check(not JSON.stringify(saved).contains("shore") and not JSON.stringify(saved).contains("asset") and not JSON.stringify(saved).contains("gift_letter"),"Private file, path and object IDs absent")
    game.close_all()
    game.open_project("paper")
    stage.arrive("bay",Vector2(14,10),0.)
    game.open("build")
    await create_timer(.42).timeout
    check(game.build_ui.buttons.has(saved.uid),"Reusable miniature in Sets")
    if not game.build_ui.buttons.has(saved.uid):await done();return
    await click(game.build_ui.buttons[saved.uid])
    await create_timer(.3).timeout
    check(b.kind=="layout","Choose layout")
    var pos=stage.camera.unproject_position(Vector3(14.,0.,6.))
    game.set_process(false)
    b.motion(pos)
    check("Travel chest" in b.reason,"Occupied spot blocks building the chair over a chest")
    check(not db.transfer("island_case","bag"),"Clear the spot by picking up the chest")
    b.motion(pos)
    check(not b.reason,"Workstation fits · "+b.reason)
    await capture("layout_preview")
    game.set_process(true)
    b.tint_to(4)
    b.motion(pos)
    check(b.patch.put.all(func(it):return it.style==4),"Recolor all pieces in preview")
    var id=b.seed+"_0"
    await hit(pos)
    await create_timer(.26).timeout
    check(db.objects.has(id),"Place layout")
    if db.objects.has(id):
        var screen=db.mounted(id).filter(func(it):return it.kind=="computer")[0]
        var usb=db.mounted(id).filter(func(it):return it.kind=="usb")[0]
        var keys=db.mounted(id).filter(func(it):return it.kind=="keyboard")[0]
        check(screen.project=="paper" and screen.name=="Field Notes","Copy opens the new corner")
        check(keys.computer==screen.id and db.group_ids(id).size()==3,"Installed keyboard points to the new computer")
        check(db.inside(usb.id).is_empty() and db.objects.gift_letter.holder=="shore_stick","Copies never shared data slots")
        await keyboard(KEY_Z,true)
        check(not db.objects.has(id),"Undo entire layout")
    game.close_all()
    var replica=b.layouts.from_selection(["maildesk","store_end"])
    var parts=b.layouts.create(replica,"t",Vector2(14,6),0.)
    var sorter=parts.put.filter(func(it):return it.kind=="sorter")[0]
    check(sorter.routes.photo!="photo_press" and sorter.routes.code!="dev_nas" and not sorter.routes.has("paper"),"Internal routes are independent, external destinations removed")
    check(not db.change(parts,false,true),"Cloned print shop passes validation")
    _legacy_keypad()
    plans.library()
    await capture("layouts")
    game.open("remove_layout",{"plan":db.journal.layouts.front()})
    check(root.gui_get_focus_owner() and root.gui_get_focus_owner().name=="KeepLayout",
        "Removing a layout focuses Cancel")
    await keyboard(KEY_ENTER)
    check(game.mode=="my_layouts" and db.journal.layouts.size()==1,"An immediate Enter keeps the saved layout")
    game.open("remove_layout",{"plan":db.journal.layouts.front()})
    plans._delete(db.journal.layouts.front())
    check(db.prefs("journal").layouts.is_empty(),"Remove only the saved recipe")
    await done()

func _legacy_keypad() -> void:
    var pad:Dictionary=db.create("keypad","legacy_pad",Vector2(-.956,.267))
    pad.merge({"on":"shore_desk","y":db.catalog.desk.size[2],"computer":"shore"},true)
    var problem:String=db.change({"put":[pad]})
    check(problem.is_empty(),"Accept a keypad from a previous save")
    if problem:return
    var reloaded:Dictionary=JSON.parse_string(db.native.load_island())
    check(reloaded.get("objects",{}).has(pad.id),"Legacy keypad survives native save and reload")
    var model:Node3D=stage.nodes.get(pad.id)
    var caps:MultiMeshInstance3D=model.get_node_or_null("Caps") if model else null
    check(caps!=null and caps.multimesh.instance_count==9 and not caps.multimesh.use_custom_data,"Legacy keypad renders nine static caps")
    check(db.title(pad.id)=="Keypad" and not db.build_kind_enabled("keypad"),"Label old pads without listing them in Builder")
    var recipe:Dictionary=b.layouts.from_selection(["shore_desk"])
    check(not recipe.has("error") and recipe.pieces.all(func(part):return part.kind!="keypad"),"New layout recipes omit old keypads")
    if not recipe.has("error"):
        recipe.pieces.append({"kind":"keypad","x":pad.x,"z":pad.z,"y":pad.y,"yaw":pad.yaw,"style":pad.style,"support":0})
        check(b.layouts.available(recipe),"Old recipes with a keypad remain usable")
    check(db.transfer_to_pockets(pad.id).is_empty(),"Existing keypad can be stored in Pockets")
    game.open("build",{"id":pad.id,"only":true})
    check(b.mode=="move" and b.selected==[pad.id],"Existing keypad can be placed from Pockets")
    game.close_all()
    check(db.change({"remove":[pad.id]}).is_empty() and db.objects.has("shore_keys"),"Removing the old keypad leaves the keyboard in place")
