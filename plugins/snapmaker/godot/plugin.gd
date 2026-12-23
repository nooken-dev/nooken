extends Node
## Owns the printer status, island prop behavior, and print file viewers.
const ID := "puffin.snapmaker"
const U := preload("res://ui/paint.gd")
const Studio := preload("res://plugins/external/snapmaker/studio/models.gd")
const Status := preload("res://plugins/external/snapmaker/status.gd")
const Widget := preload("res://plugins/external/snapmaker/widget.gd")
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
    manager.add_hook(ID, &"hud_widget_visibility", widget.show_controls)
    manager.add_hook(ID, &"devices_header", _devices_header)
    add_child(studio)
    studio.setup(app, MESH_FORMATS)
    manager.register_page(ID, "device_preview", status.preview)
    manager.register_page(ID, "printer_camera", status.camera)
    manager.register_page(ID, "model", studio.show_model)
    manager.register_page(ID, "toolpath", studio.show_toolpath)
    manager.register_file_viewer(ID, "model", "Inspect model", MESH_FORMATS, "model")
    manager.register_file_viewer(ID, "toolpath", "Preview toolpath", TOOLPATH_FORMATS, "toolpath")
    manager.add_hook(ID, &"mechanical_ambience", status.ambience)
    widget.show_controls(app.ui.widgets_unlocked())


func _devices_header(directory) -> void:
    if status.links.items("printer").is_empty():
        directory.plugin_device(ID, L10n.text("Snapmaker U1"), L10n.text("Pair a printer"), "snapmaker_u1", "printer")


func draw_plugin_settings(page, parent: Control) -> void:
    var devices: VBoxContainer = page.section(parent, L10n.text("Printer"))
    var records: Array = status.links.items("printer")
    var record: Dictionary = records.front() if records else {}
    if records.size() > 1:
        var picker := U.dropdown(devices, L10n.text("Printer"))
        picker.name = "ConfiguredPrinter"
        for item: Dictionary in records:
            picker.add_item(item.name)
            if item.id == _app.args.get("device"):
                picker.select(picker.item_count - 1)
                record = item
        picker.item_selected.connect(func(index: int):
            _app.args.device = records[index].id
            _app.redraw())
    var prop: String = status.directory.context if _app.mode == "devices" else ""
    status.directory.connection_form(devices, "printer", record, prop if status.links.prop_kind(prop) == "printer" else "", true)
    if records: page.link(devices, L10n.text("Pair another printer"), "plus", "device_edit", {"kind":"printer"})
    status.draw_device_settings(page, parent)
    if _app.mode != "devices":
        page.link(parent, L10n.text("Open devices"), "eye", "devices", {"device":record.get("id", "")})


func deactivate() -> void:
    studio.stop()
    status.stop(not _app.busy)
