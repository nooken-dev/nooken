extends "res://qa/pdf_open_test.gd"
## Check file handoff to the MIME handler in an isolated desktop config.

func setup_association(folder: String) -> String:
    var data := folder.path_join("data")
    var config := folder.path_join("config")
    DirAccess.make_dir_recursive_absolute(data.path_join("applications"))
    DirAccess.make_dir_recursive_absolute(config)
    var handler := folder.path_join("nooken-test-open-file")
    var received := folder.path_join("received.txt")
    var script := FileAccess.open(handler, FileAccess.WRITE)
    script.store_string("#!/bin/sh\nprintf '%%s' \"$1\" > \"%s\"\n" % received)
    script.close()
    FileAccess.set_unix_permissions(handler, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER)
    var associations := ""
    var types := ["application/pdf", "text/csv", "text/tab-separated-values"]
    for mime: String in types:
        associations += mime + "=nooken-test-file.desktop;\n"
    FileAccess.open(config.path_join("mimeapps.list"), FileAccess.WRITE).store_string("[Default Applications]\n" + associations)
    FileAccess.open(data.path_join("applications/nooken-test-file.desktop"), FileAccess.WRITE).store_string(
        "[Desktop Entry]\nType=Application\nName=File test handler\nExec=nooken-test-open-file %%f\nMimeType=%s;\nTerminal=false\n" % ";".join(types))
    FileAccess.open(data.path_join("applications/mimeinfo.cache"), FileAccess.WRITE).store_string("[MIME Cache]\n" + associations)
    OS.set_environment("XDG_CONFIG_HOME",config)
    OS.set_environment("XDG_DATA_HOME",data)
    OS.set_environment("PATH", folder + ":" + OS.get_environment("PATH"))
    return received


func expect_mime_handler(item: Dictionary, output: String) -> void:
    if FileAccess.file_exists(output): DirAccess.remove_absolute(output)
    game.open("bag")
    game.modules.pockets.item_buttons[item.id].pressed.emit()
    var until := Time.get_ticks_msec() + 6000
    while not FileAccess.file_exists(output) and Time.get_ticks_msec() < until:
        await process_frame
    check(FileAccess.get_file_as_string(output)==managed_path(item), "Linux opens %s through its registered app" % item.filename)
    check(game.mode=="bag", "The file handoff leaves the game on Pockets")


func exercise():
    await boot()
    var item := await import_pdf()
    if item.is_empty():await done();return
    var output := setup_association(db.root.path_join("association-test"))
    await expect_mime_handler(item, output)
    await _check_spreadsheets(output)
    await done()


func _check_spreadsheets(output: String) -> void:
    for extension: String in ["CSV", "tsv"]:
        var separator := "," if extension == "CSV" else "\t"
        var filename := "Seed stock #7." + extension
        var source: String = db.root.path_join(filename)
        FileAccess.open(source, FileAccess.WRITE).store_string(
            "Plant{0}Count\nLupine{0}8\nNasturtium{0}14\n".format([separator]))
        game.service.queue_import(PackedStringArray([source]))
        var until := Time.get_ticks_msec() + 6000
        var item: Dictionary = {}
        while item.is_empty() and Time.get_ticks_msec() < until:
            for candidate: Dictionary in db.pocket_items():
                if candidate.get("filename") == filename:
                    item = candidate
                    break
            if item.is_empty():await process_frame
        check(not item.is_empty(), "Import " + filename)
        if not item.is_empty():await expect_mime_handler(item, output)
