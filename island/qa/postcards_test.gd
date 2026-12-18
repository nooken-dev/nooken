extends "res://qa/carry_test.gd"
const MESSAGE = "First ferry to South Pier"
var prints
var papers


func field(key: String) -> Control:
    return game.ui.overlay.find_child(key,true,false)


func visible(key: String) -> bool:
    var button:=field(key)
    return button and button.is_visible_in_tree() and Rect2(Vector2.ZERO,game.ui.screen.size).encloses(button.get_global_rect())


func settle():
    await create_timer(.25).timeout


func press(key: String):
    check(visible(key),"Reach "+key)
    if visible(key):
        await click(field(key))
        await settle()


func path(item: Dictionary) -> String:
    return db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)


func until(cb: Callable) -> bool:
    var limit:=Time.get_ticks_msec()+6800
    while not cb.call() and Time.get_ticks_msec()<limit:await process_frame
    return cb.call()


func cards() -> Array:
    return db.objects.values().filter(func(o):return o.has("postcard"))


func exercise():
    var marker:=profile_root().path_join("postcard-session.txt")
    var again: bool="--restore" in OS.get_cmdline_user_args()
    var directory:=FileAccess.get_file_as_string(marker).strip_edges() if again else ""
    if again and (directory.get_base_dir()!=profile_root() or not directory.get_file().begins_with("ui-")):
        printerr("FAIL Bad profile")
        quit(1)
        return
    await boot(directory)
    if not again:prepare_pockets(["gift_snap"])
    prints=game.modules.postcards
    papers=game.modules.pockets
    if again:
        await restored()
    else:
        FileAccess.open(marker,FileAccess.WRITE).store_string(game.qa_path)
        await printing()
    await done()


func printing():
    var original:=FileAccess.get_sha256(path(db.objects.gift_snap))
    var count: int=db.objects.size()
    game.open("projects",{"view":"paper"})
    await settle()
    await press("CornerPostcards")
    check(game.mode=="postcards" and prints._album.is_empty() and db.active=="studio","A new collection has no hidden project changes")
    await press("NewPostcard")
    check(game.mode=="album" and game.args.get("print_for")=="paper","Choose for the selected work corner")
    if failures:return
    await click(papers.item_buttons.gift_snap)
    await settle()
    check(game.mode=="postcard" and prints.source and prints._current.key=="paper" and not prints._current.signed,"Create from a physical picture with the project name hidden")
    if failures:return
    var old: Image=prints.surface.get_texture().get_image()
    check(old.get_size()==Vector2i(1500,1000),"Press is full resolution at any game size")
    var p: Vector2=prints.preview.get_global_rect().get_center()
    await move(p)
    await button(p,true)
    await move(p-Vector2(12,36),true)
    await button(p-Vector2(12,36),false)
    var focus:Vector2=prints._current.focus
    check(focus.y>.5 and not prints._drag,"Drag the image within the press")
    await press("CenterPostcard")
    check(prints._current.focus==Vector2(.5,.5),"Return to the middle of the picture")
    await press("Ink1")
    await press("IncludeCorner")
    prints.caption.text=MESSAGE
    prints.caption.text_changed.emit(MESSAGE)
    await settle()
    check(prints.pending() and game.modules.options.has_pending_work(),"Protect an unfinished card on quit")
    if prints.pending():
        await game.request_quit()
        await settle()
        check(game.mode=="confirm_quit","Closing prompts before losing this design")
        await press("CancelQuit")
    check(prints.caption and prints.caption.text==MESSAGE and prints._current.finish==1 and prints._current.signed,"Stay here remembers the proof and ink")
    if failures:return
    await capture("postcard_press")
    var proof:Image=prints.surface.get_texture().get_image()
    proof.convert(Image.FORMAT_RGB8)
    old.convert(Image.FORMAT_RGB8)
    check(proof.get_data()!=old.get_data(),"Proof changes with edition and caption")
    await keyboard(KEY_S,true)
    check(await until(func():return prints.latest and not prints.saving),"One keystroke prints a card")
    if not prints.latest:return
    var card:Dictionary=db.objects[prints.latest]
    var real:=Image.load_from_file(path(card))
    real.convert(Image.FORMAT_RGB8)
    check(real.get_size()==proof.get_size() and real.get_data()==proof.get_data(),"Saved physical PNG is exactly the on-screen proof")
    check(card.postcard.corner=="paper" and card.kind=="photo" and card.holder=="bag" and db.objects.size()==count+1 and card.name==MESSAGE,"New print is a real managed photo with the correct project link")
    check(FileAccess.get_sha256(path(db.objects.gift_snap))==original and db.objects.gift_snap.holder=="bag","Source file and storage never change")
    var png:=FileAccess.get_file_as_bytes(path(card))
    check(not JSON.stringify(card).contains(db.projects.paper.path) and not png.hex_encode().contains(db.projects.paper.path.to_utf8_buffer().hex_encode()),"Project path stays out of the image")
    check(game.mode=="photo" and not prints.pending() and db.active=="studio","View the new print without waking its corner")
    await settle()
    await press("AllPostcards")
    check(game.mode=="postcards" and prints._shown.id==card.id and visible("NewPostcard") and visible("FindPostcard"),"Open a project's collection from the new print")
    if failures:return
    game.close_all()
    game.equip(card.id)
    game.use("daylight")
    await settle()
    check(db.objects[card.id].holder=="daylight" and db.objects.gift_picture.holder=="bag","Mount the print in a real frame and retrieve the old picture")
    game.close_all()
    game.open("photo",{"id":"gift_picture"})
    await settle()
    await press("MakePostcard")
    await press("Ink2")
    check(prints._current.get("key")=="studio","Start from another regular photo in the working corner")
    if failures:return
    await keyboard(KEY_ESCAPE)
    check(game.mode=="photo" and not prints.pending() and cards().size()==1,"Cancel leaves no extra print")
    game.close_all()
    game.open("postcard",{"id":"gift_picture","key":"paper"})
    await settle()
    prints.caption.text="Lighthouse · 灯塔"
    prints.caption.text_changed.emit(prints.caption.text)
    await press("Ink2")
    await press("PrintPostcard")
    check(await until(func():return cards().size()==2 and not prints.saving),"A second print supports a Unicode caption")
    if failures:return
    var second: Dictionary=db.objects[prints.latest]
    check(second.name=="Lighthouse · 灯塔" and second.id!=card.id,"Distinct postcard and Unicode island name")
    game.close_all()
    game.open("postcards",{"key":"paper"})
    await settle()
    check(prints._album.size()==2 and prints._shown.id==second.id,"The newest print comes first")
    await keyboard(KEY_RIGHT)
    await settle()
    check(prints._shown.id==card.id,"Turn the page with an arrow key")
    await capture("postcard_collection")
    await press("ViewPostcard")
    check(game.mode=="photo" and game.args.id==card.id,"Open the chosen print")
    game.close_all()
    check(not db.shelve({second.id:"bag"}),"Put away a card without losing its link")
    db.projects.paper.resume={"page":"codex"}
    db.persist("projects",db.projects)


func restored():
    var placed: Array=db.inside("daylight")
    check(placed.size()==1 and placed[0].get("postcard",{}).get("corner","")=="paper" and placed[0].name==MESSAGE,"A framed project milestone survives a cold restart")
    if failures:return
    var stored: Array=db.archive.keys().filter(func(id):return db.archive[id].item.has("postcard"))
    game.open("postcards",{"key":"paper"})
    await settle()
    check(prints._album.size()==1 and prints._shown.id==placed[0].id,"Putting away a print hides it in the collection")
    game.close_all()
    if not stored:check(false,"Missing archived copy");return
    check(not db.retrieve(stored,false) and db.objects[stored[0]].postcard.corner=="paper","An archived postcard returns with its own project")
    game.use("daylight")
    await settle()
    check(game.mode=="photo" and db.active=="studio","Viewing a frame never switches projects")
    await press("ResumePostcard")
    check(game.mode=="codex" and db.active=="paper" and not game.service.running_id,"Resume the right project's latest surface without sending a task")
    game.close_all()
    game.open("album")
    await settle()
    await press("AlbumPostcards")
    check(prints._album.size()==2,"Album follows the active work corner")
    game.close_all()
    game.open("quick_find",{"query":"project postcards"})
    await settle()
    var matches: Array=game.modules.quick_find.results
    check(matches.any(func(r):return r.get("page","")=="postcards"),"Quick find can open the postcard collection")
