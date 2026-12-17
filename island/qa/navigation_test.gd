extends "res://qa/ui_test.gd"
## A Locate result can refer to a prop with no live model in this area.
## Exercise cross-area activation with real buttons and a disposable project.
var remote: String
var pk


func pause(seconds := .26):
    await create_timer(seconds).timeout


func find_button(text: String) -> Button:
    for c in game.ui.overlay.find_children("*", "Button", true, false):
        if c.text == text and c.is_visible_in_tree():return c
    return null


func detail(id: String):
    await keyboard(KEY_F, true)
    await pause(.35)
    if not game.mode == "search":return false
    var title: String = db.title(id)
    pk.search_bar.text = title
    pk.search_bar.text_changed.emit(title)
    if db.spec(id).get("room",false):
        await pause(.15)
        await click(find_button("Homes"))
    await pause()
    if not pk.item_buttons.has(id):return false
    await click(pk.item_buttons[id])
    await pause()
    return game.mode=="item" and game.args.get("id", "")==id


func doorway(id: String, where: String, action := "Travel inside"):
    var found: bool = await detail(id)
    check(found, "Find details for " + id + " from " + db.area)
    var button := find_button(action)
    check(button != null, action + " is available")
    if not button:return
    await click(button)
    await wait_for_walk()
    var limit := Time.get_ticks_msec()+4800
    while game.busy and Time.get_ticks_msec()<limit:await process_frame
    check(not game.busy and db.area == where and game.mode == "", "Arrive in " + where + " with controls released")
    check(game.ui.fade.modulate.a <= .01, "Fade restored")
    check(db.native.can_stand(db.area, db.player, game.stage.RADIUS), "Avatar is in a clear position")


func exercise():
    await boot()
    pk = game.modules.pockets
    remote = "bay_" + db.native.uid()
    var hut: Dictionary = db.create("house","cove_house",Vector2(1,1),0.,2,remote)
    hut.name = "Cove House"
    hut.size = 1
    var door: Dictionary = db.create("door","cove_door",Vector2(0,0),0.,1,hut.id)
    door.name = "Hearth Door"
    var issue: String = db.change({"islands":{remote:{"name":"Cove","style":"alpine"}},"put":[hut,door]})
    check(not issue, "Create a distant house and an interior door " + issue)
    if issue:await done();return
    game.enter_room("missing")
    game.enter_room("shore")
    game.enter_room("bay")
    check(db.area=="bay" and not game.busy, "Invalid, stale or current destinations leave input enabled")
    check(not game.stage.nodes.has(door.id) and await detail(door.id), "Find an unrendered door")
    var open := find_button("Open")
    check(is_instance_valid(open), "Details offers the correct interaction for the closed door")
    if open:await click(open)
    check(not db.objects[door.id].get("open",false) and db.area=="bay" and not game.mode, "Physical actions cannot open a door on a different island")
    await doorway(hut.id, hut.id)
    if game.busy:await done();return
    check(game.stage.nodes.has(door.id) and not db.objects[door.id].get("open",false), "Door is closed on arrival")
    game.use_world(door.id)
    await wait_for_walk()
    check(db.objects[door.id].get("open",false), "Approach and open the door from inside")
    await doorway("cottage", "cottage")
    if game.busy:await done();return
    await doorway("printshop", "printshop")
    if game.busy:await done();return
    await doorway("printshop","bay","Step outside")
    if game.busy:await done();return
    await doorway(hut.id, hut.id)
    if game.busy:await done();return
    game.use("@exit")
    await pause(1.0)
    check(db.area==remote and game.stage.nodes.has(hut.id) and not game.busy, "Exit to the new house’s island")
    game.stage.home()
    await keyboard(KEY_B)
    await pause()
    var before: float = game.stage.zoom
    var center: Vector2 = game.stage.plan_center
    game.stage.plan_zoom = 38.
    game.stage.plan_pitch = 67.
    game.stage.orbit = 2.
    await hit(game.ui.screen.size*.5, MOUSE_BUTTON_MIDDLE)
    check(game.stage.plan_zoom==13.8 and game.stage.plan_pitch==52. and game.stage.orbit==0., "Middle button resets the active Builder camera")
    check(game.stage.zoom==before and game.stage.plan_center==center, "Walking zoom and build plot are preserved")
    game.close_all()
    await drop_on_computer()
    await done()


func drop_on_computer():
    var dir: String = game.qa_path.path_join("Drop files")
    DirAccess.make_dir_recursive_absolute(dir)
    var path: String = dir.path_join("Rocks.md")
    var f := FileAccess.open(path, FileAccess.WRITE)
    f.store_string("Kept at the shore.")
    f.close()
    check(not db.transfer("pocket_usb","shore"),"Insert a drive in the computer")
    game.open("storage", {"id":"shore"})
    await pause()
    var original: int = db.objects.size()
    game.get_window().files_dropped.emit(PackedStringArray([path]))
    var limit := Time.get_ticks_msec()+6200
    while db.objects.size()==original and Time.get_ticks_msec()<limit:await process_frame
    check(db.inside("pocket_usb").any(func(o):return o.get("filename","")=="Rocks.md"), "Files dropped on an open USB port follow the inserted drive")
    check(not db.inside("bag").any(func(o):return o.get("filename","")=="Rocks.md"),"No duplicate in Pockets")
    check(FileAccess.get_file_as_string(path)=="Kept at the shore.", "Windows original unchanged")

