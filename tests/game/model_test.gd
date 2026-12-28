extends "res://qa/ui_test.gd"

const OBJ := "v 0 0 0\nv 3 0 0\nv 0 4 0\nv 0 0 5\nf 1 3 2\nf 1 2 4\nf 1 4 3\nf 2 3 4\n"
const GCODE := "G90\nM83\nG0 X10 Y10 Z0.2\nG1 X30 E1\n"


func import_model(filename: String, contents: String) -> Dictionary:
    var path: String = db.root.path_join(filename)
    FileAccess.open(path, FileAccess.WRITE).store_string(contents)
    game.service.queue_import(PackedStringArray([path]))
    var until := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < until:
        for item: Dictionary in db.pocket_items():
            if item.get("filename") == filename:
                check(item.kind == "model", "Import " + filename + " as a managed file")
                return item
        await process_frame
    check(false, "Import " + filename)
    return {}


func exercise():
    await boot()
    prepare_pockets()
    var model := await import_model("Harbor tetrahedron.obj", OBJ)
    var toolpath := await import_model("Harbor rings.gcode", GCODE)
    if model.is_empty() or toolpath.is_empty():
        await done()
        return

    check(not game.pages.has("model") and not game.pages.has("toolpath"), "The base game exposes no dedicated mesh or toolpath viewer")
    for item: Dictionary in [model, toolpath]:
        check(game.plugins.file_viewers.match_file(item).is_empty(), "No installed plugin handles " + item.filename)
        game.use(item.id)
        check(game.mode == "item" and game.args.id == item.id
            and game.ui.overlay.find_child("OpenFile", true, false) != null,
            "Open ordinary File details for " + item.filename)
        game.close_all()

    var copy: String = db.root.path_join("Objects").path_join(model.asset).path_join("content").path_join(model.filename)
    check(FileAccess.get_file_as_string(copy) == OBJ, "Keep the managed mesh intact")
    await done()
