extends "res://qa/ui_test.gd"

func exercise():
    await boot()
    prepare_pockets(["gift_snap","gift_letter"])
    var pockets=game.modules.pockets
    await keyboard(KEY_I)
    check(game.mode=="bag" and control("PocketsWindow") and not control("MenuRail"),"I opens Pockets in its own window")
    await capture("bag")
    await click(pockets.item_buttons.gift_tape)
    check(game.mode=="item","Click a cassette to inspect it")
    await capture("inspect")
    game.close_all()
    game.use_world("trunk")
    await wait_for_walk()
    await capture("storage")
    await click(control("StoreHere_gift_letter"))
    check(db.objects.gift_letter.holder=="trunk","Stored a letter in the physical case")
    await create_timer(.38).timeout
    await click(control("MoveToPockets_gift_code"))
    check(db.objects.gift_code.holder=="bag","Took a cartridge from the chest")
    await create_timer(.38).timeout
    await click(pockets.item_buttons.gift_letter)
    check(game.mode=="item" and db.objects.gift_letter.holder=="trunk","Clicking the item opens details without moving it")
    await keyboard(KEY_ESCAPE)
    await create_timer(.38).timeout
    await _import_through_chooser()
    game.close_all()
    game.use("shore_keys")
    await capture("keys")
    var original=db.objects.shore_keys.style
    pockets._style(db.objects.shore_keys,"letters",4)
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
    await capture("connected")
    check(db.objects.pocket_usb.holder=="shore" and game.mode=="storage","Physical PC accepts a drive and shows its contents")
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

