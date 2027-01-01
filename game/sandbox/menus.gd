extends Control
## A keyboard-searchable launcher and workspace switcher above the action bar.
## A desktop host only enumerates its private window titles on explicit request.
const U := preload("res://ui/paint.gd")
const Platform := preload("res://desktop/platform.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")

var _scene
var _sheet: PanelContainer
var _search: LineEdit
var _rows: VBoxContainer
var _workspaces: HBoxContainer
var _first: Button
var _tray := false
var _show_captures := false
var _refresh_queued := false
var _opener: Button


func setup(scene) -> void:
    _scene = scene
    U.fill(self)
    hide()
    resized.connect(_place)
    U.watch_palette(self, _place)


func open(id: String) -> void:
    dismiss(false)
    _opener = _scene.hud.target(id)
    _scene.panel = id
    _tray = id in ["clock", "system"]
    _sheet = Enamel.sheet(self)
    _sheet.name = id.capitalize()
    _sheet.mouse_filter = MOUSE_FILTER_STOP
    var body := U.col(_sheet, U.MD)
    var header := U.row(body, U.SM)
    var apps := id == "apps"
    var symbol := {"apps":"grid", "windows":"desktop", "clock":"clock", "system":"sliders"}
    U.glyph(header, symbol[id], U.ICON_LG, &"sandbox.windows")
    var title := L10n.text("Apps", &"sandbox") if apps else L10n.text("Windows")
    if id == "system": title = L10n.text("System controls")
    if id == "clock": title = L10n.text("Date & time")
    Enamel.label(U.trim(U.txt(header, title, U.TITLE, &"sandbox.readout")), true)
    Enamel.stripes(header)
    var close := _symbol(header, "close", L10n.text("Close"), dismiss)
    if apps:
        _search = U.input(body, L10n.text("Search apps"), "", U.ACTION)
        Enamel.search(_search)
        _search.name = "SearchApps"
        _search.accessibility_name = _search.placeholder_text
        _search.text_changed.connect(func(_query: String): refresh())
        _search.text_submitted.connect(func(_query: String):
            if is_instance_valid(_first): _first.pressed.emit())
        if Platform.wayland(): _scene.desktop.refresh_apps()
    elif not _tray:
        _workspaces = U.row(body, U.SM)
    var frame := U.pad(Enamel.scroll(body), U.XS, U.XS)
    U.stretch(frame)
    _rows = U.col(frame, U.SM)
    show()
    _rows.minimum_size_changed.connect(_place, CONNECT_DEFERRED)
    if _tray:
        _scene.tray.draw(_rows, id)
        _place()
        close.grab_focus()
    else: refresh()
    if apps: _search.grab_focus()
    elif _first: _first.grab_focus()
    U.pop(_sheet, Vector2.UP * U.px(U.SM) if _tray else null)
    _scene.update_status()


func dismiss(restore := true) -> void:
    if not _sheet: return
    if _tray: _scene.tray.leave()
    _tray = false
    _scene.panel = ""
    hide()
    _first = null
    _sheet = null
    _search = null
    _rows = null
    _workspaces = null
    _show_captures = false
    U.clear(self)
    _scene.update_status()
    if restore and is_instance_valid(_opener) and _opener.is_visible_in_tree():
        _opener.grab_focus()
    _opener = null


func cycle_focus(backward: bool) -> void:
    var targets: Array[Control] = []
    for item: Control in _sheet.find_children("*", "Control", true, false):
        if item.focus_mode != FOCUS_ALL or not item.is_visible_in_tree(): continue
        if item is BaseButton and item.disabled: continue
        targets.append(item)
    if targets.is_empty(): return
    var current := get_viewport().gui_get_focus_owner()
    var i := targets.find(current)
    if i < 0: i = 0 if backward else -1
    targets[posmod(i + (-1 if backward else 1), targets.size())].grab_focus()


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        dismiss()
        accept_event()


func _place() -> void:
    if not _sheet or not _rows or not visible: return
    var padding := U.px(U.LG)
    var bottom: float = size.y - _scene.hud.bottom_inset() - padding
    var top: float = _scene.hud.top_inset() + U.px(U.MD)
    var height := _sheet.get_combined_minimum_size().y + _rows.get_combined_minimum_size().y + U.px(U.XS) * 2
    var width: float = U.px(U.LIMIT) + U.px(U.GUTTER) if _tray else 2. * U.px(U.PICKER)
    _sheet.size = Vector2(minf(size.x - 2. * padding, width),
        minf(height, minf(bottom - top, U.px(U.PICKER) * 2. + U.px(U.GUTTER))))
    if _tray:
        _sheet.position = Vector2(size.x - U.px(U.MD) - _sheet.size.x, top).round()
    else:
        var aligned := _opener.get_global_rect().get_center().x - _sheet.size.x * .5
        var limit := size.x * .5 - U.px(U.LARGE) - U.px(U.XS) - _sheet.size.x
        _sheet.position = Vector2(maxf(padding, minf(aligned, limit)), bottom - _sheet.size.y).round()


func request_refresh() -> void:
    if not visible or _tray or _refresh_queued: return
    _refresh_queued = true
    refresh.call_deferred()


func refresh() -> void:
    _refresh_queued = false
    if not visible or _tray: return
    _first = null
    U.clear(_rows)
    if _scene.panel == "apps": _apps()
    else: _windows()
    _place()


func _row(parent: Control, title: String, symbol: String, activate: Callable) -> Button:
    # A window title occupies the remaining width so all close actions align.
    var button := Enamel.button(U.secondary(null, title, activate, symbol))
    parent.add_child(button)
    button.alignment = HORIZONTAL_ALIGNMENT_LEFT
    button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    button.accessibility_name = title
    button.tooltip_text = title
    U.stretch(button)
    if not _first: _first = button
    return button


func _symbol(parent: Control, icon: String, title: String, callback: Callable) -> Button:
    var button := Enamel.button(U.button(parent, "", callback, &"sandbox.panel", &"sandbox.windows", icon, U.COMPACT))
    button.tooltip_text = title
    button.accessibility_name = title
    return button


func _apps() -> void:
    var query := _search.text.strip_edges()
    var icons := {"navigation":"location", "controls":"keyboard", "browser":"browser",
        "terminal":"terminal", "calculator":"grid", "editor":"edit", "files":"folder"}
    for entry: Dictionary in _scene.desktop.apps():
        if entry.kind.begins_with("capture-") and not _show_captures: continue
        if query and not entry.title.containsn(query): continue
        var button := _row(_rows, entry.title, icons.get(entry.kind, "desktop"), _launch.bind(entry.kind))
        if entry.kind in ["navigation", "controls"]: button.name = entry.kind.capitalize()
    if not _show_captures and not query and not Platform.wayland() and _scene.desktop.host.feeds:
        _row(_rows, L10n.text("Choose a window"), "window_restore", _captures)
    if not _first: _message(L10n.text("No matching apps"))


func _captures() -> void:
    _show_captures = true
    _scene.desktop.refresh_apps()
    refresh()
    _search.grab_focus()


func _launch(kind: String) -> void:
    dismiss(false)
    _scene.desktop.launch(kind)


func _windows() -> void:
    var desk = _scene.desktop
    U.clear(_workspaces)
    for i in range(1, desk.WORKSPACE_COUNT + 1):
        var active: bool = desk.workspace == i
        var tab := Enamel.button(U.button(_workspaces, str(i), desk.go.bind(i),
            &"sandbox.panel", &"sandbox.readout", "", U.COMPACT), active)
        Enamel.typeface(tab, true)
        U.type_size(tab, U.LEAD)
        tab.name = "Workspace%d" % i
        tab.tooltip_text = L10n.text("Workspace %d") % i
        tab.accessibility_name = tab.tooltip_text
        U.stretch(tab)
    for item: Dictionary in desk.windows():
        if item.workspace != desk.workspace: continue
        var line := U.row(_rows, U.SM)
        var icon := "window_restore" if item.minimized else "desktop"
        var select := _row(line, item.title, icon, _focus.bind(item.id))
        if item.kind in ["navigation", "controls"]: select.name = item.kind.capitalize()
        if not item.minimized: _symbol(line, "minus", L10n.text("Minimize"), desk.minimize.bind(item.id))
        var detach: bool = item.detach
        _symbol(line, "close", L10n.text("Detach") if detach else L10n.text("Close"), desk.close_window.bind(item.id))
    if not _first:
        _message(L10n.text("No windows here"))
        _first = Enamel.button(U.primary(_rows, L10n.text("Open apps"), open.bind("apps"), "grid"), true)


func _message(title: String) -> void:
    Enamel.label(U.txt(_rows, title, U.BODY, &"sandbox.muted", U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))


func _focus(id: String) -> void:
    dismiss(false)
    _scene.desktop.focus(id)
