extends "res://qa/ui_test.gd"

var opened: Array[String] = []

func sample_pdf(filename: String) -> String:
    var draw := "BT /F1 18 Tf 48 740 Td (Tide report) Tj ET\n"
    var objects := [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        "<< /Length %d >>\nstream\n%sendstream" % [draw.length(), draw]
    ]
    var source := "%PDF-1.4\n"
    var xref := "0000000000 65535 f \n"
    for i in objects.size():
        xref += "%010d 00000 n \n" % source.length()
        source += "%d 0 obj\n%s\nendobj\n" % [i+1, objects[i]]
    var start := source.length()
    source += "xref\n0 6\n%s trailer\n<< /Root 1 0 R /Size 6 >>\nstartxref\n%d\n%%%%EOF\n" % [xref, start]
    var path: String = db.root.path_join(filename)
    FileAccess.open(path, FileAccess.WRITE).store_string(source)
    return path

func import_pdf() -> Dictionary:
    var path := sample_pdf("Tide report #1.PDF")
    game.service.queue_import(PackedStringArray([path]))
    var until := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < until:
        for item in db.pocket_items():
            if item.get("filename", "") == path.get_file():
                check(FileAccess.get_file_as_string(path).begins_with("%PDF-"), "Import a PDF and preserve the original")
                return item
        await process_frame
    check(false, "Import a local PDF")
    return {}


func managed_path(item: Dictionary) -> String:
    return db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)


func wait_for_launch() -> void:
    var until := Time.get_ticks_msec() + 3500
    while opened.is_empty() and Time.get_ticks_msec() < until:await process_frame


func expect_open(path: String, message: String) -> void:
    await wait_for_launch()
    check(opened == [path], message)
    opened.clear()


func exercise():
    await boot()
    var item := await import_pdf()
    if item.is_empty():await done();return
    var id: String = item.id
    var path := managed_path(item)
    game.shell_open_file = func(file: String) -> int:
        opened.append(file.replace("\\", "/"))
        return OK
    check(not game.modules.has("reader") and not db.native.has_method("reader")
        and not game.pages.has("reader") and not game.pages.has("report_notes") and not game.pages.has("document_link"),
        "The game exposes no PDF screen or embedded document API")
    db.journal["reports"] = {item.asset:"Older reading note"}
    game.use_world(id)
    await expect_open(path, "Use the system association for an island PDF")
    game.open("bag")
    var pockets = game.modules.pockets
    pockets.item_buttons[id].pressed.emit()
    await expect_open(path, "Pressing a PDF tile hands its managed copy to the default app")
    check(game.mode=="bag","The PDF opens without replacing the Pockets screen")
    await process_frame
    pockets.item_buttons[id].grab_focus()
    await keyboard(KEY_F10,false,true)
    check(game.mode=="item" and game.args.get("id")==id and opened.is_empty(),
        "Keyboard context opens PDF details without starting a second app")
    if game.mode!="item":await done();return
    var details = game.ui.overlay
    check(not details.find_child("ReadReport",true,false) and not details.find_child("ReportNotes",true,false),
        "File details keep only the default-app opening action")
    details.find_child("OpenFile",true,false).pressed.emit()
    await expect_open(path, "The existing Open in default app button opens the same managed copy")
    game.close_all()
    check(db.transfer(id,"pocket_usb").is_empty(), "Move the managed PDF into a drive")
    game.open("storage",{"id":"pocket_usb"})
    pockets.item_buttons[id].pressed.emit()
    await expect_open(path, "Pressing a PDF in storage opens the same file")
    var inspect:=game.ui.overlay.find_child("ItemDetails_"+id,true,false) as Button
    if inspect:inspect.pressed.emit()
    check(inspect!=null and game.mode=="item" and game.args.get("id")==id and opened.is_empty() and db.parent(id)=="pocket_usb",
        "A separate Details action inspects the stored PDF without moving or launching it")
    check(db.journal.reports.get(item.asset)=="Older reading note", "Preserve reading notes already stored in the island")
    check(FileAccess.get_file_as_string(path).begins_with("%PDF-"), "Opening leaves the managed document intact")
    await done()
