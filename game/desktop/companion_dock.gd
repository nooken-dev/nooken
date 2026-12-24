extends Node
## Draw the regular Paint controls into a small Wayland overlay when they change.

const U := preload("res://ui/paint.gd")
const WindowDock := preload("res://desktop/window_dock.gd")

var _viewport := SubViewport.new()
var _dock := WindowDock.new()
var _popup: PanelContainer
var _path := ""
var _model := {}
var _apps: Array = []
var _edge := "top"
var _menu := ""
var _page := 0
var _buttons: Array[Dictionary] = []
var _dirty := false
var _drawing := false


func setup(folder: String, output: String, workspace) -> void:
    _path = folder.path_join("dock-" + output + ".frame")
    _viewport.disable_3d = true
    _viewport.transparent_bg = true
    _viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
    add_child(_viewport)
    _dock.theme = U.theme()
    _viewport.add_child(_dock)
    _dock.setup_companion(workspace)
    workspace.desk.app.locations.changed.connect(_redraw)
    U.watch_palette(self, _redraw)


func present(model: Dictionary, apps: Array, edge: String) -> void:
    if model == _model and apps == _apps and edge == _edge: return
    _model = model
    _apps = apps
    _edge = edge
    _redraw()


func command(key: String) -> void:
    match key:
        "close": _menu = ""
        "open-apps":
            _menu = "apps"
            _page = 0
        "previous": _page = maxi(_page - 1, 0)
        "next": _page += 1
        _:
            _menu = "" if key == _menu else key
            _page = 0
    _redraw()


func _redraw() -> void:
    _dirty = true
    if _drawing or _model.is_empty(): return
    _drawing = true
    _draw.call_deferred()


func _draw() -> void:
    while _dirty and not is_queued_for_deletion():
        _dirty = false
        if _popup:
            _dock.remove_child(_popup)
            _popup.queue_free()
            _popup = null
        _buttons.clear()
        var row := _dock.companion_group()
        if _model.workspaces.size() <= 3 and _model.rect.width >= 800:
            for workspace: Dictionary in _model.workspaces:
                var label := str(workspace.name)
                _record(_dock.workspace_button(row, label, workspace.active), label, "workspace", label)
        else:
            _button(row, L10n.text("Workspaces"), "grid", "dock", "workspaces", _menu == "workspaces")
        if not _model.windows.is_empty():
            var active: Dictionary = _model.windows.front()
            for window: Dictionary in _model.windows:
                if window.active: active = window
            if _model.rect.width >= 850:
                _button(row, active.name, "window_maximize", "focus", int(active.id), active.active)
            _button(row, L10n.text("Windows"), "list", "dock", "windows", _menu == "windows")
        _record(_dock.launcher_button(row, L10n.text("Apps"), Callable()), L10n.text("Apps"), "dock", "apps")
        _button(row, L10n.text("Move here"), "right", "move-here", "")
        var play := L10n.text("Resume game") if _model.game_here else L10n.text("Play here")
        var island := _dock.companion_location(row, play)
        _record(island, play, "play", "")
        if not _menu.is_empty(): _build_menu()

        var scale := clampi(ceili(_model.scale), 1, 4)
        _dock.scale = Vector2.ONE * scale
        await get_tree().process_frame
        if is_queued_for_deletion(): break
        var extent := _dock.companion_layout(_popup, not _model.windows.is_empty())
        _viewport.size = extent * scale
        _viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
        await RenderingServer.frame_post_draw
        if is_queued_for_deletion(): break
        if not _dirty: _publish(scale, ceili(_dock.bar.size.y + _dock.shelf_inset(_dock.bar.size.y, true)))
    _drawing = false


func _build_menu() -> void:
    _popup = U.sheet(_dock, U.PAPER, U.R_GROUP, U.LG, U.LG)
    var menu := U.col(_popup, U.XS)
    var items: Array = _apps if _menu == "apps" else _model.get(_menu, [])
    var page_size := clampi(floori(_model.rect.height * .55 / (U.px(U.TOOL) + U.px(U.XS))), 3, 10)
    var count := maxi(1, ceili(float(items.size()) / page_size))
    _page = mini(_page, count - 1)
    for item: Dictionary in items.slice(_page * page_size, (_page + 1) * page_size):
        match _menu:
            "apps": _button(menu, item.name, "grid", "launch", item.id)
            "windows": _button(menu, item.name, "window_maximize", "focus", int(item.id), item.active)
            "workspaces": _button(menu, item.name, "desktop", "workspace", item.name, item.active)
    if items.is_empty(): U.txt(menu, L10n.text("No apps found."), U.SMALL, U.SOFT)
    var actions := U.row(menu, U.XS)
    if _page > 0: _button(actions, L10n.text("Previous"), "left", "dock", "previous")
    if _page + 1 < count: _button(actions, L10n.text("Next"), "right", "dock", "next")
    _button(actions, L10n.text("Close"), "close", "dock", "close")


func _button(parent: Control, label: String, icon: String, action: String, argument: Variant, selected := false) -> void:
    var limit := 42 if parent is VBoxContainer else (8 if action == "workspace" else 20)
    var caption := label.left(limit - 1) + "…" if label.length() > limit else label
    if parent is HBoxContainer and _model.rect.width < 800 and not icon.is_empty(): caption = ""
    var button := _dock.companion_option(parent, icon, caption, selected) if parent is VBoxContainer else \
        _dock.companion_tool(parent, icon, label, caption, selected)
    _record(button, label, action, argument)


func _record(button: Button, label: String, action: String, argument: Variant) -> void:
    button.accessibility_name = label
    _buttons.append({"button": button, "name": label, "command": action, "argument": argument})


func _publish(scale: int, reserve: int) -> void:
    var image := _viewport.get_texture().get_image()
    if image == null: return
    image.convert(Image.FORMAT_RGBA8)
    var controls: Array = []
    for entry: Dictionary in _buttons:
        var bounds: Rect2 = entry.button.get_global_rect()
        controls.append({"bounds": [floori(bounds.position.x / scale), floori(bounds.position.y / scale),
            ceili(bounds.size.x / scale), ceili(bounds.size.y / scale)],
            "name": entry.name, "command": entry.command, "argument": entry.argument})
    var file := FileAccess.open(_path + ".next", FileAccess.WRITE)
    if not file: return
    file.store_line(JSON.stringify({"rect": _model.rect, "edge": _edge, "reserve": reserve,
        "scale": scale, "width": image.get_width(), "height": image.get_height(), "menu": not _menu.is_empty(),
        "buttons": controls}))
    file.store_buffer(image.get_data())
    file.close()
    DirAccess.rename_absolute(_path + ".next", _path)


func _exit_tree() -> void:
    if not _path.is_empty(): DirAccess.remove_absolute(_path)
