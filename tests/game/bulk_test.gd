extends "res://qa/ui_test.gd"
## A physical drive with 256 actual files. All sources are temporary,
## including a missing path in the middle of a Windows drop.
var pk
var folder: String
var drive := "pocket_usb"
var receipts := 0


func control(label: String) -> Control:
    return game.ui.overlay.find_child(label, true, false)


func settle(sec := .28):
    await create_timer(sec).timeout
    await RenderingServer.frame_post_draw


func delivered() -> bool:
    var until := Time.get_ticks_msec()+27000
    while (game.service.delivering or game.service.deliveries) and Time.get_ticks_msec()<until:
        await process_frame
    await settle()
    return not game.service.delivering and game.service.deliveries.is_empty()


func report_name(n: int) -> String:
    return "Field report for the quarterly harbor maintenance and ferry scheduling review %03d.md" % n


func inputs(first: int, count: int) -> PackedStringArray:
    var paths := PackedStringArray()
    for n in range(first,first+count):
        var path := folder.path_join(report_name(n))
        var file := FileAccess.open(path,FileAccess.WRITE)
        file.store_string("Field report · %d\n" % n)
        file.close()
        paths.append(path)
    return paths


func search(side: String, value: String):
    var field: LineEdit = control(side+"Filter")
    field.text = value
    field.text_changed.emit(value)
    await settle(.1)


func by_name(key: String) -> Dictionary:
    for item in db.objects.values():
        if item.get("filename", "") == key:return item
    return {}


func exercise():
    await boot()
    prepare_pockets()
    # Reserve all ten numbered slots for reports. Open the USB from Pockets
    # so both panes can exercise real pagination.
    for item in db.inside("bag"):
        check(db.transfer(item.id, db.UNNUMBERED_POCKETS).is_empty(), "Set aside " + db.title(item.id))
    var stored_before: int = db.inside(db.UNNUMBERED_POCKETS).size()
    pk = game.modules.pockets
    folder = db.root.path_join("Reports")
    DirAccess.make_dir_recursive_absolute(folder)
    var paths := inputs(1, 279)
    paths.insert(15, folder.path_join("Missing report.md"))
    var total: int = db.objects.size()
    game.service.inventory_changed.connect(func():receipts+=1)
    game.open("storage",{"id":drive})
    await settle()
    var start := Time.get_ticks_msec()
    var initial: int = db.revision
    game.get_window().files_dropped.emit(paths)
    check(game.service.deliveries.size()==5,"Queue large selection in five ordered transfers")
    check(await delivered(), "Finish importing 279 independent reports")
    print("Imports completed in ", Time.get_ticks_msec()-start, " ms for ", receipts, " batches.")
    check(receipts==5 and db.revision==initial+5, "One notification and layout commit per batch")
    check(db.objects.size()==total+279 and db.inside(drive).size()==256, "Fill USB before overflow to Pockets")
    check(game.service.skipped_files.size()==1 and game.service.skipped_files[0].name=="Missing report.md", "Report exactly which file was unavailable")
    var reader := by_name(report_name(254))
    var extra := by_name(report_name(257))
    check(reader.get("holder")==drive and extra.get("holder")=="bag","Correct destination either side of overflow")
    check(db.inside("bag").size() == db.pocket_slots and db.inside(db.UNNUMBERED_POCKETS).size() == stored_before + 13,
        "Ten reports fill the shortcuts and thirteen stay in Pockets without a shortcut")
    check(by_name(report_name(267)).get("holder") == db.UNNUMBERED_POCKETS, "Overflow preserves the order of reported files")
    if not reader or not extra or not control("StoredFilter") or not control("PortableCount"):
        check(false, "Missing a large storage area")
        await done()
        return
    check(pk.item_buttons.size()==18,"Only two pages of previews are live")
    var labels:=[]
    var contained:=true
    for item in db.inside(drive).slice(0,9):
        var tile:Button=pk.item_buttons[item.id]
        var text:Label=tile.find_child("FileTitle",true,false)
        labels.append(text.text)
        contained=contained and tile.get_global_rect().encloses(text.get_global_rect()) and text.get_line_count()==1 and text.text.ends_with(item.filename.right(6))
    check(contained and Array(labels).size()==9 and labels.count(labels[0])==1,"Stored filenames fit one line with their unique suffixes and extensions")
    var pocket: Button = pk.item_buttons[extra.id]
    var pocket_title: Label = pocket.find_child("FileTitle", true, false)
    var store_here: Button = control("StoreHere_"+extra.id)
    check(pocket_title.get_line_count()==1 and pocket_title.text.ends_with(extra.filename.right(6)) and "…" in pocket_title.text
        and pocket.get_global_rect().encloses(pocket_title.get_global_rect()) and pocket.get_global_rect().end.x<=store_here.get_global_rect().position.x,
        "A long pocket filename fits beside Store here")
    check(pocket.accessibility_name==extra.filename and pocket.tooltip_text.begins_with(extra.filename), "The pocket filename stays available in full")
    var long:=preload("res://ui/file_label.gd").fit("Forest long name ".repeat(5)+"version0103.txt",preload("res://ui/paint.gd").font(870),109.)
    check(long.begins_with("Forest") and long.ends_with("0103.txt") and long.contains("…"),"Long filenames retain both ends")
    var compatible:Array=db.pocket_items().filter(func(item):return db.accepts(drive,item) and db.item_available(item.id))
    var portable_page:="1 / %d"%ceili(compatible.size()/9.0)
    check(control("StoredCount").text=="1 / 29" and control("PortableCount").text==portable_page,"Both pages have independent counters")
    check(control("StoredPrevious").disabled and not control("StoredNext").disabled,"Previous and next follow the current page")
    await click(control("StoredNext"))
    await settle()
    check(control("StoredCount").text=="2 / 29" and control("PortableCount").text==portable_page,"Navigate only inside the drive")
    await search("Portable","257")
    await capture("drive_browse")
    check(pk.item_buttons.has(extra.id) and pk.item_buttons.size()==10,"Filter the right side by a file name")
    await search("Stored","254 report")
    check(control("StoredCount").text=="1 / 1" and pk.item_buttons.has(reader.id),"Find by multiple terms independent of their order")
    await hit(pk.item_buttons[reader.id].get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
    await settle()
    check(game.mode=="item" and game.args.get("id")==reader.id and db.objects[reader.id].holder==drive,"Right-click inspects a file while it stays in the drive")
    await keyboard(KEY_ESCAPE)
    await settle()
    check(game.mode=="storage" and control("PortableFilter").text=="257" and control("StoredFilter").text=="254 report","Returning restores both filters")
    if game.mode!="storage" or not pk.item_buttons.has(reader.id):
        await done()
        return
    await click(control("MoveToPockets_"+reader.id))
    await settle()
    check(db.objects[reader.id].holder==db.UNNUMBERED_POCKETS and control("StoredCount").text=="0 / 0",
        "Move to Pockets takes the filtered note even when all numbered slots are full")
    await click(control("StoreHere_"+extra.id))
    await settle()
    check(db.objects[extra.id].holder==drive and int(db.objects[extra.id].slot)==253,"Reuse a gap in the drive without shuffling other reports")
    check(FileAccess.get_file_as_string(folder.path_join(reader.filename))=="Field report · 254\n","Original Windows bytes stay unchanged")
    await search("Stored","")
    await search("Portable","")
    check(pk.item_buttons.size()==18 and db.inside(drive).size()==256, "Clear both filters without materializing the entire library")
    await capture("full_drive")
    game.close_all()
    game.open("bag")
    await settle()
    check(control("SkippedFiles")!=null,"Pockets shows the skipped items")
    await click(control("SkippedFiles"))
    await settle()
    check(game.mode=="import_issues" and control("ClearSkipped")!=null,"Review the copy issue")
    await capture("copy_issues")
    await click(control("ClearSkipped"))
    await settle()
    check(game.mode=="bag" and not control("SkippedFiles") and db.objects.size()==total+279,"Clearing the list never removes files")
    game.close_all()
    var before: int = db.revision
    game.open("storage",{"id":drive})
    await settle()
    game.get_window().files_dropped.emit(PackedStringArray([folder.path_join("Missing A.txt"),folder.path_join("Missing B.txt")]))
    check(await delivered() and game.service.skipped_files.size()==2 and db.revision==before,"A selection of only missing inputs is reported without an empty revision")
    game.close_all()
    await done()

