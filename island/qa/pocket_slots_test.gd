extends "res://qa/ui_test.gd"
## Exercise fixed positions with game inputs, real file imports and a separate save.

func tap(id: String) -> bool:
    await create_timer(.26).timeout
    var node: Control = game.ui.screen.find_child(id,true,false)
    if not node or not node.is_visible_in_tree():
        check(false,"Missing control "+id)
        return false
    await click(node)
    await process_frame
    return true

func size_to(n: int) -> bool:
    game.open("settings")
    if n==3:await capture("pocket-options")
    if not await tap("PocketSettings"):return false
    if not await tap("PocketCount%d"%n):return false
    if n==3:await capture("pocket-settings")
    if not await tap("ApplyPockets"):return false
    game.close_all()
    await process_frame
    check(db.pocket_slots==n and game.ui.quickbar.get_child_count()==n,"Exactly %d circles"%n)
    return db.pocket_slots==n

func exercise():
    await boot()
    var ui = game.ui
    var original:Array=ui.quick.duplicate()
    check(original==["pocket_usb","frame","travel","globe","gift_tape","gift_record"],"The first six starter items match their numbers")
    check(db.inside(db.LOCKER).size()==2,"Extra welcome copies stay apart")
    if not await size_to(3):await done();return
    check(ui.quick==original.slice(0,3) and db.inside(db.LOCKER).size()==5,"Only the removed slots go to Locker")
    var before:int=db.revision
    check(db.transfer("gift_letter","bag")==db.POCKET_FULL and db.revision==before,"No fourth item in a three-slot pocket")
    check(db.transfer_files({"gift_letter":db.LOCKER},"bag").has("error"),"Batch transfers respect capacity")
    check(db.pin_sources("studio",[{"relative":"sample.txt"}]).has("error"),"Pins respect capacity")
    await keyboard(KEY_1)
    game.use("shore")
    game.close_all()
    await create_timer(.3).timeout
    check(ui.quick==["","frame","travel"] and not db.hand,"Using slot one leaves slots two and three exactly where they were")
    check(ui.quickbar.get_child(0).get_meta("carry_id","")=="" and ui.quickbar.get_child(1).get_meta("carry_id","")=="frame","The empty circle has no previous drag target")
    await capture("pocket-gap")
    await keyboard(KEY_2)
    check(db.hand=="frame" and ui.quick==["","frame","travel"],"Holding slot two keeps the gap")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_4)
    check(not db.hand and not game._choosing_file(),"Disabled number keys have no action")
    await keyboard(KEY_I)
    await capture("pocket-grid")
    check(game.modules.pockets.grid.get_child_count()==3,"Pockets also shows the gap")
    var tile:Control=game.modules.pockets.grid.get_child(0)
    check(game._file_destination(tile.get_global_rect().get_center(),false).spot.get("pocket")==0,"File drops also recognize empty numbered tiles")
    if not await tap("LockerTab"):await done();return
    await capture("pocket-locker")
    check(game.modules.pockets.item_buttons.has("gift_letter"),"Locker items can be retrieved explicitly")
    check(game._file_destination(Vector2.ZERO,false).holder==db.LOCKER,"A drop in Locker stays out of the pockets")
    game.close_all()
    check(not db.transfer("gift_letter","bag") and ui.quick==["gift_letter","frame","travel"],"A new pickup fills only the free slot")
    if not await tap("PocketSlot1"):await done();return
    if not await tap("PocketSlot1"):await done();return
    if not await tap("StoreInLocker"):await done();return
    check(not db.hand and ui.quick==["","frame","travel"],"Storing the held item frees the slot and hands")
    if not await size_to(10):await done();return
    check(ui.quick.count("")==8 and ui.quick[1]=="frame","Expanding adds empty circles without pulling from Locker")
    game.open("item",{"id":"travel"})
    if not await tap("MovePocket") or not await tap("ChoosePocket2"):await done();return
    check(ui.quick.slice(0,3)==["","travel","frame"],"Move to slot swaps only the chosen pair")
    game.close_all()
    check(not db.undo() and ui.quick.slice(0,3)==["","frame","travel"],"Slot swap can be undone without closing gaps")
    await create_timer(.28).timeout
    var last:Control=ui.quickbar.get_child(9)
    var at:Vector2=last.get_global_rect().get_center()
    var dest:Dictionary=game._file_destination(at,true)
    check(dest.spot.get("pocket")==9,"A direct file drop targets the tenth circle")
    var path:String=db.root.path_join("slot-ten.txt")
    var file:=FileAccess.open(path,FileAccess.WRITE)
    file.store_string("Puffin Bay")
    file.close()
    game.service.queue_import(PackedStringArray([path]),dest.holder,"import",dest.spot)
    var deadline:=Time.get_ticks_msec()+6000
    while Time.get_ticks_msec()<deadline and not ui.quick[9]:await process_frame
    check(ui.quick[9]!="" and not ui.quick[0],"The copied file skips earlier holes")
    await keyboard(KEY_0)
    check(db.hand==ui.quick[9] and db.hand!="","Zero selects pocket ten")
    await capture("pocket-ten")
    var saved:Dictionary=JSON.parse_string(db.native.load_island())
    check(saved.pocket_slots==10 and saved.objects.frame.slot==1 and saved.objects.travel.slot==2,"An island reload keeps the capacity and positions")
    game.equip("")
    if not await size_to(1):await done();return
    check(ui.quick==[""] and not db.inside("bag"),"The last empty circle stays empty")
    check(not db.transfer("gift_snap","bag") and not db.transfer("gift_snap","daylight",true),"A full pocket can still swap a photo")
    check(ui.quick==["gift_picture"],"The old print returns to the vacated slot")
    var stored:int=db.inside(db.LOCKER).size()
    var second:String=db.root.path_join("additional.txt")
    FileAccess.open(second,FileAccess.WRITE).store_string("Second arrival")
    game.service.queue_import(PackedStringArray([second,path]))
    deadline=Time.get_ticks_msec()+6000
    while Time.get_ticks_msec()<deadline and db.inside(db.LOCKER).size()<stored+2:await process_frame
    check(ui.quick==["gift_picture"] and db.inside(db.LOCKER).size()==stored+2,"A completed batch cannot overwrite a full pocket or grow the bar")
    check(not db.transfer("gift_picture",db.LOCKER) and ui.quick==[""],"Emptying the last pocket never pulls a waiting delivery")
    var pair: Array=[]
    for id in ["frame","travel"]:
        var item:Dictionary=db.objects[id].duplicate(true)
        item.group="packed"
        pair.append(item)
    check(not db.change({"put":pair}) and db.move_stored_group("frame","bag")==db.POCKET_FULL and ui.quick==[""],"A stored group needs enough room for every piece")
    check(not db.change(db.pocket_resize(2)) and not db.move_stored_group("travel","bag") and ui.quick==["frame","travel"],"A whole group can be retrieved after expanding")
    check(not db.change(db.pocket_resize(1)) and ui.quick==[""] and db.objects.frame.holder==db.LOCKER and db.objects.travel.holder==db.LOCKER,"Resizing never splits a group or fills a vacated slot")
    await done()
