extends Node
## Owns the printer status, island prop behavior, and print file viewers.
const ID := "puffin.snapmaker"
const Studio := preload("res://plugins/snapmaker/studio/models.gd")
const Status := preload("res://plugins/snapmaker/status.gd")
const Widget := preload("res://plugins/snapmaker/widget.gd")
const MESH_FORMATS := ["stl", "obj", "3mf"]
const TOOLPATH_FORMATS := ["gcode", "gco"]

var studio := Studio.new()
var status := Status.new()
var _app


func activate(app, manager) -> void:
    _app = app
    add_child(status)
    status.start(app)
    var widget := Widget.new()
    manager.own(ID, widget.attach(app, status))
    manager.add_hook(ID, &"hud_clock", widget.show_controls)
    add_child(studio)
    studio.setup(app, MESH_FORMATS)
    manager.register_page(ID, "device_preview", status.preview)
    manager.register_page(ID, "printer_camera", status.camera)
    manager.register_page(ID, "model", studio.show_model)
    manager.register_page(ID, "toolpath", studio.show_toolpath)
    manager.register_file_viewer(ID, "model", "Inspect model", MESH_FORMATS, "model")
    manager.register_file_viewer(ID, "toolpath", "Preview toolpath", TOOLPATH_FORMATS, "toolpath")
    manager.add_hook(ID, &"mechanical_ambience", status.ambience)
    if app.initialized: app.ui.refresh_clock()


func deactivate() -> void:
    studio.stop()
    status.stop(not _app.busy)
