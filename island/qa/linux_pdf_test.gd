extends "res://qa/managed_windows.gd"
## Real nested Wayland reader on a disposable island. Sample the final
## viewport so a live process with a blank page cannot pass this test.

func sample() -> String:
    # All ASCII so each string offset is also its byte offset in the xref.
    var objects := [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 400 620] >>"
    ]
    for stream in [5,6]:
        objects.append("<< /Type /Page /Parent 2 0 R /Resources << >> /Contents %d 0 R >>"%stream)
    for rgb in ["1 0 0","0 0 1"]:
        var draw: String = rgb+" rg 40 62 320 496 re f\n"
        objects.append("<< /Length %d >>\nstream\n%sendstream"%[draw.length(),draw])
    var pdf := "%PDF-1.4\n"
    var xref := "xref\n0 7\n0000000000 65535 f \n"
    for i in objects.size():
        xref += "%010d 00000 n \n"%pdf.length()
        pdf += "%d 0 obj\n%s\nendobj\n"%[i+1,objects[i]]
    return pdf+xref+"trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n"+str(pdf.length())+"\n%%EOF\n"

func deliver(filename: String, contents: String) -> String:
    var path: String = db.root.path_join(filename)
    var file := FileAccess.open(path,FileAccess.WRITE)
    if not file:
        check(false,"Write private PDF fixture")
        return ""
    file.store_string(contents)
    file.close()
    game.service.queue_import(PackedStringArray([path]))
    var deadline := Time.get_ticks_msec()+7000
    while Time.get_ticks_msec()<deadline:
        for item in db.inside("bag"):
            if item.get("filename","")==filename:
                check(item.kind=="pdf" and item.asset!="","Import "+filename+" as a PDF item")
                return item.id
        await process_frame
    check(false,"Import "+filename)
    return ""

func page(slot: int, expected: Color) -> bool:
    var deadline := Time.get_ticks_msec()+6000
    while Time.get_ticks_msec()<deadline:
        await pause(.12)
        if not feeds.texture(slot) or feeds.active!=slot: continue
        await RenderingServer.frame_post_draw
        var frame := root.get_texture().get_image()
        var centre: Vector2 = Vector2(feeds.texture(slot).get_size()) * Vector2(.58,.52)
        var point: Vector2 = desk.point_for(slot,centre)*Vector2(frame.get_size())/root.get_visible_rect().size
        if not Rect2i(Vector2i.ZERO,frame.get_size()).has_point(point): continue
        var colour := frame.get_pixelv(Vector2i(point))
        if absf(colour.r-expected.r)+absf(colour.g-expected.g)+absf(colour.b-expected.b)<.12:
            return true
    await shot("pdf-unexpected")
    return false

func run_desks():
    game.force_input = true
    prepare_pockets()
    var name := "Field report #1.pdf"
    var id := await deliver(name,sample())
    if not id: return
    # Only the island copy should be needed, even if the source is deleted.
    DirAccess.remove_absolute(db.root.path_join(name))
    var owner: String = space.computer
    game.use(id)
    check(game.mode!="reader" and not game.modules.reader.reading,"Use the native window manager for PDF files")
    if game.mode=="reader": return
    var slot := await ready_slot("pdf",owner)
    if slot<0: return
    var info: Dictionary = feeds.info(slot)
    check(info.exe in ["papers","evince","zathura"] and info.title==name,"A system PDF app displays the report with its original filename")
    print("Native reader ",info.exe)
    check(await page(slot,Color.RED),"First page renders inside Puffin Bay")
    var view = space.views[slot]
    if view.allocated.has_area():
        var deadline := Time.get_ticks_msec()+3000
        while view._full!=view._last_target and Time.get_ticks_msec()<deadline:
            await process_frame
        check(view._full==view._last_target,"The reader fills its assigned window")
    await shot("pdf-first")
    await keyboard(KEY_END)
    check(await page(slot,Color.BLUE),"Keyboard navigation renders the second page")
    await shot("pdf-last")
    space.minimize(slot)
    await pause(.3)
    game.open("item",{"id":id})
    if not await tap_named(game.ui,"ReportNotes"): return
    if game.mode!="report_notes":
        check(false,"The notes button opens the report's notes")
        return
    game.modules.reader.note.insert_text_at_caret("Remember the blue page.")
    await pause(.6)
    check(db.prefs("journal").get("reports",{}).get(db.objects[id].asset,"")=="Remember the blue page.","Reading notes stay with the island copy")
    game.close_all()
    check(not db.transfer(id,"pocket_usb"),"Move the report to a USB drive")
    game.open("item",{"id":id})
    if not await tap_named(game.ui,"ReportNotes"): return
    check(game.modules.reader.note.text=="Remember the blue page.","Moved PDF retains its notes")
    game.back()
    if not await tap_named(game.ui,"ReadReport"): return
    check(await ready_slot("pdf",owner)==slot and feeds.info(slot).token==info.token,"Reopening the report restores its exact window")
    check(await page(slot,Color.BLUE),"Reopening preserves the native reader's place")
    var other := await deliver("Another report.pdf",sample())
    if not other: return
    game.use(other)
    var second := await ready_slot("pdf",owner)
    check(second>=0 and second!=slot and feeds.info(second).title=="Another report.pdf","Another document opens in a separate reader window")
    if second>=0: check(await page(second,Color.RED),"The new window displays its own document")
