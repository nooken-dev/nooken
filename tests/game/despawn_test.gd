extends "res://qa/ui_test.gd"
## Exercise the actual object menu, the saved items and the live 3D effect.

func _button(label: String) -> Button:
    for button in game.ui.overlay.find_children("*", "Button", true, false):
        if button.text == label and button.is_visible_in_tree(): return button
    return null


func _menu(id: String) -> Button:
    var stage = game.stage
    var cursor: Vector2 = stage.camera.unproject_position(stage.boxes[id].center)
    check(stage.pick(cursor) == id, "Pick the intended object")
    await hit(cursor, MOUSE_BUTTON_RIGHT)
    await create_timer(.26).timeout
    if game.mode == "storage" and game.args.get("id") == id:
        var details := game.ui.overlay.find_child("StorageDetails",true,false) as Button
        check(details != null, "Storage offers item details")
        if not details: return null
        await click(details)
        await create_timer(.26).timeout
    var button := _button("Despawn")
    check(game.mode == "item" and game.args.get("id") == id and button != null, "The item's actions offer Despawn")
    return button


func _shot(tag: String):
    if not OS.get_cmdline_user_args().has("gallery"): return
    await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(profile_root().path_join(tag + ".png"))


func exercise():
    await boot()
    game.force_input = true
    var stage = game.stage
    var spell = stage.vanish
    var land: String = "bay_" + db.native.uid()
    var put := [db.create("shelf","oak",Vector2.ZERO,.24,0,land),
        db.create("rock","stone",Vector2(3.,0.),0.,0,land)]
    var ids := []
    for kind in ["plant","usb","keyboard","paper","lamp_desk","link"]:
        var id: String = "drop_" + kind
        ids.append(id)
        put.append(db.at_slot(db.create(kind,id),"oak",ids.size()*2))
    put.append(db.at_slot(db.create("paper","nested"),"drop_usb",4))
    var problem: String = db.change({"islands":{land:{"name":"Fern","style":"coral"}},"put":put})
    check(problem.is_empty(), "Set up a shelf, loose items and a filled drive " + problem)
    if problem:
        await done()
        return
    stage.arrive(land,Vector2(-1.4,2.),0.)
    stage.frame_screens(0.,Vector3(0.,.75,0.),6.,26.)
    await process_frame
    var button := await _menu("oak")
    if not button:
        await done()
        return
    await _shot("menu")
    var pockets: Array = db.pocket_bar()
    var revision: int = db.revision
    await click(button)
    check(not game.mode and not db.objects.has("oak") and db.revision == revision+1,
        "Remove the shelf and release everything in a single edit")
    if db.objects.has("oak"):
        await done()
        return
    check(ids.all(func(id): return db.parent(id)==land and stage.nodes.has(id)),
        "Every direct item is on the same island")
    check(db.pocket_bar()==pockets and db.parent("nested")=="drop_usb", "Keep pockets and nested files intact")
    var rendered := DisplayServer.get_name() != "headless"
    if rendered:
        check(spell._live.has("oak") and spell.falling.size()==ids.size(),"Every item has a fall animation")
        var target: Vector2 = stage.camera.unproject_position(stage.boxes.drop_usb.center)
        check(stage.pick(target) not in ids and stage.nearby() not in ids, "No pickup prompt or hidden target during flight")
        var miniatures := 0
        for node in spell._live.oak.prop.get_children():
            if node.has_meta(&"stored_id") and not node.visible: miniatures += 1
        check(miniatures==ids.size(),"The miniatures hand off to the falling items without double images")
    await keyboard(KEY_Z,true)
    check(db.objects.has("oak") and db.inside("oak").size()==ids.size() and db.objects.drop_usb.slot==4,
        "Undo during the animation restores the shelf and its original slots")
    check(not spell.is_processing() and not stage.nodes.has("drop_plant"), "Undo leaves no ghosts or airborne objects")
    await keyboard(KEY_Y,true)
    check(not db.objects.has("oak") and db.parent("drop_plant")==land, "Redo releases the same contents")
    if rendered:
        spell.set_process(false)
        var flight = spell.falling.get("drop_plant")
        if flight:
            # The camera distance changes the delay before each fall.
            spell._process(maxf(0.,flight.duration*.5-flight.time))
        check(spell._live.has("oak") and flight != null and stage.nodes.drop_plant.visible
            and stage.nodes.drop_plant.position.y > flight.rest.origin.y, "Items tumble out as the shelf vanishes")
        await _shot("flight")
        spell._process(1.8)
        check(not spell.is_processing() and not spell.falling, "No idle animation work")
        await _shot("floor")
    for id in ids:
        var rest: Transform3D = db.world_transform(db.objects[id])
        rest.origin.y += .011
        check(stage.nodes[id].visible and stage.nodes[id].transform.is_equal_approx(rest),
            "Landed at the saved pick target " + id)
    var saved: Dictionary = JSON.parse_string(db.native.load_island())
    check(not saved.objects.has("oak") and ids.all(func(id):return saved.objects[id].area==land and not saved.objects[id].holder),
        "Reload sees the released items even without any animation state")
    prepare_pockets([],7)
    await _menu("drop_usb")
    await click(_button("Pocket"))
    await wait_for_walk()
    check(db.parent("drop_usb")=="bag" and db.parent("nested")=="drop_usb", "Pick up a fallen drive with its file inside")
    game.close_all()
    game.open("item",{"id":"drop_paper"})
    await process_frame
    check(not _button("Despawn") and _button("Archive")!=null, "A real document keeps its safe archive action")
    game.close_all()
    stage.arrive(land,Vector2(3.,9.),0.)
    stage.frame_screens(0.,stage.boxes.stone.center,6.,26.)
    var position: Vector2 = db.player
    button = await _menu("stone")
    if button:
        await click(button)
        check(not db.objects.has("stone"), "Despawn a distant prop immediately")
        check(not stage.footpath.active and db.player.is_equal_approx(position), "Despawn leaves the player in place")
    await _mounted_items(land,rendered)
    await _indoor_drawer(land,rendered)
    await _furnished_house(land)
    await done()

func _mounted_items(land: String, rendered: bool):
    var stage = game.stage
    var desk: Dictionary = db.create("desk","test_table",Vector2(-5.,1.),.34)
    var radio: Dictionary = db.create("radio","table_radio",Vector2(.65,0.))
    radio.on = desk.id
    radio.y = db.catalog.desk.size[2]
    var problem: String = db.change({"put":[desk,radio]})
    check(not problem, "Place a radio on a rotated table " + problem)
    if problem: return
    stage.arrive(land,Vector2(-5.6,2.5),0.)
    await process_frame
    var before: Transform3D = stage.nodes.table_radio.transform
    var button := await _menu(desk.id)
    if not button: return
    await click(button)
    check(db.parent(radio.id)==land, "Despawn a table directly without using pockets")
    if rendered:
        check(stage.vanish.falling.has(radio.id) and stage.vanish.falling[radio.id].start.is_equal_approx(before),
            "A mounted piece falls from its actual tabletop position")
    await keyboard(KEY_Z,true)
    check(db.parent(radio.id)==desk.id and stage.nodes.table_radio.transform.is_equal_approx(before),
        "Restore the original tabletop transform")

func _indoor_drawer(land: String, rendered: bool):
    var stage = game.stage
    var put := [db.create("house","cabin",Vector2(10.,-6.),0.,0,land),
        db.create("files_drawer","drawer",Vector2(0.,-1.),.08,0,"cabin")]
    var ids := []
    for i in 64:
        var id := "drawer_file_%d"%i
        ids.append(id)
        put.append(db.at_slot(db.create("paper",id),"drawer",i))
    var problem: String = db.change({"put":put})
    check(not problem, "Fill the drawer to capacity in a separate room " + problem)
    if problem: return
    stage.arrive("cabin",Vector2(-1.2,.35),0.)
    await process_frame
    var button := await _menu("drawer")
    if not button: return
    await click(button)
    check(not db.objects.has("drawer") and ids.all(func(id):return db.parent(id)=="cabin"),
        "A full drawer empties onto the room floor")
    if rendered:
        check(stage.vanish.falling.size()==ids.size(), "Even hidden drawer files get individual flights")
        await create_timer(2.).timeout
        check(not stage.vanish.is_processing() and ids.all(func(id):return stage.nodes.has(id) and stage.nodes[id].visible),
            "The full drawer finishes in real time with every item visible")
    await keyboard(KEY_Z,true)
    check(db.inside("drawer").size()==ids.size(), "Restore a full drawer in one undo")
    game.open("build")
    game.builder.selected=["drawer"]
    game.builder.erase_selected()
    check(not db.objects.has("drawer") and ids.all(func(id):return db.parent(id)=="cabin"),
        "Builder also releases stored items")
    game.builder.history(true)
    check(db.inside("drawer").size()==ids.size() and not stage.vanish.is_processing(), "Builder undo restores the drawer")
    game.close_all()

func _furnished_house(land: String):
    var stage = game.stage
    var house: Dictionary = db.create("house", "furnished", Vector2(-10., -6.), .2, 0, land)
    var desk: Dictionary = db.create("desk", "room_desk", Vector2(-2., -1.), .22, 0, house.id)
    var drive: Dictionary = db.create("usb", "room_drive", Vector2.ZERO, 0., 0, land)
    drive.on = desk.id
    drive.y = db.catalog.desk.size[2]
    var paper: Dictionary = db.at_slot(db.create("paper", "room_notes"), drive.id, 3)
    var panel: Dictionary = db.create("wall", "room_panel", Vector2(2., -2.), 0., 0, house.id)
    var frame: Dictionary = db.create("wall_frame", "room_frame", Vector2(0., .131), 0., 0, house.id)
    frame.on = panel.id
    frame.y = .8
    var contents := [desk, drive, panel, frame]
    var existing_slot: int = db.next_slot(db.UNNUMBERED_POCKETS)
    var existing: Dictionary = db.at_slot(db.create("plant", "spare_plant"), db.UNNUMBERED_POCKETS, existing_slot)
    var floor_key := "furnished:0:0"
    var problem: String = db.change({"put":[house,paper,existing]+contents,
        "tiles":{floor_key:{"kind":"floor","style":2}}})
    check(not problem, "Build a house with furnishings, wall pieces, a filled drive and flooring " + problem)
    if problem: return

    stage.arrive(land, Vector2(-10., -2.), 0.)
    stage.frame_screens(0., stage.boxes[house.id].center, 9., 26.)
    var button := await _menu(house.id)
    if not button: return
    var revision: int = db.revision
    var pockets: Array = db.pocket_bar()
    await click(button)
    check(not db.objects.has(house.id) and not db.tiles.has(floor_key) and db.revision==revision+1,
        "Despawn a furnished house and its flooring in one edit")
    check(contents.all(func(item): return db.parent(item.id)==db.UNNUMBERED_POCKETS),
        "Store furniture and mounted objects in Pockets without taking numbered slots")
    check(db.parent(paper.id)==drive.id and db.pocket_bar()==pockets and db.objects[existing.id].slot==existing_slot,
        "Keep the drive's file, numbered pockets and existing unnumbered item")
    var saved: Dictionary = JSON.parse_string(db.native.load_island())
    check(not saved.objects.has(house.id) and contents.all(func(item): return saved.objects[item.id].holder==db.UNNUMBERED_POCKETS)
        and saved.objects[paper.id].holder==drive.id, "Reload sees the stored furnishings and file")
    await keyboard(KEY_Z,true)
    check(db.objects.has(house.id) and db.tiles.has(floor_key)
        and contents.all(func(item): return db.objects[item.id]==item), "Undo restores the room and exact arrangement")
    await keyboard(KEY_Y,true)
    check(not db.objects.has(house.id) and contents.all(func(item): return db.parent(item.id)==db.UNNUMBERED_POCKETS),
        "Redo stores the room contents again")

    await keyboard(KEY_Z,true)
    game.open("build")
    game.builder.selected=[house.id]
    game.builder.erase_selected()
    check(not db.objects.has(house.id) and contents.all(func(item): return db.parent(item.id)==db.UNNUMBERED_POCKETS),
        "Builder can also remove a furnished house")
    game.close_all()
    game.open("item", {"id":frame.id})
    await process_frame
    var place := _button("Place")
    check(place!=null, "A wall decoration can be placed from Pockets")
    if place:
        await click(place)
        check(game.mode=="build" and game.builder.selected==[frame.id], "Place opens the Builder with the stored decoration")
