extends "res://qa/editor_test.gd"
## Link real files to objects. All data and ZIP targets live inside this
## synthetic project. The test restarts the engine to exercise cold opens.
const CODE="harbour.ts"
const BASE="export const tide = 4\nexport const hour = 11\nexport const pier = 'Spruce'\n"
const DIRTY="export const tide = 7\nexport const hour = 11\nexport const pier = 'Fir'\n"
const DISK="export const newPier = 'Headland'"
var suffix:=""
var drawer
var key:=""
var drive:="pocket_usb"
var pin:=""

func settle(t:=.24):
    await create_timer(t).timeout
    await RenderingServer.frame_post_draw

func field(id):
    return game.ui.overlay.find_child(id,true,false)

func markers():
    return db.objects.values().filter(func(o):return o.kind=="code_pin")

func bag_pin():
    for marker in markers():
        if marker.holder=="bag":return marker.id
    return ""

func disk():
    return FileAccess.get_file_as_string(db.projects.studio.path.path_join(CODE)).replace("\r","")

func _at():
    return await until("ed.getPosition()?.lineNumber===3 && ed.getPosition()?.column===14")

func exercise():
    var restore="--restore" in OS.get_cmdline_user_args()
    var marker=profile_root().path_join("pins-run.txt")
    var path=FileAccess.get_file_as_string(marker).strip_edges() if restore else ""
    if restore and (path.get_base_dir()!=profile_root() or not path.get_file().begins_with("ui-")):
        printerr("FAIL Invalid QA profile")
        quit(1)
        return
    await boot(path)
    if not restore:prepare_pockets()
    desk=game.modules.editor
    drawer=game.modules.drawer
    suffix="_small" if root.size.x<1200 else ""
    key="studio"
    if restore:
        await restart()
        return
    FileAccess.open(marker,FileAccess.WRITE).store_string(db.root)
    save(CODE,BASE)
    save("coast.md","A morning by the harbour")
    save("colour.jpg","not source code")
    game.open("drawer",{"id":drive,"from_island":false})
    for i in 32:
        if not drawer.loading:break
        await settle(.1)
    await settle()
    check(drawer.cards.has(CODE) and drawer.cards.has("coast.md"),"Project drawer shows two saved documents")
    if failures:await done();return
    await click(drawer.cards[CODE])
    await settle()
    check(drawer.controls.pin.visible and not drawer.controls.pin.disabled,"One saved code file is pinnable")
    await click(drawer.cards["colour.jpg"])
    check(not drawer.controls.pin.visible,"Mixed binary selection cannot be confused with project code")
    await click(drawer.cards["colour.jpg"])
    await click(drawer.cards["coast.md"])
    await settle()
    await capture("drawer_pins"+suffix)
    await click(drawer.controls.pin)
    await settle()
    check(drawer.modal_kind=="pins" and is_instance_valid(field("MakeSourcePins")),"Creating live project shortcuts needs approval")
    if failures:await done();return
    await capture("review_pins"+suffix)
    await keyboard(KEY_ESCAPE)
    check(drawer.modal_kind.is_empty() and not markers(),"Escape cancels without creating links")
    await click(drawer.controls.pin)
    await settle()
    await click(field("MakeSourcePins"))
    await settle()
    check(markers().size()==2 and db.inside(drive).size()==2,"The whole selection goes directly to USB")
    if failures:await done();return
    var one:Dictionary=markers().filter(func(o):return o.relative==CODE)[0]
    check(not one.has("asset") and one.project==key and not one.has("text") and one.line==1 and disk()==BASE,"A shortcut has an identity and a position without file bytes")
    check(db.pin_sources(key,[{"relative":CODE},{"relative":"../outside.txt"}],drive).has("error") and markers().size()==2,"Reject an invalid batch without saving its first pin")
    check(db.transfer("gift_snap",drive)=="","Share a USB drive with a copied photograph")
    game.open("storage",{"id":drive})
    await capture("source_drive"+suffix)
    var zip=db.root.path_join("test-export.zip")
    game.service.export_item(drive,zip)
    for i in 40:
        if not game.service.active_transfer:break
        await settle(.07)
    var z:=ZIPReader.new()
    var ok=z.open(zip)==OK
    check(ok and z.get_files().size()==1 and z.get_files()[0].ends_with(".jpg"),"Only the photo is exported, neither link nor source leaves the project")
    if ok:z.close()
    game.open("item",{"id":one.id})
    await capture("pin_detail"+suffix)
    await click(field("OpenSource"))
    var ready=await until(READY+" && ed.getValue().includes('Spruce')",9000)
    check(ready==true and db.active==key,"Open the live file while leaving the pin on the drive")
    if not ready:await done();return
    await js("(ed.setPosition({lineNumber:3,column:14}),$s('#source-pin').click())")
    check(await until("$s('#confirm')?.open && $s('#confirm-body').innerText.includes('Line 3, column 14')")==true,"A Workbench pin offers the exact caret")
    await js("$s('#cancel').click()")
    await settle(.2)
    check(not bag_pin() and disk()==BASE,"Cancelling the editor pin writes nothing")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'p',code:'KeyP',ctrlKey:true,altKey:true,cancelable:true}))")
    check(await until("$s('#confirm')?.open")==true,"Ctrl Alt P opens the confirmation")
    if failures:await done();return
    await settle()
    check(await Native.save(game,desk,"workbench.png",OUT+"pin_dialog"+suffix+".png"),"Capture the live code shortcut dialog")
    await js("$s('#positive').click()")
    for i in 40:
        if bag_pin():break
        await settle(.06)
    pin=bag_pin()
    check(pin!="" and db.objects[pin].line==3 and db.objects[pin].column==14 and not db.objects[pin].has("asset"),"The editor creates an accurate source pin in Pockets")
    if not pin:print(await js("document.body.innerText.slice(-620)"));await done();return
    await js("ed.setValue("+JSON.stringify(DIRTY)+")")
    await js("ed.setPosition({lineNumber:1,column:2})")
    await desk.prepare_quit()
    await js("$s('#source-pin').click()")
    await settle()
    check(desk.dirty() and await js("!$s('#confirm').open")==true and markers().size()==3 and disk()==BASE,"No implicit save when pinning unsaved work")
    game.modules.studio.activate("paper")
    game.use(pin)
    check(await _at()==true and db.active==key,"Follow a pin from another corner to its line")
    check(await js("ed.getValue().replaceAll('\\r','')==="+JSON.stringify(DIRTY))==true and desk.dirty() and disk()==BASE,"Reopening the position preserves current edits")
    await js("$s('#save').click()")
    check(await until("!$s('.tab.active.dirty')")==true and disk()==DIRTY,"Explicitly saving a pin edits the live project file")
    await js("ed.setPosition({lineNumber:1,column:3})")
    await desk.prepare_quit()
    game.close_all()
    await settle()
    check(db.transfer(pin,"trunk")=="" and db.transfer(pin,"bag")=="","The source pin fits ordinary storage too")
    game.open("search",{"query":db.projects[key].name,"category":"Files"})
    await settle()
    check(game.modules.pockets.item_buttons.has(pin),"Search finds the marker by project after moving it")
    game.close_all()
    var desk_pos=db.create("desk","pin_desk",Vector2(14,6),-.18,1)
    var next=db.objects[pin].duplicate(true)
    next.merge({"holder":"","on":"pin_desk","x":.75,"y":db.catalog.desk.size[2],"z":-.08,"yaw":-.09},true)
    var pc=db.create("computer","pin_pc",Vector2(-.3,-.18),0.,1)
    pc.merge({"on":"pin_desk","y":db.catalog.desk.size[2],"project":key},true)
    var keys=db.create("keyboard","pin_keys",Vector2(-.35,.26),0.,1)
    keys.merge({"on":"pin_desk","y":db.catalog.desk.size[2],"computer":"pin_pc"},true)
    var problem=db.change({"put":[desk_pos,pc,keys,next]},true)
    check(not problem and game.stage.nodes.has(pin),"A new desk supports the actual source marker "+problem)
    if problem:await done();return
    game.stage.go_to(pin)
    game.stage.zoom=5.6
    game.stage.pitch=26.
    game.stage.snap_view()
    await settle(.35)
    await capture("source_desk"+suffix)
    var at=game.stage.camera.unproject_position(game.stage.nodes[pin].to_global(Vector3(0,.25,0)))
    check(game.stage.pick(at)==pin,"Marker can be picked independently of its supporting desk")
    game.modules.studio.activate("paper")
    await done()

func restart():
    check(db.active=="paper" and markers().size()==3,"All three links and the second corner persist")
    for marker in markers():
        if marker.on=="pin_desk":pin=marker.id
    check(pin!="" and db.objects[pin].line==3 and disk()==DIRTY,"Restore the project reference and exact desk position")
    if not pin:await done();return
    var path=db.projects[key].path.path_join(CODE)
    FileAccess.open(path,FileAccess.WRITE).store_string(DISK)
    var at=game.stage.camera.unproject_position(game.stage.nodes[pin].to_global(Vector3(0,.25,0)))
    check(game.stage.pick(at)==pin,"Pick the restored marker through the world")
    await hit(at)
    await wait_for_walk()
    await settle(.52)
    check(game.mode=="editor" and db.active==key,"Clicking the desk marker switches corner and opens Workbench")
    if game.mode!="editor":await done();return
    var ready=await until(READY+" && ed.getValue().includes('Headland')",9000)
    check(ready==true,"An external edit is visible on cold open")
    if not ready:await done();return
    check(await until("ed.getPosition().lineNumber===1 && ed.getPosition().column===ed.getModel().getLineMaxColumn(1)")==true,"A removed line resolves to the end of the shorter file")
    game.close_all()
    check(db.shelve({pin:"pin_desk"}).is_empty() and db.archive.has(pin),"Archive the live marker")
    check(db.retrieve([pin],false).is_empty() and db.objects[pin].on=="pin_desk","Restore the original tabletop position")
    check(not db.change({"remove":[pin]}) and disk()==DISK,"Removing a marker leaves the source file untouched")
    await done()

