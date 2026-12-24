extends "res://qa/ui_test.gd"
## Exercise the paste entry points with a private data source. Never use the
## Windows clipboard. The TV test takes pixels from the actual mpv decoder.
const VISIT = "https://example.org/research/postcards?season=spring#north"
const LINES = "Field observations · 岸\n\nSandpipers at the old pier.\n"
var reads := 0
var sample: Variant
var paper


func control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func contents() -> Variant:
    reads += 1
    return sample


func until(cb: Callable, timeout := 6000) -> bool:
    var limit := Time.get_ticks_msec() + timeout
    while not cb.call() and Time.get_ticks_msec() < limit:
        await process_frame
    return cb.call()


func path(item: Dictionary) -> String:
    return game.qa_path.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)


func on_screen(id: String) -> bool:
    var c := control(id)
    return c and c.is_visible_in_tree() and Rect2(Vector2.ZERO, game.ui.screen.size).encloses(c.get_global_rect())


func board_has(id: String) -> bool:
    var cards: Array = db.projects.studio.get("board", {}).get("cards", [])
    return cards.any(func(c):return c.get("item", "") == id)


func exercise():
    await boot()
    prepare_pockets()
    paper = game.modules.pockets.paper
    paper.read_clipboard = contents
    await direct_paste()
    game.close_all()
    reads = 0
    await notes()
    game.close_all()
    await unfinished_notes()
    game.close_all()
    game.close_all()
    await done()


func direct_paste():
    game.stage.arrive("bay", Vector2(-3.06,5.96), PI)
    game.stage.pitch = 49.
    game.stage.orbit = .55
    game.stage.snap_view()
    await create_timer(.3).timeout
    var motion := InputEventMouseMotion.new()
    motion.position = game.stage.camera.unproject_position(Vector3(-1.17,0,4.93))
    motion.global_position = motion.position
    root.push_input(motion,true)
    await process_frame
    var image := Image.create_empty(48,32,false,Image.FORMAT_RGBA8)
    image.fill(Color("45a5cd88"))
    sample = image
    var before: int = db.objects.size()
    await keyboard(KEY_V,true)
    check(await until(func():return db.objects.size()>before), "Ctrl+V puts an image on the island")
    var copies: Array = db.objects.values().filter(func(o):return o.get("filename","")=="Clipboard.png")
    if copies.size()!=1:
        check(false,"Exactly one photo was created")
        return
    var copy: Dictionary = copies[0]
    check(not game.mode and not copy.holder and copy.kind=="photo" and game.stage.nodes.has(copy.id)
        and Vector2(copy.x,copy.z).distance_to(Vector2(-1.15,4.95))<.06, "Photo under pointer, no preview")
    var saved := Image.load_from_file(path(copy))
    check(saved and saved.get_data()==image.get_data(), "PNG preserves transparent pixels")
    sample = LINES
    await keyboard(KEY_V,true)
    check(await until(func():return db.objects.size()==before+2), "Second paste succeeds at the same pointer")
    var notes: Array = db.objects.values().filter(func(o):return o.get("filename","")=="Clipboard.txt")
    check(notes.size()==1 and not notes[0].holder and FileAccess.get_file_as_string(path(notes[0]))==LINES,
        "Text lands beside the image and retains its trailing newline")
    check(not db.transfer(copy.id,"bag"), "The floor copy can be picked up")
    check(not db.transfer(copy.id,db.UNNUMBERED_POCKETS), "The photo remains in Pockets without using a numbered slot")
    game.open("storage",{"id":"trunk"})
    await create_timer(.25).timeout
    sample = VISIT
    await keyboard(KEY_V,true)
    check(game.mode=="storage" and db.inside("trunk").any(func(o):return o.kind=="link" and o.get("url")==VISIT),
        "Storage receives an inert web compass")
    await create_timer(.2).timeout
    sample = image
    await keyboard(KEY_V,true)
    game.close_all()
    check(await until(func():return db.inside("trunk").any(func(o):return o.get("filename")=="Clipboard.png")),
        "Closing storage mid-copy keeps the original destination")
    var bar:Array=db.pocket_bar()
    var fillers:=[]
    for slot in bar.size():
        if not bar[slot]:fillers.append(db.at_slot(db.create("usb"),"bag",slot))
    check(not db.change({"put":fillers}),"Fill the numbered slots before pasting into Pockets")
    game.open("bag")
    await create_timer(.26).timeout
    sample = LINES
    await keyboard(KEY_V,true)
    check(await until(func():return db.inside(db.UNNUMBERED_POCKETS).any(func(o):return o.get("filename")=="Clipboard.txt")),
        "Paste into Pockets with all numbered slots occupied")
    check(not db.change({"remove":fillers.map(func(o):return o.id)}),"Clear the test drives from the numbered slots")


func notes():
    var original: int = db.objects.size()
    sample = VISIT
    game.open("bag")
    await create_timer(.33).timeout
    check(reads == 0, "Opening Pockets never reads the clipboard")
    check(on_screen("PasteClipping") and on_screen("IslandArchive"), "Paste and other actions fit the pockets window")
    game.modules.pockets.search_bar.grab_focus()
    # Test the game's shortcut layer without delivering a paste event to a
    # real native text field. It would otherwise read the system clipboard.
    var shortcut := InputEventKey.new()
    shortcut.ctrl_pressed = true
    shortcut.pressed = true
    shortcut.keycode = KEY_V
    game._input(shortcut)
    check(reads == 0 and game.mode == "bag", "Pasting in a search field stays a normal text operation")
    await click(control("PasteClipping"))
    await create_timer(.3).timeout
    check(reads == 1 and game.mode == "note", "Explicit Paste reads once and opens a preview")
    if game.mode != "note":return
    check(control("PaperBody").text == VISIT and not JSON.stringify([game.trail,game.args]).contains(VISIT), "Review the entire address, with no copy in navigation data")
    check(on_screen("MakeCompass") and on_screen("PaperSave") and on_screen("PaperPin"), "Actions visible when reviewing a website address")
    check(db.objects.size() == original, "No object created by preview")
    control("PaperName").text = "Postcard archive"
    await capture("paste_compass")
    await click(control("MakeCompass"))
    var links: Array = db.inside("bag").filter(func(o):return o.get("url", "") == VISIT)
    check(links.size() == 1 and links[0].name == "Postcard archive" and links[0].kind == "link", "A single inert compass retains the complete link")
    check(game.mode == "bag" and not game.modules.browser.focused, "Link creation never navigates")
    game.close_all()
    sample = "https://a:b@example.org/"
    paper.paste()
    await create_timer(.25).timeout
    check(reads == 2 and game.mode == "note" and not control("MakeCompass").visible, "Address with embedded credentials is not a compass")
    await keyboard(KEY_ESCAPE)
    check(db.objects.size() == original + 1 and paper._paste == "" and not paper._page and not paper.drafts, "Cancel releases the temporary note")
    sample = LINES
    paper.paste()
    await create_timer(.25).timeout
    check(control("PaperBody").text == LINES and not control("MakeCompass").visible, "Review a multiline Unicode note without dropping the final newline")
    control("PaperName").text = "../bad"
    await click(control("PaperSave"))
    check(game.mode == "note" and control("PaperBody").text == LINES, "Keep the text on invalid name")
    control("PaperName").text = "Winter.md"
    await click(control("PaperPin"))
    check(await until(func():return db.objects.size()==original+2), "Keep an island Markdown file from the clipping")
    var hits: Array = db.inside("bag").filter(func(o):return o.get("filename","")=="Winter.md")
    check(hits.size() == 1 and FileAccess.get_file_as_string(path(hits[0])) == LINES and board_has(hits[0].id), "Board link and Pockets refer to the same exact bytes")
    game.open("note")
    await create_timer(.18).timeout
    check(reads == 3 and control("PaperBody").text == "", "Starting a fresh document never reuses clipboard contents")
    control("PaperName").text = "Day two"
    control("PaperBody").text = "Morning"
    await keyboard(KEY_S, true)
    check(await until(func():return game.mode=="" and db.objects.size()==original+3), "Ctrl + S saves and leaves a plain note")
    check(db.inside("bag").any(func(o):return o.get("filename","")=="Day two.txt"), "Default extension works")
    sample = "b".repeat(262145)
    paper.paste()
    sample = null
    paper.paste()
    check(reads == 5 and game.mode == "" and db.objects.size() == original + 3, "Reject oversized or missing data")


func unfinished_notes():
    var original: int = db.objects.size()
    game.open("note")
    await create_timer(.22).timeout
    control("PaperBody").text = LINES
    control("PaperBody").set_caret_line(2)
    control("PaperBody").set_caret_column(8)
    control("PaperBody").text_changed.emit()
    control("PaperName").text = "Jetty.md"
    control("PaperName").text_changed.emit("Jetty.md")
    check(paper.drafts.has("studio") and game.modules.options.has_pending_work(), "Edited notes warn on quit")
    await keyboard(KEY_ESCAPE)
    game.open_project("paper","note")
    await create_timer(.22).timeout
    check(control("PaperBody").text.is_empty() and not paper.drafts.has("paper"), "A different corner has its own fresh notepad")
    game.open_project("studio","bag")
    await create_timer(.24).timeout
    check(control("NewPaper").text == "Resume note", "Pockets offers the unfinished note in the first corner")
    await click(control("NewPaper"))
    await create_timer(.24).timeout
    check(control("PaperName").text == "Jetty.md" and control("PaperBody").text == LINES and control("PaperBody").get_caret_line()==2 and control("PaperBody").get_caret_column()==8, "Return to the same name, text and caret")
    if game.modules.options.has_pending_work():
        await game.request_quit()
        await create_timer(.23).timeout
        check(game.mode == "confirm_quit", "Quitting with just an unfinished note asks for confirmation")
        if game.mode == "confirm_quit":
            await click(control("CancelQuit"))
            await create_timer(.2).timeout
    check(game.mode == "note" and control("PaperBody").text == LINES, "Staying keeps the edited note")
    await click(control("PaperDiscard"))
    check(not paper.drafts and game.mode == "bag" and db.objects.size() == original, "Discard clears the in-memory draft without writing a file")
    await create_timer(.2).timeout
    await click(control("NewPaper"))
    await create_timer(.18).timeout
    control("PaperBody").text = LINES
    control("PaperName").text = "Jetty.mp4"
    await keyboard(KEY_S, true)
    check(await until(func():return game.mode == "note" and control("PaperBody").editable and paper.drafts.has("studio")), "A rejected extension leaves the note editable")
    control("PaperName").text = "Jetty.md"
    await keyboard(KEY_S, true)
    check(await until(func():return not paper.drafts and db.objects.size()==original+1 and game.mode=="bag"), "A corrected save clears the draft just once")
    var file: Array = db.inside("bag").filter(func(o):return o.get("filename","")=="Jetty.md")
    check(file.size() == 1 and FileAccess.get_file_as_string(path(file[0]))==LINES, "Retry kept exact Unicode content")
