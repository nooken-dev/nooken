extends "res://qa/managed_windows.gd"
## Drive real file and browser drags through the hosted Wayland seat.
const MOVIE := "Bay + snow #1 雪.mp4"
const PICTURE := "Drag picture.png"
const PASSAGE := "Dragged text · 岸"
const LINK := "https://example.org/from-drag"

func _file(name: String) -> Dictionary:
    for item in db.objects.values():
        if item.get("filename","") == name: return item
    return {}

func _drag_payload(start: Vector2, dest: Vector2, cancel := false):
    for i in 15:
        var p := start.lerp(dest, i / 14.)
        var motion := InputEventMouseMotion.new()
        motion.position = p
        motion.global_position = p
        motion.button_mask = MOUSE_BUTTON_MASK_LEFT if i else 0
        root.push_input(motion,true)
        await pause(.045)
        if not i:
            var down := InputEventMouseButton.new()
            down.position = start
            down.global_position = start
            down.button_index = MOUSE_BUTTON_LEFT
            down.pressed = true
            root.push_input(down,true)
            await pause(.1)
    await pause(.18)
    check(is_instance_valid(feeds.cursor._copy_hint) and feeds.cursor._copy_hint.visible,"Offer a copy over exposed ground")
    if cancel:
        var back := InputEventMouseMotion.new()
        back.position = start
        back.global_position = start
        back.button_mask = MOUSE_BUTTON_MASK_LEFT
        root.push_input(back,true)
        await pause(.15)
        dest = start
    else:
        await shot("drop-hover")
    var up := InputEventMouseButton.new()
    up.position = dest
    up.global_position = dest
    up.button_index = MOUSE_BUTTON_LEFT
    root.push_input(up,true)
    var timeout := Time.get_ticks_msec()+7500
    while (game._app_drop or game.service.deliveries or game.service.delivering) and Time.get_ticks_msec()<timeout:
        await process_frame
    await pause(.3)

func run_desks():
    # Leave room for a single Undo, then drop two more files with a full bar.
    prepare_pockets(["frame","travel","globe","gift_tape","gift_record"],7)
    check(db.pocket_bar().count("")==1,"Leave one numbered slot for undoing the first drop")
    var stage = game.stage
    stage.arrive("bay",Vector2(-3.06,5.96),PI)
    stage.pitch = 49.
    stage.orbit = .55
    stage.snap_view()
    space.set_layout("floating")
    var original := output.path_join(MOVIE)
    if not FileAccess.file_exists(original):
        var sample := FileAccess.get_file_as_bytes("res://assets/art/samples/Tour.bin")
        var video := FileAccess.open(original,FileAccess.WRITE)
        video.store_buffer(sample)
        video.close()
    var kind := "t3"
    if not space.launch(kind,computer_profile("shore")):
        check(false,"Launch drag source")
        return
    var slot := await ready_slot(kind,computer_profile("shore"))
    if slot < 0: return
    var view = space.views[slot]
    space.set_layout("floating")
    await pause(.45)
    view.place_floating(Vector2(35,92),Vector2i(640,370))
    await pause(.7)
    var dest: Vector2 = stage.camera.unproject_position(Vector3(-1.17,0,4.93))
    var hash := FileAccess.get_sha256(original)
    check(not hash.is_empty() and desk.ray_at(dest).is_empty() and not stage.pick(dest,"drop"),"File and ground visible together")
    var start: Vector2 = view.display_rect.get_center()
    await _drag_payload(start,dest,true)
    check(not _file(MOVIE) and not game._app_drop,"Returning to the app cancels the island drop")
    await _drag_payload(start,dest)
    var movie := _file(MOVIE)
    check(movie.get("kind")=="tape","Drop imports a video tape")
    await shot("drop-done")
    if not movie: return
    check(movie.holder=="" and movie.area=="bay" and absf(movie.x+1.15)<.001 and absf(movie.z-4.95)<.001 and stage.nodes.has(movie.id),"Movie lands under the release point")
    var stored: String = db.root.path_join("Objects").path_join(movie.asset).path_join("content").path_join(MOVIE)
    check(hash == FileAccess.get_sha256(stored) and hash == FileAccess.get_sha256(original) and not FileAccess.file_exists(output.path_join("unexpected-delete")),"Both files have the original bytes")
    check(not desk._held and is_instance_valid(feeds.cursor._copy_hint) and not feeds.cursor._copy_hint.visible,"Release clears the drag and its hint")
    check(not db.undo() and db.objects[movie.id].holder=="bag" and FileAccess.get_sha256(stored)==hash,"Undo retrieves the copy without losing bytes")
    check(not db.undo(false) and db.objects[movie.id]==movie,"Redo restores the same file and pose")
    if not FileAccess.file_exists(output.path_join("Pier.md")):
        check(OS.get_environment("PUFFIN_SINGLE_DRAG_FIXTURE")=="1","The multi-file fixture is available")
        return
    check(FileAccess.file_exists(output.path_join("ended")),"The client saw its drag finish")
    FileAccess.open(output.path_join("multiple"),FileAccess.WRITE).close()
    check(not db.undo(),"Make room for a group in the same spot")
    var rev: int = db.revision
    await _drag_payload(start,dest)
    var pair: Array = db.objects.values().filter(func(item): return item.get("filename","") in [MOVIE,"Pier.md"] and item.id!=movie.id)
    check(pair.size()==2 and rev+1==db.revision and pair.all(func(item): return not item.holder and Vector2(item.x-movie.x,item.z-movie.z).length()<.9),"One group lands beside the pointer")
    await leave_hosted_app()
    await keyboard(KEY_Z,true)
    check(pair.size()==2 and pair.all(func(item): return db.objects[item.id].holder==db.UNNUMBERED_POCKETS)
        and db.inside("bag").size()==7,"One undo keeps both copies in Pockets without using numbered slots")
    await _clipboard(slot)
    await _browser_drops(dest,Vector2(movie.x,movie.z))


func _browser_drops(dest: Vector2, landing: Vector2) -> void:
    if not preload("res://desktop/linux_apps.gd").available("chrome"):
        print("Browser drop checks require Google Chrome.")
        return
    var image := Image.create_empty(72,54,false,Image.FORMAT_RGBA8)
    image.fill(Color.html("123456aa"))
    if image.save_png(output.path_join(PICTURE)) != OK:
        check(false,"Write the disposable browser image")
        return
    var page := FileAccess.open(output.path_join("page.html"),FileAccess.WRITE)
    page.store_string("""<!doctype html><meta charset="utf-8"><title>Drop image</title>
        <style>section{position:absolute;inset:0 0 auto;height:190px;display:grid;place-items:center}
        [hidden]{display:none} p{margin:0;font:32px/64px sans-serif}
        #l a{display:grid;place-items:center;width:300px;height:100px}</style>
        <section id="i"><a href="%s"><img width="240" height="144" src="%s"></a></section>
        <section id="t" hidden><p>%s</p></section>
        <section id="l" hidden><a href="%s">Link to the pier</a></section>
        <script>
        addEventListener('keydown', event => {
            const section = document.getElementById(event.key);
            if (!section) return;
            document.querySelectorAll('section').forEach(el => el.hidden = el !== section);
            document.getSelection().removeAllRanges();
            if (event.key === 't') document.getSelection().selectAllChildren(section.firstElementChild);
            document.title = {i:'Drop image',t:'Drop text',l:'Drop link'}[event.key];
        });
        </script>""" % [LINK,PICTURE,PASSAGE,LINK])
    page.close()
    if not space.launch("chrome",computer_profile("shore")):
        check(false,"Launch hosted Chrome with the disposable drop page")
        return
    var chrome := await ready_slot("chrome",space.sessions.app_owner("chrome",computer_profile("shore")))
    if chrome < 0: return
    var view = space.views[chrome]
    view.place_floating(Vector2(35,92),Vector2i(640,370))
    await pause(.7)
    if not await title_has(chrome,"Drop image"):
        check(false,"Chrome loads the disposable drop page")
        return
    for example in [[KEY_T,"text","paper"],[KEY_L,"link","link"],[KEY_I,"image","photo"]]:
        await keyboard(example[0])
        check(await title_has(chrome,"Drop "+example[1],4.),"Chrome displays the "+example[1]+" fixture")
        var before: Array = db.objects.keys()
        await _drag_payload(view.display_rect.get_center(),dest)
        var timeout:=Time.get_ticks_msec()+3500
        while db.objects.size()<=before.size() and Time.get_ticks_msec()<timeout:
            await process_frame
        var added: Array = db.objects.values().filter(func(item): return not before.has(item.id))
        check(added.size()==1,"Chrome "+example[1]+" adds one item")
        if added.size()!=1: continue
        var item: Dictionary = added[0]
        check(item.kind==example[2] and not item.holder and item.area=="bay" and Vector2(item.x,item.z).distance_to(landing)<.07,
            "Chrome "+example[1]+" lands under the release point as "+example[2])
        if item.kind=="link":
            check(item.url==LINK,"Chrome link preserves the full destination")
        elif item.has("asset"):
            var stored: String = db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)
            if example[1]=="image":
                var copied := Image.load_from_file(stored)
                check(copied and copied.get_size()==image.get_size() and copied.get_pixel(0,0).to_html()=="123456aa",
                    "Chrome image preserves the full picture and alpha")
            elif example[1]=="text":
                check(FileAccess.get_file_as_string(stored)==PASSAGE,"Chrome text preserves the selected Unicode text")
        check(not desk._held and not feeds.cursor._copy_hint.visible,"Release clears the browser drag and its hint")
        if example[1]=="image":
            await _open_dropped_photo(chrome,item.id)
        check(not db.undo() and db.objects[item.id].holder,"Undo retrieves the browser drop")
        await pause(.25)


func _open_dropped_photo(chrome: int, id: String) -> void:
    var config := output.path_join("config")
    var applications := output.path_join("data/applications")
    DirAccess.make_dir_recursive_absolute(applications)
    var entry := FileAccess.open(applications.path_join("puffin-qa-chrome.desktop"),FileAccess.WRITE)
    entry.store_string("[Desktop Entry]\nName=QA Chrome\nType=Application\nExec=/usr/bin/google-chrome-stable %U\nMimeType=image/png;\n")
    entry.close()
    var associations := FileAccess.open(config.path_join("mimeapps.list"),FileAccess.WRITE)
    associations.store_string("[Default Applications]\nimage/png=puffin-qa-chrome.desktop;\n")
    associations.close()
    var current: Dictionary = feeds.info(chrome)
    var windows: Array = feeds.windows().map(func(window): return window.token)
    await leave_hosted_app()
    game.click_world(id)
    check(await title_has(chrome,PICTURE,6.),"Open the dropped photo in the current Chrome window")
    var opened: Dictionary = feeds.info(chrome)
    check(opened.get("token")==current.token and opened.get("pid")==current.pid
        and opened.get("computer")==current.computer and opened.get("instance")==current.instance
        and feeds.windows().all(func(window): return window.token in windows),
        "Opening the photo reuses the same Chrome profile and never starts a default-app window")


func _clipboard(slot: int):
    for key in [KEY_I, KEY_L, KEY_T, KEY_F]:
        space.open_view(slot)
        await pause(.3)
        var before: int = db.native.desktop_clipboard_generation()
        await keyboard(key)
        var limit := Time.get_ticks_msec()+3000
        while before==db.native.desktop_clipboard_generation() and Time.get_ticks_msec()<limit:
            await process_frame
        if before==db.native.desktop_clipboard_generation():
            check(false, "Hosted app made a new selection for "+OS.get_keycode_string(key))
            return
        var count: int = db.objects.size()
        await keyboard(KEY_V,true)
        await pause(.15)
        check(count==db.objects.size(), "Paste in a focused app stays there")
        await leave_hosted_app()
        game.open("storage",{"id":"trunk"})
        await pause(.25)
        var expected: int = db.inside("trunk").size()+(3 if key==KEY_F else 1)
        await keyboard(KEY_V,true)
        limit = Time.get_ticks_msec()+6000
        while db.inside("trunk").size()<expected and Time.get_ticks_msec()<limit:
            await process_frame
        var items: Array = db.inside("trunk")
        check(items.size()==expected, "Hosted copy reaches the open trunk for "+OS.get_keycode_string(key))
        if key==KEY_L:
            check(items.any(func(o):return o.get("url")=="https://example.org/from-app"), "Copied address becomes a link")
        for item in items:
            if not item.get("filename",""): continue
            var file: String = db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)
            if key==KEY_I and item.filename=="Clipboard.png":
                var image := Image.load_from_file(file)
                check(image and image.get_size()==Vector2i(42,36) and image.get_pixel(0,0).to_html()=="123456aa","Actual Wayland bitmap preserves alpha")
            elif key==KEY_T and item.filename=="Clipboard.txt":
                check(FileAccess.get_file_as_string(file)=="Private notes · 岸\n","Application text keeps Unicode and newline")
            elif key==KEY_F and item.filename in [MOVIE,"Pier.md","Sample.xyz"]:
                check(FileAccess.get_sha256(file)==FileAccess.get_sha256(output.path_join(item.filename)),"Copied bytes match "+item.filename)
        game.close_all()
        await pause(.2)
