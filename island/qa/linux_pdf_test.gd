extends "res://qa/ui_test.gd"
## Exercise the real import, PDF backend and reader using only a disposable island.

var reader

func sample() -> String:
    # All ASCII so each string offset is also its byte offset in the xref.
    var objects := [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 300 200] >>"
    ]
    for stream in [5,6]:
        objects.append("<< /Type /Page /Parent 2 0 R /Resources << >> /Contents %d 0 R >>"%stream)
    for rgb in ["1 0 0","0 0 1"]:
        var draw: String = rgb+" rg 30 20 240 160 re f\n"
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

func page(number: int) -> bool:
    var deadline := Time.get_ticks_msec()+8000
    while reader.reading and Time.get_ticks_msec()<deadline:
        if reader.state.has("error"): break
        if reader.state.get("ready",false) and reader.state.get("page")==number:
            await process_frame
            await process_frame
            var view: TextureRect = game.ui.overlay.find_child("PDFPage",true,false)
            if not view or not view.is_visible_in_tree() or not view.texture: break
            var expected := Color.RED if number==1 else Color.BLUE
            var image := view.texture.get_image()
            check(image!=null and image.get_pixelv(image.get_size()/2)==expected and image.get_pixel(3,3)==Color.WHITE,
                "Decode the colored center and white margin of page %d"%number)
            if DisplayServer.get_name()!="headless":
                await RenderingServer.frame_post_draw
                var frame := root.get_texture().get_image()
                var pos := view.get_global_rect().get_center()*Vector2(frame.get_size())/root.get_visible_rect().size
                check(frame.get_pixelv(Vector2i(pos))==expected,"Render page %d on the island viewport"%number)
            return true
        await process_frame
    check(false,"Display page %d (%s)"%[number,reader.state.get("error","not ready")])
    return false

func tap(key: String):
    var button: BaseButton = game.ui.overlay.find_child(key,true,false)
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false,"Find active control "+key)
        return
    await click(button)
    await process_frame

func exercise():
    await boot()
    game.force_input = true
    prepare_pockets()
    reader = game.modules.reader
    var id := await deliver("Field report #1.pdf",sample())
    if not id:
        await done()
        return
    game.use(id)
    check(game.mode=="reader" and reader.current==id,"Open the imported report in the island reader")
    if not await page(1):
        await done()
        return
    check(reader.state.get("pages")==2,"Count both pages")
    await tap("PDFNext")
    if await page(2):
        await tap("PDFZoomIn")
        check(reader.zoom>1.,"Zoom the second page")
        await tap("PDFFit")
        check(is_equal_approx(reader.zoom,1.),"Fit the report again")
        await tap("PDFPrevious")
        await page(1)
    reader._toggle()
    reader.note.insert_text_at_caret("Bring this report to the meeting.")
    await create_timer(.8).timeout
    var asset: String = db.objects[id].asset
    check(db.prefs("journal").get("reports",{}).get(asset)=="Bring this report to the meeting.","Save notes against the PDF asset")
    game.close_all()
    check(not reader.reading and not root.disable_3d,"Return to the island")
    check(not db.transfer(id,"pocket_usb"),"Move report to a USB drive")
    game.use(id)
    if await page(1):
        check(reader.note.text=="Bring this report to the meeting.","Keep notes after moving and reopening the file")
    game.close_all()
    var broken := await deliver("Broken.pdf","%PDF-1.4\ntruncated\n")
    if broken:
        game.use(broken)
        var deadline := Time.get_ticks_msec()+8000
        while not reader.state.has("error") and Time.get_ticks_msec()<deadline:
            await process_frame
        check(not str(reader.state.get("error","")).is_empty() and not reader.state.get("ready",false),
            "Reject a truncated PDF without displaying the previous report")
        check(reader.export_copy.is_visible_in_tree(),"Keep Export a copy available if offline decoding fails")
        game.close_all()
        game.use(id)
        await page(1)
    await done()
