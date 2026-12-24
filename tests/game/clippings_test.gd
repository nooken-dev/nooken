extends "res://qa/ui_test.gd"
## Exercise the paste entry points with a private data source. Never use the
## Windows clipboard. The TV test takes pixels from the actual mpv decoder.
const VISIT = "https://example.org/research/postcards?season=spring#north"
const LINES = "Field observations · 岸\n\nSandpipers at the old pier.\n"
var reads := 0
var sample: Variant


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


func exercise():
    await boot()
    prepare_pockets()
    game.modules.pockets.clipboard.read_clipboard = contents
    await direct_paste()
    game.close_all()
    await paste_from_pockets()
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

func paste_from_pockets():
    game.open("bag")
    await create_timer(.3).timeout
    var calls := reads
    check(not game.pages.has("note") and control("NewPaper") == null and reads == calls,
        "Pockets opens without an editor or a clipboard read")
    check(not game.pages.has("browser") and not db.native.has_method("web"),
        "The game has no embedded browser route or native browser API")
    sample = "https://example.org/jetty"
    var before: int = db.objects.size()
    await click(control("PasteClipping"))
    var links: Array = db.pocket_items().filter(func(item):return item.get("url") == sample)
    check(game.mode == "bag" and links.size() == 1 and db.objects.size() == before + 1 and reads == calls + 1,
        "The Pockets button saves the link directly with one clipboard read")
    check(not JSON.stringify([game.trail, game.args]).contains(sample), "The clipboard stays out of navigation data")
    if game.feeds.nested or links.is_empty(): return
    var opened := []
    game.shell_open_browser = func(url: String) -> int:
        opened.append(url)
        return OK
    game.open("item",{"id":links[0].id})
    game.use(links[0].id)
    check(opened == [sample] and game.mode == "item", "A saved link opens in the system browser")
    game.open("browser",{"url":"file:///local.txt"})
    check(opened == [sample], "Reject non-web addresses before calling the system browser")
