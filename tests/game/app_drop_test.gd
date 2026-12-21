extends "res://qa/managed_windows.gd"
## Drive a real file drag through a hosted Wayland client, with a disposable
## source and save. Check both sides of the copy and the release coordinates.
const MOVIE := "Bay + snow #1 雪.mp4"

func _file(name: String) -> Dictionary:
    for item in db.objects.values():
        if item.get("filename","") == name: return item
    return {}

func _drag_file(start: Vector2, dest: Vector2, cancel := false):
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
    prepare_pockets([],7)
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
    if not space.launch(kind,"shore"):
        check(false,"Launch drag source")
        return
    var slot := await ready_slot(kind,"shore")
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
    await _drag_file(start,dest,true)
    check(not _file(MOVIE) and not game._app_drop,"Returning to the app cancels the island drop")
    await _drag_file(start,dest)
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
    await _drag_file(start,dest)
    var pair: Array = db.objects.values().filter(func(item): return item.get("filename","") in [MOVIE,"Pier.md"] and item.id!=movie.id)
    check(pair.size()==2 and rev+1==db.revision and pair.all(func(item): return not item.holder and Vector2(item.x-movie.x,item.z-movie.z).length()<.9),"One group lands beside the pointer")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_Z,true)
    check(pair.size()==2 and pair.all(func(item): return db.objects[item.id].holder==db.LOCKER) and db.inside("bag").size()==7,"One undo retrieves both copies to Locker without overfilling the pockets")
    await _clipboard(slot)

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
