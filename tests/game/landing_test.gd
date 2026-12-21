extends "res://qa/carry_test.gd"
## Feed a Windows drop at a calculated viewport pixel. The pointer is
## synthetic. Hit testing, disk copies, transactions and models are live.
const RACK := "arrival_case"
var folder := ""


func file(name: String) -> String:
    var path := folder.path_join(name)
    var f := FileAccess.open(path,FileAccess.WRITE)
    f.store_string("Postcards · " + name)
    f.close()
    return path


func lookup(name: String) -> Dictionary:
    for item in db.objects.values():
        if item.get("filename","")==name:return item
    return {}


func idle():
    var until := Time.get_ticks_msec()+6400
    while (game.service.delivering or game.service.deliveries) and Time.get_ticks_msec()<until:
        await process_frame
    await create_timer(.16).timeout


func drop(path: String, at: Vector2, why: String):
    await move(at)
    var before: int = db.revision
    game._drop_at(PackedStringArray([path]),at)
    await idle()
    var o:=lookup(path.get_file())
    if not o:printerr("FAIL No delivery for ", why, " at ", at)
    check(not o.is_empty() and before+1 == db.revision, "One save for " + why)
    return o


func exercise():
    var marker := profile_root().path_join("delivery-run.txt")
    var restore: bool = "--restore" in OS.get_cmdline_user_args()
    var path := FileAccess.get_file_as_string(marker).strip_edges() if restore else ""
    if restore and (path.get_base_dir()!=profile_root() or not path.get_file().begins_with("ui-")):
        printerr("FAIL Invalid test profile")
        quit(1)
        return
    await boot(path)
    if not restore:prepare_pockets()
    stage=game.stage
    folder=db.root.path_join("Shore")
    if restore:
        var ground:=lookup("Exhibit.md")
        var on_desk:=lookup("Palette.ts")
        var print:=lookup("Pier photo.jpg")
        check(ground.get("area")=="bay" and not ground.get("holder","?") and absf(ground.x+1.15)<.005,"Exact ground coordinates survive restart")
        check(on_desk.get("on")=="deck" and absf(on_desk.y-db.spec("deck").size[2])<.001,"Desk has its original code file")
        check(print.get("on")==RACK and print.y>.1 and stage.nodes.has(print.id),"Photo is still on a physical shelf after restart")
        check(lookup("Waves.txt").holder=="bag","Changed support fallback persists")
        check(lookup("Across the stream.txt").get("holder")=="bag","A copy aimed at water stays in Pockets after restart")
        await done()
        return
    FileAccess.open(marker,FileAccess.WRITE).store_string(db.root)
    DirAccess.make_dir_recursive_absolute(folder)
    stage.arrive("bay",Vector2(-3.06,5.96),PI)
    stage.pitch=49.
    stage.orbit=.55
    stage.snap_view()
    await create_timer(.35).timeout
    var open := plane(Vector3(-1.17,0.,4.93))
    check(stage.pick(open,"drop")=="","Visible ground at the drop pixel")
    var ground:Dictionary = await drop(file("Exhibit.md"), open, "ground placement")
    check(not ground.get("holder","?") and ground.area == "bay" and absf(ground.x+1.15)<.001 and absf(ground.z-4.95)<.001,"Physical note lands on the pointed-at coordinates")
    if failures:
        print("Ground ",ground)
        await done()
        return
    check(stage.nodes.has(ground.id) and absf(ground.yaw-.55)<.001,"Real prop faces the original camera")
    var original_hash := FileAccess.get_sha256(folder.path_join("Exhibit.md"))
    await keyboard(KEY_Z,true)
    check(db.objects[ground.id].holder=="bag" and db.objects[ground.id].asset==ground.asset and not stage.nodes.has(ground.id),"Undo retrieves the copy into Pockets")
    await keyboard(KEY_Y,true)
    check(db.objects[ground.id]==ground and stage.nodes.has(ground.id),"Redo restores the exact pose")
    check(original_hash==FileAccess.get_sha256(folder.path_join("Exhibit.md")),"Undo never changes the Windows original")
    check(not db.transfer("debug_console","bag"),"Clear the desktop drop target")
    var table:Vector3 = db.world_transform(db.objects.deck)*Vector3(-.13,db.spec("deck").size[2],.46)
    var desk := plane(table)
    check(stage.pick(desk,"drop")=="deck","Visible desk under the pointer")
    await move(desk)
    game._drop_at(PackedStringArray([file("Palette.ts")]),desk)
    # Change the camera before allowing the background import to finish.
    stage.orbit=-.42
    stage.snap_view()
    await idle()
    var code:=lookup("Palette.ts")
    check(code.get("on")=="deck" and code.kind=="code" and absf(code.y-db.spec("deck").size[2])<.001,"Place code on an angled tabletop")
    if code.get("on")=="deck":
        check(absf(code.x+.125)<.001 and absf(code.yaw-.30)<.001,"Use the saved ray, never the later camera pose")
    else:print("Desk ",code)
    var armed:Dictionary=await drop(file("Printed.md"), quick("pocket_usb"), "quick drive")
    check(armed.get("holder")=="pocket_usb","A Windows file can go directly to an island USB shortcut")
    var placed:Dictionary=db.create("display_rack",RACK,Vector2(13.6,6.),.23,0)
    check(not db.change({"put":[placed]}),"Install display rack")
    stage.arrive("bay",Vector2(12.88,8.05),PI)
    stage.pitch=18.
    stage.zoom=7.
    stage.orbit=.23
    stage.snap_view()
    await create_timer(.52).timeout
    var support:Transform3D=db.world_transform(placed)
    var p:=plane(support*Vector3(-.42,1.01,0.))
    check(stage.pick(p,"drop")==RACK,"Display shelf beneath pointer")
    var src:=folder.path_join("Pier photo.jpg")
    check(DirAccess.copy_absolute(db.root.path_join("Welcome/South pier.jpg"),src)==OK,"Real photo input")
    var picture:Dictionary=await drop(src,p,"shelf placement")
    check(picture.get("on")==RACK and picture.kind=="photo" and picture.y>0.,"Display a dropped JPEG on the chosen shelf")
    if picture.get("on")!=RACK:print("Photo ",picture)
    await capture("arrival_drop")
    p=plane(support*Vector3(.6,1.01,0.))
    await move(p)
    game._drop_at(PackedStringArray([file("Waves.txt")]),p)
    var edit:=placed.duplicate(true)
    edit.x=14.
    edit.yaw=-.49
    check(not db.change({"put":[edit]}),"Move display before copy finishes")
    await idle()
    check(lookup("Waves.txt").get("holder")=="bag","Moved destination safely puts this new copy in Pockets")
    check(db.objects[picture.id].on==RACK,"Existing photos stay mounted as the display moves")
    var covered:=plane(Vector3(11.45,0.,6.12))
    await move(covered)
    game._drop_at(PackedStringArray([file("Cove.md")]),covered)
    stage.arrive("cottage",Vector2(.0,2.5),.0)
    await idle()
    check(lookup("Cove.md").get("holder")=="bag","Switching areas never sends a drop to a different room")
    stage.arrive("bay",Vector2(12.88,8.05),PI)
    check(not db.change({"tiles":{"bay:11:6":{"kind":"water","style":1}}}),"Paint a clear stream tile")
    var wet:=plane(Vector3(11.45,0.,6.12))
    var copy: Dictionary=await drop(file("Across the stream.txt"),wet,"import aimed at water")
    check(copy.get("holder")=="bag" and not stage.nodes.has(copy.id),"A file dropped at water is copied safely to Pockets")
    await done()

