extends Control
## A keyboard-searchable launcher and workspace switcher above the action bar.
## Built-in tools share the launcher with apps from Nooken's Linux compositor.
const U := preload("res://ui/paint.gd")
const Platform := preload("res://desktop/platform.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const KeyEditor := preload("res://desktop/key_editor.gd")
const HEADINGS := {
    "windows":["Windows", "desktop"], "system":["System controls", "sliders"],
    "clock":["Date & time", "clock"], "dock_settings":["Dock settings", "settings"],
    "sound":["Sound", "volume"], "power":["Power", "power"],
    "wifi":["Wi-Fi", "wifi"], "bluetooth":["Bluetooth", "bluetooth"],
}

var _scene
var _sheet: PanelContainer
var _search: LineEdit
var _rows: VBoxContainer
var _workspaces: GridContainer
var _first: Button
var _tray := false
var _refresh_queued := false
var _opener: Control
var _editor: KeyEditor
var _app_catalog: Array = []
var _app_revision := -1
var _app_rows: Array[Button] = []
var _app_messages: Array[Label] = []


func setup(scene) -> void:
    _scene = scene
    U.fill(self)
    hide()
    resized.connect(layout)
    U.watch_palette(self, layout)


func open(id: String, restore_target: Control = null) -> void:
    dismiss(false)
    var dock := id == "dock_settings"
    _opener = restore_target if restore_target else _scene.hud.target(id)
    _scene.panel = id
    if id == "shortcuts":
        _open_shortcuts()
        return
    var apps := id == "apps"
    _tray = not apps and id != "windows"
    _sheet = Enamel.sheet(self, U.FOCUS, U.FOCUS, Enamel.Face.ACTIVE)
    _sheet.name = id.capitalize()
    _sheet.mouse_filter = MOUSE_FILTER_STOP
    var stack := U.col(_sheet, 0)
    var header := U.row(U.pad(stack, U.SNUG, 0), U.SNUG)
    U.min_height(header, U.DENSE)
    if dock:
        var back := _title_action(header, "back", L10n.text("Back"), dismiss)
        back.name = "DockSettingsBack"
        _sheet.name = "DockSettings"
    else:
        U.glyph(header, "grid" if apps else HEADINGS[id][1], U.ICON_SM, &"sandbox.selected")
    var title := L10n.text("Apps", &"sandbox") if apps else L10n.text(HEADINGS[id][0])
    Enamel.label(U.trim(U.txt(header, title, U.SMALL, &"sandbox.chrome_text")), true)
    var close := _title_action(header, "close", L10n.text("Close"), dismiss)
    var inset := U.stretch(U.pad(stack, U.SM, U.SM), true)
    var body := U.col(inset, U.XS)
    if apps or dock:
        _search = U.input(body, L10n.text("Search apps"), "", U.MINI)
        Enamel.search(_search)
        _search.name = "SearchApps" if apps else "SearchDockApps"
        _search.accessibility_name = _search.placeholder_text
        if apps:
            _search.text_changed.connect(func(_query: String): refresh())
            _search.text_submitted.connect(func(_query: String):
                if is_instance_valid(_first): _first.pressed.emit())
            _scene.desktop.refresh_apps()
    elif not _tray:
        _workspaces = U.grid(body, 5, U.XS)
    var frame := U.pad(Enamel.scroll(body), U.XS if _tray else U.XXS, U.XXS)
    U.stretch(frame)
    _rows = U.col(frame, U.XS if _tray else U.HAIR)
    show()
    _rows.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
    if _tray:
        _scene.tray.draw(_rows, id, _search)
        layout()
        close.grab_focus()
    else: refresh()
    if _search: _search.grab_focus()
    elif _first: _first.grab_focus()
    U.pop(_sheet, Vector2.UP * U.px(U.SM) if _tray else null)
    _scene.update_status()


func _open_shortcuts() -> void:
    move_to_front()
    var shade := U.panel(self, &"desktop.launcher_shade", 0)
    shade.mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(shade)
    var center := U.center(self)
    center.mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(center)
    _sheet = U.sheet(center, U.PAPER, U.R_DIALOG, U.XL, U.XL)
    _sheet.name = "KeyboardShortcuts"
    _sheet.mouse_filter = MOUSE_FILTER_STOP
    _editor = KeyEditor.new()
    show()
    var desktop = _scene.desktop
    _editor.draw_for(_sheet, self, desktop.shortcuts.bindings, dismiss, desktop.shortcuts.altgr,
        {"notify":_shortcut_notice}, desktop.shortcut_ids())
    _scene.update_status()


func _shortcut_notice(message: String, compact: bool) -> void:
    if compact: _scene.desktop.notice.emit(message)


func refresh_shortcuts() -> void:
    if _editor: _editor.config_changed()


func recording_shortcut() -> bool:
    return _editor != null and _editor.recording()


func shortcut_key(event: InputEventKey) -> bool:
    return _editor != null and (_editor.record(event) if _editor.recording() else _editor.key(event))


func shortcut_pointer(event: InputEventMouseButton) -> bool:
    return _editor != null and (_editor.recording() or _sheet.get_global_rect().has_point(event.position)) \
        and _editor.pointer(event)


func launcher_ready() -> bool:
    return _scene.panel == "apps" and is_instance_valid(_search) and _search.text.is_empty()


func dismiss(restore := true) -> void:
    if not _sheet: return
    var dock: bool = _scene.panel == "dock_settings"
    if _tray: _scene.tray.leave()
    _tray = false
    if _editor: get_parent().move_child(self, _scene.hud.get_index())
    _editor = null
    _scene.panel = ""
    hide()
    _first = null
    _sheet = null
    _search = null
    _rows = null
    _workspaces = null
    _app_catalog = []
    _app_revision = -1
    _app_rows.clear()
    _app_messages.clear()
    U.clear(self)
    _scene.update_status()
    if restore and dock:
        _scene.tray.return_to_settings()
    elif restore:
        var target: Control = _opener if _opener_available() else _scene.hud.target("system")
        if target and target.is_visible_in_tree(): target.grab_focus()
    _opener = null


func _opener_available() -> bool:
    return is_instance_valid(_opener) and _opener.is_visible_in_tree() and _opener.focus_mode != FOCUS_NONE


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


func layout() -> void:
    if not _sheet or not _rows or not visible: return
    var padding := U.px(U.GAP)
    var bottom: float = size.y - _scene.menu_bottom_inset()
    var top: float = _scene.hud.top_inset() + padding
    var height := _sheet.get_combined_minimum_size().y + _rows.get_combined_minimum_size().y + 2 * U.px(U.XXS)
    var width := U.px(U.LIMIT) if _tray else U.px(U.LIMIT) - padding
    _sheet.size = Vector2(minf(size.x - 2. * padding, width),
        minf(height, minf(bottom - top, U.px(U.PICKER) * 2. + U.px(U.SNUG))))
    var limit := size.x - padding - _sheet.size.x
    if _tray:
        _sheet.position = Vector2(limit, top).round()
    else:
        var center := size.x * .5
        if _opener_available():
            center = _opener.get_global_rect().get_center().x
        var aligned := center - _sheet.size.x * .5
        _sheet.position = Vector2(clampf(aligned, padding, limit), bottom - _sheet.size.y).round()


func request_refresh() -> void:
    if not visible or _tray or _editor or _refresh_queued: return
    _refresh_queued = true
    refresh.call_deferred()


func refresh() -> void:
    _refresh_queued = false
    if not visible or _tray or _editor: return
    _first = null
    if _scene.panel == "apps": _apps()
    else:
        U.clear(_rows)
        _windows()
    layout()


func _row(parent: Control, title: String, symbol: String, activate: Callable, kind: String) -> Button:
    # A window title occupies the remaining width so all close actions align.
    var button := Enamel.menu_row(U.secondary(null, title, activate, symbol), kind)
    parent.add_child(button)
    button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    button.accessibility_name = title
    button.tooltip_text = title
    U.stretch(button)
    if not _first: _first = button
    return button


func _title_action(parent: Control, icon: String, title: String, callback: Callable) -> Button:
    var button := Enamel.window_button(U.button(parent, "", callback, U.CLEAR, &"sandbox.chrome_text", icon, U.MINI))
    button.tooltip_text = title
    button.accessibility_name = title
    return button


func _symbol(parent: Control, icon: String, title: String, callback: Callable) -> Button:
    var button := Enamel.symbol(U.button(parent, "", callback, U.CLEAR, &"sandbox.windows", icon, U.MINI))
    button.tooltip_text = title
    button.accessibility_name = title
    return button


func _apps() -> void:
    var catalog := [{"kind":"builder", "title":L10n.text("Builder")}]
    catalog.append_array(_scene.desktop.apps())
    # Native artwork can change independently of the visible catalog.
    if _app_revision != Apps.revision or _app_catalog != catalog:
        U.clear(_rows)
        _app_catalog = catalog.duplicate(true)
        _app_revision = Apps.revision
        _app_rows.clear()
        _app_rows.resize(catalog.size())
    else:
        for label: Label in _app_messages:
            _rows.remove_child(label)
            label.queue_free()
    _app_messages.clear()

    var query := _search.text.strip_edges()
    var row_index := 0
    for i in catalog.size():
        var entry: Dictionary = catalog[i]
        var matches: bool = query.is_empty() or entry.title.containsn(query)
        var button := _app_rows[i]
        if matches and not button:
            var icon := "" if entry.kind == "builder" else Enamel.fallback(entry.kind)
            button = _row(_rows, entry.title, icon, _launch.bind(entry.kind), entry.kind)
            if entry.kind in ["builder", "navigation", "controls", "settings"]:
                button.name = entry.kind.capitalize()
            if entry.kind == "builder":
                U.bind_icon(button, U.badge_texture.bind("res://assets/badges/build.svg"))
                U.icon_width(button, U.ICON_MD)
                for state: StringName in U.BUTTON_STATES:
                    U.font_color(button, Color.WHITE, StringName("icon_" + state + "_color"))
            if button.get_index() != row_index: _rows.move_child(button, row_index)
            _app_rows[i] = button
        if not button: continue
        button.visible = matches
        if matches and not _first: _first = button
        row_index += 1
    if not query and not Platform.wayland(): _app_messages.append(_message(Platform.trial_notice()))
    if not _first: _app_messages.append(_message(L10n.text("No matching apps")))


func _launch(kind: String) -> void:
    dismiss(false)
    if kind == "builder": _scene.set_builder_active(true)
    else: _scene.desktop.launch(kind)


func _windows() -> void:
    var desk = _scene.desktop
    var owner := get_viewport().gui_get_focus_owner()
    var focused := owner.name if owner and owner.get_parent() == _workspaces else &""
    U.clear(_workspaces)
    for i in range(1, desk.WORKSPACE_COUNT + 1):
        var active: bool = desk.workspace == i
        var tab := Enamel.button(U.button(_workspaces, str(i), desk.go.bind(i),
            &"sandbox.panel", &"sandbox.readout", "", U.COMPACT), active)
        tab.name = "Workspace%d" % i
        tab.accessibility_name = L10n.text("Workspace %d") % i
        tab.tooltip_text = _scene.hud.workspace_hint(i)
        U.stretch(tab)
        if tab.name == focused: tab.grab_focus()
    for item: Dictionary in desk.windows():
        if item.workspace != desk.workspace: continue
        var line := U.row(_rows, U.XXS)
        var icon := "window_restore" if item.minimized else "desktop"
        var select := _row(line, item.title, icon, _focus.bind(item.id), item.kind)
        if item.kind in ["navigation", "controls", "settings"]: select.name = item.kind.capitalize()
        if desk.can_minimize(desk.frame(item.id)):
            _symbol(line, "minus", L10n.text("Minimize"), desk.minimize.bind(item.id))
        _symbol(line, "close", L10n.text("Close"), desk.close_window.bind(item.id))
    if not _first:
        _message(L10n.text("No windows here"))
        _first = Enamel.button(U.primary(_rows, L10n.text("Open apps"), open.bind("apps"), "grid"), true)


func _message(title: String) -> Label:
    return Enamel.label(U.txt(_rows, title, U.BODY, &"sandbox.muted", U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))


func _focus(id: String) -> void:
    dismiss(false)
    _scene.desktop.focus(id)
