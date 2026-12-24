extends "res://qa/ui_test.gd"
const Native=preload("res://qa/native_shot.gd")
var reader

func sample_pdf() -> String:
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
    var path: String = db.root.path_join("Tide report.pdf")
    FileAccess.open(path, FileAccess.WRITE).store_string(source)
    return path

func exercise():
    await boot()
    prepare_pockets()
    reader=game.modules.reader
    var path := sample_pdf()
    game.service.queue_import(PackedStringArray([path]))
    var found: Dictionary = {}
    var until := Time.get_ticks_msec() + 6000
    while not found and Time.get_ticks_msec() < until:
        await create_timer(.1).timeout
        for item in db.inside("bag"):
            if item.kind=="pdf": found=item
    check(not found.is_empty() and FileAccess.file_exists(path), "Import a local PDF and keep its original")
    if found.is_empty():await done();return
    var name: String = found.id
    game.open("bag")
    await capture("withpdf")
    game.open("item",{"id":name})
    game.use(name)
    await create_timer(1.3).timeout
    check(game.mode=="reader" and reader.state.get("ready",false),"Dedicated reader finished loading")
    check(reader.state.get("visible",false),"The document view is visible")
    check(await Native.save(game,reader,"library.png",OUT+"report.png"),"Reader in rendered window")
    reader._toggle()
    reader.note.text="A pinned source for our article.\n\nWrite the abstract in Field Notes. Check the reference with a colleague."
    reader._record()
    await create_timer(.7).timeout
    check(db.prefs("journal").get("reports",{}).get(found.asset,"")==reader.note.text,"Notes autosaved for this report")
    check(await Native.save(game,reader,"library.png",OUT+"report_notes.png"),"Resized report beside notes")
    reader._make_card()
    await create_timer(.6).timeout
    var md:Dictionary={}
    for item in db.inside("bag"):
        if item.get("filename","").ends_with("notes.md"):md=item
    check(md.get("text",false),"Notes made into a text file")
    game.back()
    check(game.mode=="item" and not reader.reading and not reader.state.visible,"Return to item details")
    game.close_all()
    db.transfer(name,"pocket_usb")
    game.use(name)
    await create_timer(.26).timeout
    reader._toggle()
    check(reader.note.text.contains("Field Notes"),"Moving a PDF does not detach notes")
    game.close_all()
    check(not root.disable_3d,"Island visible on return from reading mode")
    await done()
