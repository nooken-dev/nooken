extends "res://qa/ui_test.gd"

func exercise():
    await boot()
    prepare_pockets(["gift_snap","gift_letter"])
    var pockets=game.modules.pockets
    await keyboard(KEY_I)
    check(game.mode=="bag" and control("PocketsWindow") and not control("MenuRail"),"I opens Pockets in its own window")
    await capture("bag")
    game.open("customize",{"id":"pocket_usb"})
    await create_timer(.38).timeout
    var next := (int(db.objects.pocket_usb.style)+1)%6
    var target := "Finish_style_%d" % next
    var swatch := control(target) as Button
    check(swatch and not swatch.find_child("FinishCheck",true,false),"A different finish is available")
    if swatch:
        swatch.grab_focus()
        await process_frame
        var scroll := control("FinishScroll") as ScrollContainer
        var preview := control("FinishPortrait") as TextureRect
        var done_button := control("FinishDone")
        var at := swatch.get_global_rect()
        var before := preview.texture
        var offset := scroll.scroll_vertical
        check(not scroll.is_ancestor_of(done_button) and done_button.global_position.y >= scroll.get_global_rect().end.y,
            "Done stays below the scrolling finish choices")
        await keyboard(KEY_ENTER)
        await create_timer(.38).timeout
        check(is_instance_valid(swatch) and swatch==control(target) and swatch.get_global_rect().is_equal_approx(at) and
            scroll.scroll_vertical==offset and done_button==control("FinishDone"),
            "Changing a finish preserves the hit target, controls and scroll position")
        check(is_instance_valid(preview) and preview.texture!=before and
            (control("FinishName_style") as Label).text==swatch.tooltip_text,
            "The item art and visible finish name follow the chosen color")
        check(db.objects.pocket_usb.style==next and swatch and swatch.has_focus() and
            swatch.accessibility_name.ends_with(", selected") and swatch.find_child("FinishCheck",true,false),
            "Applying a finish keeps the selected swatch focused and marked")
        check(game.ui.overlay.find_children("FinishCheck","Panel",true,false).size()==1,
            "Exactly one finish is selected on an item")
    await keyboard(KEY_ESCAPE)
    await create_timer(.38).timeout
    check(game.mode=="bag","Return to Pockets after customizing the drive")
    await click(pockets.item_buttons.gift_tape)
    check(game.mode=="item","Click a cassette to inspect it")
    await capture("inspect")
    game.close_all()
    game.use_world("trunk")
    await wait_for_walk()
    await capture("storage")
    var store:Button=control("StoreHere_gift_letter")
    var take:Button=control("MoveToPockets_gift_code")
    check(store.size.x==take.size.x and store.get_meta("button_symbol")=="back" and take.get_meta("button_symbol")=="forward",
        "Transfer actions align and point at the receiving pane")
    store.grab_focus()
    await click(control("StoreHere_gift_letter"))
    check(db.objects.gift_letter.holder=="trunk","Stored a letter in the physical case")
    await create_timer(.38).timeout
    check(pockets.panes[1].moves.any(func(button):return button.has_focus()),
        "The next compatible transfer stays in reach after a move")
    await click(control("MoveToPockets_gift_code"))
    check(db.objects.gift_code.holder=="bag","Took a cartridge from the chest")
    await create_timer(.38).timeout
    await click(pockets.item_buttons.gift_letter)
    check(game.mode=="item" and db.objects.gift_letter.holder=="trunk","Clicking the item opens details without moving it")
    await keyboard(KEY_ESCAPE)
    await create_timer(.38).timeout
    await _import_through_chooser()
    game.close_all()
    game.open("item",{"id":"gift_letter"})
    await create_timer(.38).timeout
    await click(control("SendItem"))
    await create_timer(.38).timeout
    var filter:LineEdit=control("DestinationSearch")
    var usb:Button=control("SendTo_pocket_usb")
    check(game.mode=="send_to" and filter and filter.has_focus() and usb and usb.global_position.y<control("SendTo_shore_stick").global_position.y,
        "Send to focuses search and puts a carried USB before drives elsewhere")
    if filter:
        filter.text="pockets USB"
        filter.text_changed.emit(filter.text)
        check(usb.is_visible_in_tree() and not control("SendTo_shore_stick").is_visible_in_tree(),
            "Search destinations by both name and location")
        await keyboard(KEY_ESCAPE)
        check(game.mode=="item" and db.parent("gift_letter")=="trunk","Backing out of Send to keeps the original file in place")
    game.close_all()
    game.use("shore_keys")
    await capture("keys")
    var original=db.objects.shore_keys.style
    var cabinet := control("Finish_style_%d" % int(original))
    var letters := control("Finish_letters_4")
    check(letters and cabinet,"The keyboard editor offers separate finishes for the case and keys")
    if letters:
        letters.grab_focus()
        await keyboard(KEY_ENTER)
        check(letters==control("Finish_letters_4") and letters.has_focus() and cabinet==control(cabinet.name),
            "Changing keycaps preserves the keyboard editor and focus")
    check(db.objects.shore_keys.letters==4 and db.objects.shore_keys.style==original,"Recolour a key bank separately")
    await capture("keys_blue")
    game.close_all()
    await keyboard(KEY_F,true)
    await capture("locate")
    check(game.mode=="search","Open locate from keyboard")
    pockets.search_bar.text="North Point"
    pockets.search_bar.text_changed.emit("North Point")
    check(pockets.item_buttons.keys()==["gift_picture"],"Find a photograph inside a picture frame")
    game.close_all()
    game.open("album")
    await capture("album")
    game.close_all()
    game.open("customize",{"id":"cottage"})
    await capture("house_options")
    game.close_all()
    game.open("note")
    await capture("notes")
    game.close_all()
    game.use_world("shore_stick")
    await wait_for_walk()
    await capture("drive")
    await click(control("StoreHere_gift_snap"))
    check(db.objects.gift_snap.holder=="shore_stick","Store a photo in a USB")
    game.close_all()
    game.equip("pocket_usb")
    game.use("shore")
    await capture("desk")
    check(db.objects.pocket_usb.holder=="bag" and game.mode=="computer","A portable drive stays in Pockets when using a computer")
    game.close_all()
    await done()

func control(node_name:String)->Control:
    return game.ui.overlay.find_child(node_name,true,false)

func _import_through_chooser():
    var path:String=game.qa_path.path_join("test-storage-import.txt")
    var file:=FileAccess.open(path,FileAccess.WRITE)
    file.store_string("test storage import")
    file.close()
    await click(control("ImportFiles"))
    var picker=game.file_picker
    check(is_instance_valid(picker) and picker._action==FileDialog.FILE_MODE_OPEN_FILES
        and picker._title=="Import files into "+db.title("trunk"),"Import files opens the chooser for this chest")
    if not is_instance_valid(picker):return
    picker._native_done(true,PackedStringArray([path]),-1)
    for i in 100:
        await create_timer(.04).timeout
        if not game.service.delivering and game.service.deliveries.is_empty():break
    check(db.inside("trunk").any(func(item):return item.get("filename","")==path.get_file())
        and FileAccess.get_file_as_string(path)=="test storage import","The chooser copies the file into the chest and preserves the original")

