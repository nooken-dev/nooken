extends VBoxContainer

const U := preload("res://ui/paint.gd")
const Displays := preload("res://runtime/display_outputs.gd")

var _displays: Displays
var _picker: OptionButton
var _summary: Label
var _status: Label
var _move: Button
var _refresh: Button
var _arrangement: VBoxContainer
var _diagram: Control
var _tile: StyleBoxFlat
var _selected_tile: StyleBoxFlat
var _apply: Button
var _reset: Button
var _fields: Array[LineEdit] = []
var _outputs: Array = []
var _active := ""
var _before := {}
var _positions := {}
var _busy := false
var _screen_count := 0


func setup(app) -> void:
    _displays = app.displays
    U.separation(self, U.LG)
    var monitor := U.col(self, U.SM)
    U.txt(monitor, L10n.text("Connected display"), U.LEAD)
    _picker = U.dropdown(monitor, L10n.text("Connected display"))
    _picker.name = "ConnectedDisplay"
    U.interface_text(_picker)
    _picker.item_selected.connect(_select)
    _summary = U.wrap(U.txt(monitor, "", U.SMALL, U.SOFT, U.REGULAR))
    U.interface_text(_summary)
    var actions := U.row(monitor, U.SM)
    _refresh = U.button(actions, L10n.text("Refresh"), _read, U.FOG, U.INK, "reload", U.TOOL)
    _refresh.name = "RefreshDisplays"
    if _displays.can_move():
        _move = U.button(actions, L10n.text("Move game here"), _move_game, U.FOG, U.INK, "desktop", U.TOOL)
        _move.name = "MoveGameDisplay"
    if _displays.managed():
        _arrangement = U.col(self, U.SM)
        U.txt(_arrangement, L10n.text("Display position"), U.LEAD)
        U.wrap(U.txt(_arrangement, L10n.text("Use logical pixels. Keep display edges touching so the pointer can cross between them."),
            U.SMALL, U.SOFT, U.REGULAR))
        _diagram = Control.new()
        _diagram.name = "DisplayArrangement"
        _diagram.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _arrangement.add_child(_diagram)
        U.min_height(_diagram, U.EDIT_SHORT)
        U.watch_draw(_diagram)
        _tile = U.plate(U.FACE, U.R_SMALL)
        _selected_tile = U.plate(U.ACTIVE, U.R_SMALL, 0, 0, 0, U.ACTIVE_OUTLINE, U.FOCUS)
        _diagram.draw.connect(_draw_arrangement)
        _diagram.resized.connect(_diagram.queue_redraw)
        var coords := U.row(_arrangement, U.SM)
        for label in [L10n.text("Horizontal (X)"), L10n.text("Vertical (Y)")]:
            var field := U.col(coords, U.XS)
            U.stretch(field)
            U.wrap(U.txt(field, label, U.SMALL))
            var edit := U.input(field, label, "", U.TOOL)
            edit.accessibility_name = label
            edit.clear_button_enabled = false
            edit.max_length = 6
            U.interface_text(edit)
            _fields.append(edit)
            edit.text_changed.connect(_changed)
        _fields[0].name = "DisplayPositionX"
        _fields[1].name = "DisplayPositionY"
        var buttons := U.row(_arrangement, U.SM)
        _apply = U.button(buttons, L10n.text("Apply positions"), _apply_positions, U.PINE, U.WHITE, "check", U.TOOL)
        _apply.name = "ApplyDisplayPositions"
        _reset = U.button(buttons, L10n.text("Reset changes"), _reset_positions, U.FOG, U.INK, "reload", U.TOOL)
    else:
        var host_manages := OS.get_name() == "Windows" or OS.has_environment("WSL_DISTRO_NAME")
        var hint := L10n.text("Arrange monitors in Windows Settings.") if host_manages else \
            L10n.text("Arrange monitors in your desktop’s display settings.")
        if not _displays.can_move():
            hint += " " + L10n.text("Use your desktop’s window controls to move the game.")
        U.wrap(U.txt(self, hint, U.SMALL, U.SOFT, U.REGULAR))
    _status = U.wrap(U.txt(self, "", U.SMALL, U.SOFT, U.REGULAR))
    _status.name = "DisplayStatus"
    _read()
    var timer := Timer.new()
    timer.wait_time = .5
    timer.timeout.connect(_check_connections)
    add_child(timer)
    timer.start()


func _check_connections() -> void:
    if not _busy and DisplayServer.get_screen_count() != _screen_count:
        _read()


func _read() -> void:
    _start()
    _show(await _displays.read(), "", true)


func _start() -> void:
    _busy = true
    _screen_count = DisplayServer.get_screen_count()
    _status.text = L10n.text("Reading displays…")
    _update_buttons()


func _name(output: String) -> String:
    return output if _displays.managed() else L10n.text("Display %d") % (int(output) + 1)


func _show(result: Dictionary, message := "", keep_draft := false) -> void:
    _busy = false
    if result.has("error"):
        _show_error(result.error)
        return
    var selected := _selected()
    var previous := _before
    _outputs = result.get("outputs", [])
    _active = str(result.game) if result.get("game") != null else ""
    _before = {}
    _picker.clear()
    var pick := 0
    for output: Dictionary in _outputs:
        var key: String = output.name
        _picker.add_item(_name(key))
        if _displays.managed(): _before[key] = [int(output.rect.x), int(output.rect.y)]
        if key == (selected if not selected.is_empty() else _active): pick = _picker.item_count - 1
    if not keep_draft or previous != _before: _positions = _before.duplicate(true)
    if not _outputs.is_empty(): _picker.select(pick)
    if _arrangement: _arrangement.visible = _outputs.size() > 1
    _select(pick)
    if not message.is_empty():
        _status.text = message
    elif not _active.is_empty():
        _status.text = L10n.text("Game display · %s") % _name(_active)
    elif _outputs.is_empty():
        _status.text = L10n.text("No displays available.")
    else:
        _status.text = ""


func _selected() -> String:
    var index := _picker.selected
    return _outputs[index].name if index >= 0 and index < _outputs.size() else ""


func _select(index: int) -> void:
    _summary.text = ""
    if index >= 0 and index < _outputs.size():
        var output: Dictionary = _outputs[index]
        var mode: Dictionary = output.current_mode if output.current_mode is Dictionary else output.get("rect", {})
        if mode.has("width"):
            _summary.text = L10n.text("%d × %d px") % [mode.width, mode.height]
            if mode.get("refresh", 0) > 0:
                _summary.text += " · " + (L10n.text("%s Hz") % String.num(float(mode.refresh) / 1000., 2))
        if _positions.has(output.name):
            var position: Array = _positions[output.name]
            for axis in _fields.size(): _fields[axis].text = str(position[axis])
    _update_buttons()
    if _diagram: _diagram.queue_redraw()


func _changed(_text: String) -> void:
    var output := _selected()
    if not output.is_empty():
        _positions[output] = _fields.map(func(field: LineEdit):
            return int(field.text) if field.text.is_valid_int() else field.text)
    _update_buttons()
    _diagram.queue_redraw()


func _draw_arrangement() -> void:
    if _outputs.is_empty(): return
    var rectangles := {}
    var bounds := Rect2()
    for output: Dictionary in _outputs:
        var coords: Array = _positions[output.name]
        var rect := Rect2(float(coords[0]), float(coords[1]), output.rect.width, output.rect.height)
        bounds = rect if rectangles.is_empty() else bounds.merge(rect)
        rectangles[output.name] = rect
    var inset := float(U.px(U.SM))
    var scale := maxf(0., minf((_diagram.size.x - 2. * inset) / bounds.size.x,
        (_diagram.size.y - 2. * inset) / bounds.size.y))
    var origin := (_diagram.size - bounds.size * scale) * .5
    var text_size := U.px(U.CAPTION)
    var font := U.font(U.STRONG)
    for output: String in rectangles:
        var rect: Rect2 = rectangles[output]
        var tile := Rect2(origin + (rect.position - bounds.position) * scale, rect.size * scale)
        var selected := output == _selected()
        _diagram.draw_style_box(_selected_tile if selected else _tile, tile)
        if tile.size.x > 2. * inset and tile.size.y > text_size:
            var baseline := tile.get_center().y + (font.get_ascent(text_size) - font.get_descent(text_size)) * .5
            _diagram.draw_string(font, Vector2(tile.position.x + inset, baseline), output,
                HORIZONTAL_ALIGNMENT_CENTER, tile.size.x - 2. * inset, text_size, U.foreground(U.ACTIVE_INK if selected else U.INK))


func _update_buttons() -> void:
    _picker.disabled = _busy or _outputs.size() < 2
    _refresh.disabled = _busy
    if _move: _move.disabled = _busy or _outputs.size() < 2 or _selected() == _active
    if _apply:
        _apply.disabled = _busy or _positions == _before
        _reset.disabled = _apply.disabled
        for field in _fields: field.editable = not _busy


func _reset_positions() -> void:
    _positions = _before.duplicate(true)
    _select(_picker.selected)


func _move_game() -> void:
    var target := _selected()
    _start()
    var result: Dictionary = await _displays.move_to(target)
    _show(result, L10n.text("Game moved to %s.") % _name(target), true)


func _apply_positions() -> void:
    var positions := {}
    for output: String in _positions:
        var coords: Array = _positions[output]
        if coords.any(func(value): return not str(value).is_valid_int()):
            _status.text = L10n.text("Enter whole numbers for both display coordinates.")
            return
        positions[output] = coords.map(func(value): return int(value))
    _start()
    var result: Dictionary = await _displays.arrange(_before, positions)
    _show(result, L10n.text("Display positions saved."))


func _show_error(message: String) -> void:
    match message:
        "The desktop compositor is unavailable.":
            _status.text = L10n.text("The desktop compositor is unavailable.")
        "A display changed. Review the connected displays and try again.":
            _status.text = L10n.text("A display changed. Review the connected displays and try again.")
        "Enter display positions between −32768 and 32768.":
            _status.text = L10n.text("Enter display positions between −32768 and 32768.")
        "Display positions overlap.":
            _status.text = L10n.text("Display positions overlap.")
        "Keep the edges of the displays touching so the pointer can travel between them.":
            _status.text = L10n.text("Use logical pixels. Keep display edges touching so the pointer can cross between them.")
        "The compositor could not move the game to that display.":
            _status.text = L10n.text("The compositor could not move the game to that display.")
        _:
            _status.text = message
    _update_buttons()
