extends VBoxContainer

const U := preload("res://ui/paint.gd")
const Displays := preload("res://runtime/display_outputs.gd")

var _displays: Displays
var _picker: OptionButton
var _summary: Label
var _status: Label
var _move: Button
var _apps: Button
var _refresh: Button
var _companion: VBoxContainer
var _background: OptionButton
var _solid: HBoxContainer
var _color: LineEdit
var _apply_color: Button
var _camera_help: Label
var _backgrounds := {}
var _default_background := {}
var _companion_workspaces := false
var _arrangement: VBoxContainer
var _diagram: Control
var _board: StyleBoxFlat
var _tile: StyleBoxFlat
var _selected_tile: StyleBoxFlat
var _hover_tile: StyleBoxFlat
var _focus: StyleBoxFlat
var _apply: Button
var _reset: Button
var _directions: Array[Button] = []
var _fields: Array[LineEdit] = []
var _outputs: Array = []
var _active := ""
var _initial_display := ""
var _before := {}
var _positions := {}
var _busy := false
var _screen_count := 0
var _topology_dirty := false
var _tiles := {}
var _map_scale := 0.
var _hover := ""
var _dragging := ""
var _drag_start := Vector2.ZERO
var _drag_offset := Vector2.ZERO


func setup(app) -> void:
    _displays = app.displays
    _initial_display = app.args.get("display", "")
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
        _apps = U.button(actions, L10n.text("Open apps here"), _open_apps, U.FOG, U.INK, "grid", U.TOOL)
        _apps.name = "OpenDisplayApps"
        _apps.hide()
    _status = U.wrap(U.txt(monitor, "", U.SMALL, U.SOFT, U.REGULAR))
    _status.name = "DisplayStatus"
    if _displays.has_companions():
        app.companions.topology_changed.connect(func(): _topology_dirty = true)
    if _displays.managed():
        _add_workspace_controls()
        _arrangement = U.col(self, U.SM)
        U.txt(_arrangement, L10n.text("Display position"), U.LEAD)
        U.wrap(U.txt(_arrangement, L10n.text("Drag displays to arrange them, or use the arrows to place the selected display."),
            U.SMALL, U.SOFT, U.REGULAR))
        _diagram = Control.new()
        _diagram.name = "DisplayArrangement"
        _diagram.accessibility_name = L10n.text("Display position")
        _diagram.focus_mode = Control.FOCUS_CLICK
        _diagram.clip_contents = true
        _arrangement.add_child(_diagram)
        U.min_height(_diagram, U.EDIT_MEDIUM)
        U.watch_draw(_diagram)
        _board = U.plate(U.PAPER, U.R_SMALL, 0, 0, 0, U.CONTROL_OUTLINE, U.RULE)
        _tile = U.plate(U.FACE, U.R_SMALL, 0, 0, 0, U.CONTROL_OUTLINE, U.RULE)
        _hover_tile = U.plate(U.FACE, U.R_SMALL, 0, 0, 0, U.ACTIVE_OUTLINE, U.FOCUS)
        _selected_tile = U.plate(U.ACTIVE, U.R_SMALL, 0, 0, 0, U.ACTIVE_OUTLINE, U.FOCUS)
        _focus = U.focus_ring(U.R_SMALL)
        _diagram.draw.connect(_draw_arrangement)
        _diagram.gui_input.connect(_map_input)
        _diagram.mouse_exited.connect(_set_hover.bind(""))
        _diagram.focus_entered.connect(_diagram.queue_redraw)
        _diagram.focus_exited.connect(_cancel_drag)
        _diagram.resized.connect(_cancel_drag)
        var arrows := U.row(_arrangement, U.SM)
        _add_direction(arrows, "left", L10n.text("Place display on the left"), Vector2i.LEFT)
        _add_direction(arrows, "up", L10n.text("Place display above"), Vector2i.UP)
        _add_direction(arrows, "down", L10n.text("Place display below"), Vector2i.DOWN)
        _add_direction(arrows, "right", L10n.text("Place display on the right"), Vector2i.RIGHT)
        var buttons := U.row(_arrangement, U.SM)
        _apply = U.button(buttons, L10n.text("Apply positions"), _apply_positions, U.PINE, U.WHITE, "check", U.TOOL)
        _apply.name = "ApplyDisplayPositions"
        _reset = U.button(buttons, L10n.text("Reset changes"), _reset_positions, U.FOG, U.INK, "reload", U.TOOL)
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
    else:
        var host_manages := OS.get_name() == "Windows" or OS.has_environment("WSL_DISTRO_NAME")
        var hint := L10n.text("Arrange monitors in Windows Settings.") if host_manages else \
            L10n.text("Arrange monitors in your desktop’s display settings.")
        if not _displays.can_move():
            hint += " " + L10n.text("Use your desktop’s window controls to move the game.")
        U.wrap(U.txt(self, hint, U.SMALL, U.SOFT, U.REGULAR))
    _read()
    var timer := Timer.new()
    timer.wait_time = .5
    timer.timeout.connect(_check_connections)
    add_child(timer)
    timer.start()


func _add_workspace_controls() -> void:
    _companion = U.col(self, U.SM)
    _companion.hide()
    U.txt(_companion, L10n.text("Secondary display view"), U.LEAD)
    _background = U.dropdown(_companion, L10n.text("Secondary display view"))
    _background.name = "CompanionBackground"
    for label in [L10n.text("Island wallpaper"), L10n.text("Live island camera"), L10n.text("Solid color")]:
        _background.add_item(label)
    _background.item_selected.connect(_change_background)
    _camera_help = U.wrap(U.txt(_companion, L10n.text("Right-drag to look, middle-drag to pan, and scroll to fly. Each display remembers its angle. Choose Play here on its dock to take control."), U.SMALL, U.SOFT, U.REGULAR))
    _solid = U.row(_companion, U.SM)
    _color = U.input(_solid, L10n.text("Hex color"), "", U.TOOL)
    _color.name = "CompanionColor"
    _color.accessibility_name = L10n.text("Hex color")
    _color.max_length = 7
    _color.clear_button_enabled = false
    U.interface_text(_color)
    _color.text_submitted.connect(func(_text: String): _save_color())
    _apply_color = U.button(_solid, L10n.text("Apply color"), _save_color, U.PINE, U.WHITE, "check", U.TOOL)
    _apply_color.name = "ApplyCompanionColor"
    U.wrap(U.txt(_companion, L10n.text("Drag an app by its title bar or top border to another display. You can also use Super+Ctrl+Shift+an arrow key, or choose Move here on the destination display."), U.SMALL, U.SOFT, U.REGULAR))


func _add_direction(parent: Control, icon: String, label: String, direction: Vector2i) -> void:
    var button := U.button(parent, "", _place_on_side.bind(direction), U.FOG, U.INK, icon, U.TOOL)
    U.min_width(button, U.TOOL)
    button.name = "PlaceDisplay" + icon.capitalize()
    button.accessibility_name = label
    button.tooltip_text = label
    _directions.append(button)


func _check_connections() -> void:
    if not _busy and (_topology_dirty or DisplayServer.get_screen_count() != _screen_count):
        _read()


func _read() -> void:
    _start()
    _show(await _displays.read(), "", true)


func _start() -> void:
    if _diagram: _cancel_drag()
    _busy = true
    _topology_dirty = false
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
    if selected.is_empty(): selected = _initial_display
    var previous := _before
    _outputs = result.get("outputs", [])
    _active = str(result.game) if result.get("game") != null else ""
    if _background:
        _companion_workspaces = result.get("companion_workspaces", false)
        _backgrounds = result.get("backgrounds", {})
        _default_background = result.get("default_background", _displays.default_background())
    if _apps: _apps.visible = result.get("native_apps", false) and _outputs.size() > 1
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
    else:
        _edit_status()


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
    if _companion:
        _companion.visible = _companion_workspaces and not _selected().is_empty()
        var saved: Dictionary = _backgrounds.get(_selected(), _default_background)
        _background.select(Displays.BACKGROUNDS.find(saved.get("mode", "camera")))
        _camera_help.visible = _background.selected == Displays.BACKGROUNDS.find("camera")
        _color.text = saved.get("color", "#000000")
        _solid.visible = _background.selected == Displays.BACKGROUNDS.find("solid")
    _update_buttons()
    if _diagram: _diagram.queue_redraw()


func _changed(_text: String) -> void:
    var output := _selected()
    if not output.is_empty():
        _positions[output] = _fields.map(func(field: LineEdit):
            return int(field.text) if field.text.is_valid_int() else field.text)
    _edit_status()
    _update_buttons()
    _diagram.queue_redraw()


func _edit_status() -> void:
    if _positions != _before:
        _status.text = L10n.text("Positions changed. Apply positions to save them.")
    elif not _active.is_empty():
        _status.text = L10n.text("Game display · %s") % _name(_active)
    elif _outputs.is_empty():
        _status.text = L10n.text("No displays available.")
    else:
        _status.text = ""


func _rectangles() -> Dictionary:
    var rectangles := {}
    for output: Dictionary in _outputs:
        var coords: Array = _positions[output.name]
        var prior: Array = _before[output.name]
        var x := int(coords[0]) if str(coords[0]).is_valid_int() else int(prior[0])
        var y := int(coords[1]) if str(coords[1]).is_valid_int() else int(prior[1])
        rectangles[output.name] = Rect2i(x, y, output.rect.width, output.rect.height)
    return rectangles


func _fit_tiles(inset: float) -> void:
    _tiles.clear()
    var rectangles := _rectangles()
    if rectangles.is_empty(): return
    var bounds: Rect2i = rectangles.values()[0]
    for rect: Rect2i in rectangles.values(): bounds = bounds.merge(rect)
    var available := _diagram.size - Vector2.ONE * 2. * inset
    _map_scale = maxf(0., minf(available.x / bounds.size.x, available.y / bounds.size.y))
    var origin := (_diagram.size - Vector2(bounds.size) * _map_scale) * .5
    for output: String in rectangles:
        var rect: Rect2i = rectangles[output]
        _tiles[output] = Rect2(origin + Vector2(rect.position - bounds.position) * _map_scale,
            Vector2(rect.size) * _map_scale)


func _draw_arrangement() -> void:
    _diagram.draw_style_box(_board, Rect2(Vector2.ZERO, _diagram.size))
    var inset := float(U.px(U.SM))
    if _dragging.is_empty(): _fit_tiles(inset)
    var selected := _selected()
    for output: String in _tiles:
        if output != selected: _draw_tile(output, _tiles[output], inset)
    if _tiles.has(selected):
        var tile: Rect2 = _tiles[selected]
        tile.position += _drag_offset
        _draw_tile(selected, tile, inset)
    if _diagram.has_focus():
        _diagram.draw_style_box(_focus, Rect2(Vector2.ZERO, _diagram.size))


func _draw_tile(output: String, tile: Rect2, inset: float) -> void:
    var selected := output == _selected()
    var style := _selected_tile if selected else (_hover_tile if output == _hover else _tile)
    _diagram.draw_style_box(style, tile)
    var text_size := U.px(U.CAPTION)
    var font := U.font(U.STRONG)
    if tile.size.x > 2. * inset and tile.size.y > text_size:
        var baseline := tile.get_center().y + (font.get_ascent(text_size) - font.get_descent(text_size)) * .5
        _diagram.draw_string(font, Vector2(tile.position.x + inset, baseline), output,
            HORIZONTAL_ALIGNMENT_CENTER, tile.size.x - 2. * inset, text_size, U.foreground(U.ACTIVE_INK if selected else U.INK))


func _hit(at: Vector2) -> String:
    # The selected display is the top hit when coordinates have been typed over another.
    var selection := _selected()
    if _tiles.has(selection) and _tiles[selection].has_point(at): return selection
    for output: String in _tiles:
        if _tiles[output].has_point(at): return output
    return ""


func _set_hover(output: String) -> void:
    _hover = output
    _diagram.mouse_default_cursor_shape = Control.CURSOR_DRAG if not _dragging.is_empty() else (
        Control.CURSOR_POINTING_HAND if not output.is_empty() and not _busy else Control.CURSOR_ARROW)
    _diagram.queue_redraw()


func _cancel_drag() -> void:
    _dragging = ""
    _drag_offset = Vector2.ZERO
    _set_hover("")


func _input(event: InputEvent) -> void:
    if not _dragging.is_empty() and event.is_action_pressed(&"ui_cancel"):
        _cancel_drag()
        get_viewport().set_input_as_handled()


func _map_input(event: InputEvent) -> void:
    if _busy or _map_scale <= 0.: return
    if event is InputEventMouseMotion:
        if _dragging.is_empty():
            _set_hover(_hit(event.position))
        else:
            _drag_offset = event.position - _drag_start
            _diagram.queue_redraw()
    elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        if event.pressed:
            var output := _hit(event.position)
            if output.is_empty(): return
            for index in _outputs.size():
                if _outputs[index].name == output:
                    _picker.select(index)
                    _select(index)
                    break
            _dragging = output
            _drag_start = event.position
            _set_hover(output)
        elif not _dragging.is_empty():
            var motion: Vector2 = event.position - _drag_start
            _cancel_drag()
            if not event.canceled and motion.length() >= U.px(U.XS):
                var rect: Rect2i = _rectangles()[_selected()]
                _place(rect.position + Vector2i((motion / _map_scale).round()))
        _diagram.accept_event()


func _place_on_side(direction: Vector2i) -> void:
    var rect: Rect2i = _rectangles()[_selected()]
    _place(rect.position, direction)


func _place(desired: Vector2i, direction := Vector2i.ZERO) -> void:
    var rectangles := _rectangles()
    var selected := _selected()
    var moving: Rect2i = rectangles[selected]
    rectangles.erase(selected)
    var closest := float(INF)
    var placement := moving.position
    for anchor: Rect2i in rectangles.values():
        for side: Vector2i in [Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN, Vector2i.RIGHT]:
            if direction != Vector2i.ZERO and side != direction: continue
            var axis := 0 if side.x else 1
            var cross := 1 - axis
            var point := desired
            point[axis] = anchor.position[axis] - moving.size[axis] if side[axis] < 0 else anchor.end[axis]
            if direction == Vector2i.ZERO:
                # Leave a usable edge for the cursor to cross. Snap nearly aligned edges flush.
                var overlap := maxi(1, floori(mini(moving.size[cross], anchor.size[cross]) * .25))
                point[cross] = clampi(desired[cross], anchor.position[cross] - moving.size[cross] + overlap,
                    anchor.end[cross] - overlap)
                var start := anchor.position[cross]
                var end := anchor.end[cross] - moving.size[cross]
                var aligned := start if absi(point[cross] - start) <= absi(point[cross] - end) else end
                if absf((point[cross] - aligned) * _map_scale) <= U.px(U.SM):
                    point[cross] = aligned
            else:
                point[cross] = anchor.position[cross]
            var candidate := Rect2i(point, moving.size)
            if rectangles.values().any(func(rect: Rect2i) -> bool: return candidate.intersects(rect)): continue
            var distance := Vector2(point).distance_squared_to(Vector2(desired))
            if distance < closest:
                closest = distance
                placement = point
    if is_inf(closest):
        _status.text = L10n.text("There is no room on that side. Try a different edge.")
        return
    _positions[selected] = [placement.x, placement.y]
    _select(_picker.selected)
    _edit_status()


func _update_buttons() -> void:
    _picker.disabled = _busy or _outputs.size() < 2
    _refresh.disabled = _busy
    if _background:
        _background.disabled = _busy
        _color.editable = not _busy
        _apply_color.disabled = _busy
    if _move: _move.disabled = _busy or _outputs.size() < 2 or _selected() == _active
    if _apps:
        _apps.disabled = _busy or _active.is_empty() or _selected() == _active
        _apps.tooltip_text = L10n.text("Select another display to open native apps.") if _selected() == _active else ""
    if _apply:
        _apply.disabled = _busy or _positions == _before
        _reset.disabled = _apply.disabled
        for field in _fields: field.editable = not _busy
        for button in _directions: button.disabled = _busy or _outputs.size() < 2


func _reset_positions() -> void:
    _positions = _before.duplicate(true)
    _select(_picker.selected)
    _edit_status()


func _move_game() -> void:
    var target := _selected()
    _start()
    var result: Dictionary = await _displays.move_to(target)
    _show(result, L10n.text("Game moved to %s.") % _name(target), true)


func _change_background(index: int) -> void:
    var saved: Dictionary = _backgrounds.get(_selected(), _default_background)
    await _save_background(Displays.BACKGROUNDS[index], saved.get("color", "#000000"))


func _save_color() -> void:
    if _busy: return
    var color := _color.text.strip_edges().trim_prefix("#")
    if color.length() != 6 or not color.is_valid_hex_number():
        _status.text = L10n.text("Enter a six-digit hex color such as #123031.")
        return
    await _save_background("solid", "#" + color)


func _save_background(mode: String, color: String) -> void:
    var target := _selected()
    _start()
    var result: Dictionary = await _displays.set_background(target, mode, color)
    _show(result, L10n.text("Workspace background saved."), true)


func _open_apps() -> void:
    var target := _selected()
    _start()
    var result: Dictionary = await _displays.open_apps(target)
    _show(result, L10n.text("App launcher opened on %s.") % _name(target), true)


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
        "Select another display to open native apps.":
            _status.text = L10n.text("Select another display to open native apps.")
        "The native app launcher is unavailable.":
            _status.text = L10n.text("The native app launcher is unavailable.")
        _:
            _status.text = message
    _update_buttons()
