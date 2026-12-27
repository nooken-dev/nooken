extends "res://qa/ui_test.gd"

const U := preload("res://ui/paint.gd")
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
    check(game.plugins.set_enabled("nooken.snapmaker", true).is_empty(), "Enable Snapmaker")
    var model := await import_model("Harbor tetrahedron.obj", OBJ)
    var toolpath := await import_model("Harbor rings.gcode", GCODE)
    if model.is_empty() or toolpath.is_empty():
        await done()
        return

    check(not game.pages.has("model") and not game.pages.has("toolpath"), "Snapmaker exposes no mesh or toolpath viewer")
    for item: Dictionary in [model, toolpath]:
        check(game.plugins.file_viewers.match_file(item).is_empty(), "Snapmaker offers no file preview for " + item.filename)
        game.use(item.id)
        check(game.mode == "item" and game.args.id == item.id
            and game.ui.overlay.find_child("OpenFile", true, false) != null,
            "Open ordinary File details for " + item.filename)
        game.close_all()

    db.settings["model_looks"] = {model.asset: {"yaw": 0.25, "paint": 1}}
    game.equip(model.id)
    var until := Time.get_ticks_msec() + 6000
    while not game.stage.hands.has_node("Sculpture") and Time.get_ticks_msec() < until:
        await process_frame
    var sculpture := game.stage.hands.get_node_or_null("Sculpture") as MeshInstance3D
    check(sculpture != null and sculpture.mesh.surface_get_array_len(0) == 12,
        "An OBJ builds a bounded mesh for its island prop")
    if sculpture:
        var glaze: ShaderMaterial = sculpture.material_override
        check(glaze.get_shader_parameter("pigment") == U.color(&"plugins.nooken.snapmaker.glaze_papaya"),
            "The prop uses the saved glaze")
    var preview: String = db.root.path_join("Preview/Models").path_join(model.asset)
    check(FileAccess.file_exists(preview + ".mini") and not FileAccess.file_exists(preview + ".positions"),
        "Building the prop creates only a miniature cache")
    var copy: String = db.root.path_join("Objects").path_join(model.asset).path_join("content").path_join(model.filename)
    check(FileAccess.get_file_as_string(copy) == OBJ, "Keep the managed mesh intact")
    await done()
