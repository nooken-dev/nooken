extends "res://qa/ui_test.gd"
## Exercise fixed positions with game inputs, real file imports and a separate save.

func capture(tag: String):
    if DisplayServer.get_name() == "headless":
        await create_timer(.28).timeout
    else:
        await super.capture(tag)

func tap(id: String) -> bool:
    await create_timer(.26).timeout
    var node: Control = game.ui.screen.find_child(id,true,false)
    if not node or not node.is_visible_in_tree():
        check(false,"Missing control "+id)
        return false
    var ancestor := node.get_parent()
    while ancestor:
        if ancestor is ScrollContainer:
            ancestor.ensure_control_visible(node)
            await process_frame
        ancestor = ancestor.get_parent()
    await click(node)
    await process_frame
    return true

func size_to(n: int) -> bool:
    game.open("bag")
    if n==3:await capture("pocket-options")
    if not await tap("PocketSettings"):return false
    await create_timer(.28).timeout
    var count := game.ui.screen.find_child("PocketCount%d"%n,true,false) as Button
    var apply := game.ui.screen.find_child("ApplyPockets",true,false) as Button
    var cancel := game.ui.screen.find_child("CancelPocketCount",true,false) as Button
    if not count or not apply or not cancel:
        check(false,"The pocket count editor has stable controls")
        return false
    var bounds:=count.get_global_rect()
    var footer:=apply.get_global_rect()
    # Change direction before the previous fade finishes, then return to
    # the saved value. Neither the old animation nor Tab may expose Apply.
    var first:Button=game.ui.screen.find_child("PocketCount1",true,false)
    first.pressed.emit()
    var heading:Label=game.ui.screen.find_child("PocketPreviewTitle",true,false)
    check(heading.text.ends_with("1 pocket slot"),"The preview spells out a single slot without relying on color")
    count.pressed.emit()
    game.ui.screen.find_child("PocketCount%d"%db.pocket_slots,true,false).pressed.emit()
    cancel.grab_focus()
    await keyboard(KEY_TAB)
    check(apply.disabled and not apply.has_focus(),"Returning to the saved count skips disabled Apply")
    if not await tap("PocketCount%d"%n):return false
    await create_timer(.2).timeout
    var sample := game.ui.screen.find_child("PocketPreview%d"%n,true,false) as Control
    check(sample and sample.is_visible_in_tree() and not sample is BaseButton and sample.focus_mode==Control.FOCUS_NONE
        and not game.ui.screen.find_child("ChoosePocket1",true,false),"A count preview has no slot actions")
    var visible:=0
    for index in db.MAX_POCKETS:
        var cell:Control=game.ui.screen.find_child("PocketPreview%d"%(index+1),true,false)
        if cell.visible and is_equal_approx(cell.modulate.a,1.):visible+=1
    var expected:="1 pocket slot" if n==1 else "%d pocket slots"%n
    check(visible==n and heading.text.ends_with(expected),"The last count wins when a fade reverses")
    check(is_instance_valid(count) and count.get_global_rect().is_equal_approx(bounds) and
        count.accessibility_name.ends_with(", selected"),"Selecting a count keeps the same control and announces the choice")
    check(is_instance_valid(apply) and apply.get_global_rect().is_equal_approx(footer) and not apply.disabled,
        "Apply stays in the footer as the preview changes")
    if not is_instance_valid(cancel):return false
    cancel.grab_focus()
    await keyboard(KEY_TAB)
    check(apply.has_focus(),"Tab reaches Apply after a change")
    if n==3:await capture("pocket-settings")
    if not await tap("ApplyPockets"):return false
    game.close_all()
    await process_frame
    check(db.pocket_slots==n and game.ui.quickbar.get_child_count()==n,"Exactly %d quick slots"%n)
    return db.pocket_slots==n

func _navigation() -> void:
    var ui = game.ui
    var buttons: Array = ui.quickbar.find_children("PocketSlot*","Button",true,false)
    check(buttons.size()==db.pocket_slots,"Every numbered pocket has an action")
    for page in ["settings","bag","quick_find"]:
        ui.quick_slot(0).grab_focus()
        game.open(page)
        check(game.mode==page and not ui.quick_slot(0).is_visible_in_tree() and not ui.quick_slot(0).has_focus(),
            "Opening "+page+" takes focus away from the pocket bar")
        game.close_all()
        await process_frame
        check(ui.quickbar.find_children("PocketSlot*","Button",true,false)==buttons and ui.quick_slot(0).is_visible_in_tree(),
            "An unchanged visit to "+page+" keeps all numbered pocket controls")

    # The hand can change independently of the island's inventory revision.
    game.open("bag")
    db.hand="pocket_usb"
    game.close_all()
    await process_frame
    var held: Button = ui.quick_slot(0)
    check(ui._held.visible and ui._held_title.text==db.title("pocket_usb")
        and held.global_position.y<ui.quick_slot(1).global_position.y,
        "Returning with a new hand updates the chip and lifts the occupied slot")
    game.open("item",{"id":"pocket_usb"})
    game.close_all()
    check(ui.quick_slot(0)==held and ui._held.visible,"Inspecting the held item preserves its lifted button")
    ui.quickbar.hide()
    game.open("settings")
    check(not ui._held.visible,"A hidden pocket row also hides the held item on navigation")
    ui.quickbar.show()
    game.close_all()
    check(ui._held.is_visible_in_tree(),"The held item returns with the pocket row")
    game.open("bag")
    db.hand=""
    game.close_all()
    await process_frame
    check(not ui._held.visible and ui.quick_slot(0).global_position.y==ui.quick_slot(1).global_position.y,
        "Returning with an empty hand lowers the slot and hides the chip")

    game.open("bag")
    ui.quick_slot(0).disabled=true
    game.close_all()
    var usb: Button = ui.quick_slot(0)
    check(not usb.disabled and usb.get_meta("carry_id","")=="pocket_usb" and usb.has_node("PocketArtwork")
        and usb.tooltip_text.contains("Drag to place or store") and usb.accessibility_name.contains(db.title("pocket_usb")),
        "A stale disabled action regains its artwork, name and drag target")

func exercise():
    await boot()
    var ui = game.ui
    check(ui.quick==["pocket_usb","","","","",""],"A fresh island starts with one carried USB drive")
    await _navigation()
    for id in ["frame","travel","globe","gift_tape","gift_record"]:
        check(db.parent(id)==db.UNNUMBERED_POCKETS and not db.transfer(id,"bag"),"Assign a numbered slot to "+id)
    var original:Array=ui.quick.duplicate()
    check(original==["pocket_usb","frame","travel","globe","gift_tape","gift_record"],"The six test items match their numbers")
    check(db.inside(db.UNNUMBERED_POCKETS).size()==2,"Extra welcome copies keep their unnumbered spots")
    if not await size_to(3):await done();return
    check(ui.quick==original.slice(0,3) and db.inside(db.UNNUMBERED_POCKETS).size()==5,"Keep the items from removed slots in Pockets")
    var before:int=db.revision
    check(db.transfer("gift_letter","bag")==db.POCKET_FULL and db.revision==before,"No fourth item in a three-slot pocket")
    check(db.transfer_files({"gift_letter":db.UNNUMBERED_POCKETS},"bag").has("error") and db.revision==before,
        "Batch moves leave files already in Pockets in their original spots")
    check(db.pin_sources("studio",[{"relative":"sample.txt"}]).has("error"),"Pins respect capacity")
    await keyboard(KEY_1)
    game.use("trunk")
    game.close_all()
    await create_timer(.3).timeout
    check(ui.quick==["","frame","travel"] and not db.hand,"Using slot one leaves slots two and three exactly where they were")
    check(ui.quick_slot(0).get_meta("carry_id","")=="" and ui.quick_slot(1).get_meta("carry_id","")=="frame","The empty circle has no previous drag target")
    await capture("pocket-gap")
    await keyboard(KEY_2)
    check(db.hand=="frame" and ui.quick==["","frame","travel"],"Holding slot two keeps the gap")
    check(ui._held.visible and ui._keycaps.held.get_child(0).text=="2"
        and ui.quick_slot(1).global_position.y < ui.quick_slot(0).global_position.y,
        "The held item shows its pocket shortcut and lifts its slot")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_4)
    check(not db.hand and not game._choosing_file() and not ui._held.visible,"Stowing an item clears the chip and disabled number keys have no action")
    await keyboard(KEY_I)
    await capture("pocket-grid")
    var pockets = game.modules.pockets
    check(pockets.grid.get_child_count()==3+db.inside(db.UNNUMBERED_POCKETS).size(),"Pockets shows the gap and the unnumbered items together")
    var tile:Control=game.modules.pockets.grid.get_child(0)
    check(game._file_destination(tile.get_global_rect().get_center(),false).spot.get("pocket")==0,"File drops also recognize empty numbered tiles")
    check(pockets.item_buttons.has("gift_letter") and not game.ui.screen.find_child("LockerTab",true,false),
        "Welcome files are visible directly in Pockets")
    check(game._file_destination(Vector2.ZERO,false).holder=="bag","A drop in Pockets uses the shared destination")
    pockets.search_bar.text="Letter from Pip"
    pockets.search_bar.text_changed.emit(pockets.search_bar.text)
    check(pockets.item_buttons.keys()==["gift_letter"],"The Pockets search includes unnumbered items")
    game.close_all()
    check(not db.transfer("gift_letter","bag") and ui.quick==["gift_letter","frame","travel"],"A new pickup fills only the free slot")
    if not await tap("PocketSlot1"):await done();return
    if not await tap("PocketSlot1"):await done();return
    if not await tap("MovePocket") or not await tap("ClearPocketSlot"):await done();return
    check(not db.hand and ui.quick==["","frame","travel"],"Storing the held item frees the slot and hands")
    if not await size_to(10):await done();return
    check(ui.quick.count("")==8 and ui.quick[1]=="frame","Expanding adds empty circles and keeps unnumbered items in place")
    game.open("item",{"id":"travel"})
    if not await tap("MovePocket"):await done();return
    check(game.ui.screen.find_child("ChoosePocket2",true,false) is Button and
        not game.ui.screen.find_child("PocketCount2",true,false),"Move to slot exposes only slot actions")
    var target:Button=game.ui.screen.find_child("ChoosePocket2",true,false)
    var art:=target.find_children("*","TextureRect",true,false).front() as TextureRect
    var number:=target.find_children("*","Label",true,false).front() as Label
    check(art and number and number.text=="2" and not art.get_global_rect().intersects(number.get_global_rect()),
        "Slot numbers leave the item artwork unobstructed")
    if not await tap("ChoosePocket2"):await done();return
    check(ui.quick.slice(0,3)==["","travel","frame"],"Move to slot swaps only the chosen pair")
    game.close_all()
    check(not db.undo() and ui.quick.slice(0,3)==["","frame","travel"],"Slot swap can be undone without closing gaps")
    await create_timer(.28).timeout
    var last:Control=ui.quickbar.get_child(9)
    var at:Vector2=last.get_global_rect().get_center()
    var dest:Dictionary=game._file_destination(at,true)
    check(dest.spot.get("pocket")==9,"A direct file drop targets the tenth slot")
    var path:String=db.root.path_join("slot-ten.txt")
    var file:=FileAccess.open(path,FileAccess.WRITE)
    file.store_string("Nooken")
    file.close()
    game.service.queue_import(PackedStringArray([path]),dest.holder,"import",dest.spot)
    var deadline:=Time.get_ticks_msec()+6000
    while Time.get_ticks_msec()<deadline and not ui.quick[9]:await process_frame
    check(ui.quick[9]!="" and not ui.quick[0],"The copied file skips earlier holes")
    await keyboard(KEY_0)
    check(db.hand==ui.quick[9] and db.hand!="" and ui._keycaps.held.get_child(0).text=="0",
        "Pocket ten uses the zero key and shows the same shortcut on the held item")
    await capture("pocket-ten")
    var saved:Dictionary=JSON.parse_string(db.native.load_island())
    check(saved.pocket_slots==10 and saved.objects.frame.slot==1 and saved.objects.travel.slot==2,"An island reload keeps the capacity and positions")
    game.equip("")
    if not await size_to(1):await done();return
    check(ui.quick==[""] and not db.inside("bag"),"The last empty circle stays empty")
    check(not db.transfer("gift_snap","bag") and not db.transfer("gift_snap","daylight",true),"A full pocket can still swap a photo")
    check(ui.quick==["gift_picture"],"The old print returns to the vacated slot")
    await process_frame
    var artwork: PanelContainer = ui.quick_slot(0).get_node_or_null("PocketArtwork")
    check(artwork != null and artwork.clip_children == CanvasItem.CLIP_CHILDREN_ONLY
        and artwork.get_theme_stylebox("panel").corner_radius_top_left == roundi(artwork.size.x * .5)
        and artwork.get_child(0).size.is_equal_approx(artwork.size),"The print fills a round artwork mask inside the slot")
    await capture("pocket-photo")
    var stored:int=db.inside(db.UNNUMBERED_POCKETS).size()
    var second:String=db.root.path_join("additional.txt")
    FileAccess.open(second,FileAccess.WRITE).store_string("Second arrival")
    game.service.queue_import(PackedStringArray([second,path]))
    deadline=Time.get_ticks_msec()+6000
    while Time.get_ticks_msec()<deadline and db.inside(db.UNNUMBERED_POCKETS).size()<stored+2:await process_frame
    check(ui.quick==["gift_picture"] and db.inside(db.UNNUMBERED_POCKETS).size()==stored+2,"A completed batch cannot overwrite a numbered slot or grow the bar")
    check(not db.transfer("gift_picture",db.UNNUMBERED_POCKETS) and ui.quick==[""],"Emptying the last slot never pulls a waiting delivery")
    var pair: Array=[]
    for id in ["frame","travel"]:
        var item:Dictionary=db.objects[id].duplicate(true)
        item.group="packed"
        pair.append(item)
    check(not db.change({"put":pair}) and db.move_stored_group("frame","bag")==db.POCKET_FULL and ui.quick==[""],"A stored group needs enough room for every piece")
    check(not db.change(db.pocket_resize(2)) and not db.move_stored_group("travel","bag") and ui.quick==["frame","travel"],"A whole group can be retrieved after expanding")
    check(not db.change(db.pocket_resize(1)) and ui.quick==[""] and db.objects.frame.holder==db.UNNUMBERED_POCKETS
        and db.objects.travel.holder==db.UNNUMBERED_POCKETS,"Resizing never splits a group or fills a vacated slot")
    check(not db.transfer("gift_letter","travel"),"Put a managed file in the unnumbered group's container")
    var letter:Dictionary=db.objects.gift_letter
    var content:String=db.root.path_join("Objects").path_join(letter.asset).path_join("content").path_join(letter.filename)
    var digest:=FileAccess.get_sha256(content)
    var reopened:Dictionary=JSON.parse_string(db.native.load_island())
    check(not reopened.get("recovered",true) and reopened.objects.frame.holder=="@locker"
        and reopened.objects.travel.holder=="@locker" and reopened.objects.frame.group=="packed"
        and reopened.objects.travel.group=="packed" and reopened.objects.gift_letter.holder=="travel"
        and reopened.objects.gift_letter.asset==letter.asset and not digest.is_empty() and FileAccess.get_sha256(content)==digest,
        "Reload the existing storage format with the group, child and managed file intact")
    await done()
