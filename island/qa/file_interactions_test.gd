extends "res://qa/ui_test.gd"

const U := preload("res://ui/paint.gd")
const FILENAME := "Island notes.md"
var _opened := ""


func _install_handler(directory: String) -> void:
    var data := directory.path_join("applications")
    DirAccess.make_dir_recursive_absolute(data)
    OS.set_environment("XDG_DATA_HOME",directory)
    OS.set_environment("XDG_CONFIG_HOME",directory)
    OS.set_environment("XDG_DATA_DIRS",directory + ":/usr/share")
    _opened = directory.path_join("opened.txt")
    var record := directory.path_join("record.sh")
    _write(record,"printf '%s\\n' \"$2\" >> \"$1\"\n")
    _write(data.path_join("puffin-test-markdown.desktop"),
        "[Desktop Entry]\nType=Application\nName=QA Markdown reader\nMimeType=text/markdown;\n" +
        "Exec=/bin/sh \"%s\" \"%s\" %%f\n" % [record,_opened])
    _write(directory.path_join("mimeapps.list"),"[Default Applications]\ntext/markdown=puffin-test-markdown.desktop;\n")


func _write(path: String, content: String) -> void:
    var output := FileAccess.open(path,FileAccess.WRITE)
    output.store_string(content)
    output.close()


func _job(operation: String, args: Dictionary) -> Dictionary:
    var reply: Array[Dictionary] = []
    game.service.request(operation,args,func(result: Dictionary): reply.append(result))
    var until := Time.get_ticks_msec() + 5000
    while reply.is_empty() and Time.get_ticks_msec() < until: await process_frame
    return reply[0] if reply else {"error":"Job timed out."}


func _opened_files(count: int) -> PackedStringArray:
    var paths := PackedStringArray()
    var until := Time.get_ticks_msec() + 5000
    while paths.size() < count and Time.get_ticks_msec() < until:
        if FileAccess.file_exists(_opened):paths = FileAccess.get_file_as_string(_opened).split("\n",false)
        if paths.size() < count:await process_frame
    return paths


func _point(id: String) -> Vector2:
    return game.stage.camera.unproject_position(game.stage.boxes[id].center)


func _button(panel: Control, label: String) -> Button:
    for button in panel.find_children("*","Button",true,false):
        if button.text == label:return button
    return null


func exercise() -> void:
    root.size = Vector2i(1920,1080)
    var profile := profile_root().path_join("file-actions-%d" % Time.get_ticks_usec())
    var native_open := OS.get_name() == "Linux"
    if native_open:_install_handler(profile.path_join("association"))
    await boot(profile.path_join("island"))
    game.force_input = true
    var result := await _job("import",{"name":FILENAME,"text":"# Bay\n"})
    check(not result.has("error"),"Import a Markdown file into the island vault")
    if result.has("error"):
        await done()
        return
    var item: Dictionary = db.file_item(result)
    var id: String = item.id
    var land := "bay_" + str(db.native.uid())
    item.merge({"area":land,"x":0.,"z":-2.},true)
    check(not db.change({"islands":{land:{"name":"File actions","style":"alpine"}},"put":[item]}),"Leave the file on the floor")
    game.stage.arrive(land,Vector2.ZERO,PI)
    game.stage.pitch = 42.
    game.stage.zoom = 13.
    game.stage.snap_view()
    await process_frame
    check(game.stage.pick(_point(id)) == id,"The floor file is under the pointer")

    if native_open:
        await hit(_point(id))
        var opened := await _opened_files(1)
        check(opened.size() == 1 and opened[0].get_file() == FILENAME and opened[0].begins_with(db.root),
            "Left-click opens the managed file in its registered Markdown app")
        check(not game.mode and not game.stage.footpath.active,"Left-click leaves the island view open")

    for size in [Vector2i(1920,1080),Vector2i(1000,654)]:
        root.size = size
        await process_frame
        for appearance in ["light","dark"]:
            U.apply_theme(appearance)
            await hit(_point(id),MOUSE_BUTTON_RIGHT)
            await create_timer(.26).timeout
            var panel := game.ui.overlay.find_child("FileDetails",true,false) as Control
            check(game.mode == "item" and game.args.id == id and panel != null,
                "Right-click opens the standalone file popup at %s in %s" % [size,appearance])
            if panel:
                check(root.get_visible_rect().grow(1).encloses(panel.get_global_rect()),"File details fit inside the viewport")
                check(not _button(panel,"Read text") and not _button(panel,"Version history"),"File details omit text and history viewers")
                for label in ["Open in default app","Attach to Codex","Hold","Pocket","Rename","Archive","Move"]:
                    var action := _button(panel,label)
                    var style := action.get_theme_stylebox("normal") as StyleBoxFlat if action else null
                    check(style and style.border_width_top > 0,"%s uses an outlined action" % label)
                if DisplayServer.get_name() != "headless" and "--capture-file-details" in OS.get_cmdline_user_args():
                    await capture("file-details-%d-%s" % [root.size.x,appearance])
                await keyboard(KEY_TAB)
                var focused := root.gui_get_focus_owner()
                check(game.mode == "item" and focused and panel.is_ancestor_of(focused),"Tab stays in file details")
            await keyboard(KEY_ESCAPE)
            check(not game.mode,"Escape closes file details")
    if native_open:
        check(FileAccess.get_file_as_string(_opened).split("\n",false).size() == 1,"Inspecting a file does not launch it")
        # The display server owns the real mouse position, even during viewport input replay.
        game.mouse_id = id
        await keyboard(KEY_E)
        check((await _opened_files(2)).size() == 2 and not game.mode,"E opens the file without a popup")
    game.mouse_id = id
    await keyboard(KEY_F)
    check(game.mode == "item" and game.args.id == id,"F opens file details from the keyboard")
    var open := game.ui.overlay.find_child("OpenFile",true,false) as Button
    if open and native_open:
        await click(open)
        check((await _opened_files(3)).size() == 3 and not game.mode,"Open in default app launches the same handler")
    var original := await _job("read",{"asset":item.asset})
    var changed := await _job("write",{"asset":item.asset,"text":"# New notes\n","hash":original.get("hash","")})
    check(not changed.has("error") and not DirAccess.dir_exists_absolute(db.root.path_join("Objects").path_join(item.asset).path_join("Versions")),
        "Saving the file does not create version history")
    await done()
