extends "res://qa/pdf_open_test.gd"
## Check that Godot hands off a PDF to the MIME handler in an isolated desktop config.

func setup_association(folder: String) -> String:
    var data := folder.path_join("data")
    var config := folder.path_join("config")
    DirAccess.make_dir_recursive_absolute(data.path_join("applications"))
    DirAccess.make_dir_recursive_absolute(config)
    var handler := folder.path_join("puffin-test-open-pdf")
    var received := folder.path_join("received.txt")
    var script := FileAccess.open(handler, FileAccess.WRITE)
    script.store_string("#!/bin/sh\nprintf '%%s' \"$1\" > \"%s\"\n" % received)
    script.close()
    FileAccess.set_unix_permissions(handler, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER)
    FileAccess.open(config.path_join("mimeapps.list"), FileAccess.WRITE).store_string(
        "[Default Applications]\napplication/pdf=puffin-test-pdf.desktop;\n")
    FileAccess.open(data.path_join("applications/puffin-test-pdf.desktop"), FileAccess.WRITE).store_string(
        "[Desktop Entry]\nType=Application\nName=PDF test handler\nExec=puffin-test-open-pdf %f\nMimeType=application/pdf;\nTerminal=false\n")
    FileAccess.open(data.path_join("applications/mimeinfo.cache"), FileAccess.WRITE).store_string(
        "[MIME Cache]\napplication/pdf=puffin-test-pdf.desktop;\n")
    OS.set_environment("XDG_CONFIG_HOME",config)
    OS.set_environment("XDG_DATA_HOME",data)
    OS.set_environment("PATH", folder + ":" + OS.get_environment("PATH"))
    return received


func exercise():
    await boot()
    var item := await import_pdf()
    if item.is_empty():await done();return
    var output := setup_association(db.root.path_join("association-test"))
    game.open("bag")
    game.modules.pockets.item_buttons[item.id].pressed.emit()
    var until := Time.get_ticks_msec() + 6000
    while not FileAccess.file_exists(output) and Time.get_ticks_msec() < until:
        await process_frame
    check(FileAccess.get_file_as_string(output)==managed_path(item), "Linux opens the managed file through the registered PDF app")
    check(game.mode=="bag", "The file handoff leaves the game on Pockets")
    await done()
