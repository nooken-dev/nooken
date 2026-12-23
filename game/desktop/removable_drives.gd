extends Node
## A host drive stays reachable while it is attached, even with the dock hidden.

const U := preload("res://ui/paint.gd")
const Platform := preload("res://desktop/platform.gd")
const SECTION := "desktop.removable_drives"

var request: Callable
var _app
var _button: Button
var _menu: PopupMenu
var _drives: Array = []
var _has_snapshot := false
var _checking := false
var _opening := false
var _wait := 0.


func setup(app, parent: Control) -> void:
    _app = app
    _button = U.round_btn(parent,"disk_drive",L10n.text("USB drives"),_activate,U.ACTION,U.MINT,U.PINE)
    _button.name = "RemovableDrives"
    _button.hide()
    _button.minimum_size_changed.connect(place)
    parent.resized.connect(place)
    _menu = PopupMenu.new()
    _menu.name = "RemovableDriveMenu"
    _menu.theme = U.theme()
    _menu.index_pressed.connect(_open_entry)
    _button.add_child(_menu)
    set_process(false)
    if not app.service.qa and not Platform.trial() and OS.get_name() == "Linux" and DisplayServer.get_name() != "headless":
        request = app.service.request
        app.started.connect(func(): set_process(true),CONNECT_ONE_SHOT)


func _process(delta: float) -> void:
    if _checking or _opening: return
    _wait -= delta
    if _wait > 0.: return
    _checking = true
    request.call("removable_drives",{"action":"list"},_refreshed)


func _refreshed(result: Dictionary) -> void:
    _checking = false
    _wait = U.Config.number(SECTION,"poll_seconds",4.,1.,30.)
    if result.has("drives"): observe(result.drives)


func observe(drives: Array) -> void:
    if _has_snapshot and drives == _drives: return
    var added := drives.filter(func(drive):
        return not _drives.any(func(previous): return previous.id == drive.id))
    var announce := _has_snapshot and not added.is_empty()
    _has_snapshot = true
    _drives = drives
    _menu.hide()
    _button.visible = not drives.is_empty()
    if _button.visible:
        var title := L10n.text("Open %s") % drives[0].label if drives.size() == 1 else L10n.text("USB drives (%d)") % drives.size()
        _button.tooltip_text = title
        _button.accessibility_name = title
        place()
    if announce:
        var message := L10n.text("USB drive connected · %s") % added[0].label if added.size() == 1 else L10n.text("%d USB drives connected") % added.size()
        _app.toast(message,"disk_drive")


func place() -> void:
    if not is_instance_valid(_button) or not _button.visible: return
    _button.size = _button.get_combined_minimum_size()
    _button.global_position = _app.ui.drive_indicator_position(_button.size)


func bounds() -> Rect2:
    return _button.get_global_rect() if is_instance_valid(_button) and _button.is_visible_in_tree() else Rect2()


func routes_pointer(event: InputEventMouse) -> bool:
    return bounds().has_point(event.position)


func _activate() -> void:
    if _drives.is_empty(): return
    if _drives.size() == 1:
        _open_entry(0)
        return
    _menu.clear()
    for drive in _drives:
        _menu.add_item("%s · %s" % [drive.label,drive.detail])
    var extent := _menu.get_contents_minimum_size()
    var gap := U.px(U.SM)
    var anchor := bounds()
    var viewport := _button.get_viewport_rect()
    var width := minf(extent.x,viewport.size.x - 2. * gap)
    var left := maxf(gap,anchor.end.x - width)
    var top := anchor.end.y + gap
    if top + extent.y > viewport.end.y - gap: top = maxf(gap,anchor.position.y - extent.y - gap)
    _menu.popup(Rect2i(Vector2i(left,top),Vector2i(ceili(width),0)))
    _menu.set_focused_item.call_deferred(0)


func _open_entry(index: int) -> void:
    if _opening or not request.is_valid() or index < 0 or index >= _drives.size(): return
    _opening = true
    _button.disabled = true
    request.call("removable_drives",{"action":"open","id":_drives[index].id},_opened)


func _opened(result: Dictionary) -> void:
    _opening = false
    _button.disabled = false
    _wait = 0.
    if result.has("error"):
        _app.toast(result.error,"help")
        return
    if not result.has("path"): return
    var path: String = result.path
    if not DirAccess.dir_exists_absolute(path):
        _app.toast(L10n.text("That USB drive is no longer available."),"help")
        return
    var workspace = _app.monitors.workspace
    if workspace:
        workspace.open_path(path)
    elif OS.shell_open(path) != OK:
        _app.toast(L10n.text("Couldn’t open the USB drive."),"help")
