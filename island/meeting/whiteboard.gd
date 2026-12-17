extends Control
## A board is an ordered list of elements. History shares untouched elements.
## A drag or text edit replaces one copy only when the gesture is complete.
const Paint = preload("res://ui/paint.gd")
const Canvas = preload("res://meeting/whiteboard_canvas.gd")
const Data = preload("res://meeting/whiteboard_data.gd")
const TOOLS := {
    "select": ["Select", "pointer", "Drag to move. Double-click to edit a label or add text."],
    "pen": ["Pen", "edit", "Draw a freehand stroke. Switch to Select to move it."],
    "text": ["Text", "M5 8V4H19V8M12 4V20M8 20H16", "Click to write or drag out a text area."],
    "bullet": ["Bullet list", "list", "Click to start a list. Write one idea per line."],
    "check": ["Checklist item", "M3 4H21V21H3ZM7 12L11 16L17 9", "Click to add a task. Tick its box with Select."],
    "sticky": ["Sticky note", "M4 4H20V14L14 20H4ZM14 20V14H20", "Click to write a note or drag to set its size."],
    "rect": ["Rectangle", "M6 5H18Q21 5 21 8V16Q21 19 18 19H6Q3 19 3 16V8Q3 5 6 5Z", "Drag a rectangle. Hold Shift for a square."],
    "ellipse": ["Ellipse", "M22 12A10 8 0 1 1 2 12A10 8 0 1 1 22 12Z", "Drag an ellipse. Hold Shift for a circle."],
    "diamond": ["Decision", "M12 2L22 12L12 22L2 12Z", "Drag a decision diamond. Double-click it to add a question."],
    "line": ["Line", "M4 20L20 4", "Drag a line. Hold Shift to snap to 45°."],
    "arrow": ["Arrow", "M4 20L20 4M10 4H20V14", "Drag toward the arrowhead. Hold Shift to snap to 45°."],
}
const COLORS := {
    "#2c4545": "Ink", "#127866": "Lagoon", "#2c6dae": "Ocean",
    "#8254a5": "Iris", "#c24648": "Coral", "#c07712": "Honey",
}
const HISTORY := 60
var _items: Array = []
var _undo: Array = []
var _redo: Array = []
var _selected := -1
var _tool := "select"
var _ink := Data.DEFAULT_COLOR
var _paper := ""
var _pixels := Data.DEFAULT_SIZE
var _mode := ""
var _start := Vector2.ZERO
var _draft := {}
var _point_budget := 0
var _bullets := false
var _text_budget := 0

var _stage: Control
var _canvas: Canvas
var _surface: Control
var _panel: PanelContainer
var _entry: TextEdit
var _counter: Label
var _hint: Label
var _tools := {}
var _swatches := {}
var _actions := {}
var _font_label: Label
var _fill: Button

static func validate(items: Variant) -> String:
    return Data.validate(items)

func setup(items: Array) -> void:
    var error := validate(items)
    _items = items.duplicate(true) if error.is_empty() else []
    _undo.clear()
    _redo.clear()
    _tool = "select"
    _mode = ""
    _selected = -1
    _draft = {}
    if is_node_ready():
        _panel.hide()
        _refresh(error)

func elements() -> Array:
    if _mode == "edit":
        var pending := _edit_result()
        if validate(pending).is_empty():
            return pending.duplicate(true)
    return _items.duplicate(true)

func _init() -> void:
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    size_flags_horizontal = SIZE_EXPAND_FILL
    size_flags_vertical = SIZE_EXPAND_FILL

func _ready() -> void:
    var column := Paint.col(self, 8)
    Paint.fill(column)
    _toolbar(column)
    _stage = Paint.gap(column)
    _stage.resized.connect(_fit)
    _canvas = Canvas.new()
    _stage.add_child(_canvas)
    _surface = Control.new()
    _surface.name = "BoardSurface"
    _surface.focus_mode = FOCUS_CLICK
    _surface.gui_input.connect(_board_input)
    _surface.draw.connect(_draw_selection)
    _stage.add_child(_surface)
    _hint = Paint.txt(column, "", 16, Paint.SOFT, 740, HORIZONTAL_ALIGNMENT_CENTER)
    Paint.trim(_hint)
    _build_text_editor()
    _fit()
    _refresh()

func _toolbar(column: VBoxContainer) -> void:
    var bar := HFlowContainer.new()
    bar.alignment = FlowContainer.ALIGNMENT_CENTER
    bar.add_theme_constant_override("h_separation", 10)
    bar.add_theme_constant_override("v_separation", 5)
    column.add_child(bar)
    var row := _group(bar)
    for key in TOOLS:
        if key == "rect":
            row = _group(bar)
        var info: Array = TOOLS[key]
        var button := Paint.button(row, "", _choose.bind(key), Paint.CLEAR, Paint.INK, _icon(info[1]), 40, 0, 13)
        button.custom_minimum_size.x = 40
        button.add_theme_constant_override("icon_max_width", 22)
        button.tooltip_text = info[0]
        button.name = key
        _tools[key] = button
    row = _group(bar)
    _fill = Paint.button(row, "Ink", func(): _sync_palette(), Paint.SEA, Paint.PINE, "", 32, 7, 10, 15)
    _fill.toggle_mode = true
    _fill.custom_minimum_size.x = 44
    _fill.tooltip_text = "Switch between ink and fill. Pick the same fill again to clear it."
    for code in COLORS:
        var swatch := Paint.button(row, "", _recolor.bind(code), Paint.CLEAR, Paint.INK, "", 32, 0, 16)
        swatch.custom_minimum_size.x = 32
        swatch.tooltip_text = COLORS[code]
        swatch.draw.connect(_draw_swatch.bind(swatch, code))
        _swatches[code] = swatch
    row = _group(bar)
    _action(row, "minus", "Smaller text", _resize_font.bind(-2))
    _font_label = Paint.txt(row, "", 16, Paint.INK, 850, HORIZONTAL_ALIGNMENT_CENTER)
    _font_label.custom_minimum_size.x = 30
    _action(row, "plus", "Larger text", _resize_font.bind(2))
    row = _group(bar)
    _action(row, "undo", "Undo  ·  Ctrl Z", _history.bind(false))
    _action(row, "redo", "Redo  ·  Ctrl Y", _history.bind(true))
    _action(row, "edit", "Edit label  ·  Enter", _edit_selected)
    _action(row, "copy", "Duplicate  ·  Ctrl D", _duplicate)
    _action(row, "trash", "Delete  ·  Del", _remove)

func _group(parent: Control) -> HBoxContainer:
    return Paint.row(Paint.sheet(parent, Paint.WHITE, 17, 5, 4, 1), 1, BoxContainer.ALIGNMENT_CENTER)

func _icon(key: String) -> Texture2D:
    if not key.begins_with("M"):
        return Paint.Ink.line(key, Paint.INK)
    var img := Image.new()
    img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="72" height="72"><path d="%s" stroke="#2c4545" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round" fill="none"/></svg>' % key)
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func _action(row: HBoxContainer, key: String, hint: String, callback: Callable) -> void:
    var button := Paint.round_btn(row, key, hint, callback, 38, Paint.CLEAR, Paint.INK)
    button.name = key
    _actions[key] = button

func _swatch_color(code: String) -> String:
    if not _fill.button_pressed:
        return code
    return "#" + Paint.WHITE.lerp(Color(code), 0.24).to_html(false)

func _draw_swatch(button: Button, code: String) -> void:
    var center := button.size / 2
    var color := Color(_swatch_color(code))
    button.draw_circle(center, 11, color, true, -1, true)
    if _current_color().to_lower() == _swatch_color(code):
        button.draw_circle(center, 14, Color(code), false, 2, true)
        button.draw_circle(center, 3, Color(code) if _fill.button_pressed else Paint.WHITE, true, -1, true)

func _current_color() -> String:
    if _selected < 0:
        return _paper if _fill.button_pressed else _ink
    if _fill.button_pressed:
        return _items[_selected].get("fill", "")
    return _items[_selected].get("color", Data.DEFAULT_COLOR)

func _sync_palette() -> void:
    _fill.text = "Fill" if _fill.button_pressed else "Ink"
    for button in _swatches.values():
        button.queue_redraw()

func _refresh(message := "") -> void:
    _canvas.items = _items
    _canvas.queue_redraw()
    _surface.queue_redraw()
    _surface.mouse_default_cursor_shape = CURSOR_ARROW if _tool == "select" else CURSOR_CROSS
    for key in _tools:
        _tools[key].add_theme_stylebox_override("normal", Paint.plate(Paint.SUN if key == _tool else Paint.CLEAR, 13))
    var has_item := _selected >= 0
    var can_write: bool = has_item and _items[_selected].type != "pen"
    _fill.disabled = _tool == "pen" or (has_item and not can_write)
    if _fill.disabled:
        _fill.button_pressed = false
    _sync_palette()
    _font_label.text = str(_font_size())
    _actions.undo.disabled = _undo.is_empty()
    _actions.redo.disabled = _redo.is_empty()
    _actions.edit.disabled = not can_write
    _actions.copy.disabled = not has_item
    _actions.trash.disabled = not has_item
    for button in _actions.values():
        button.modulate.a = 0.32 if button.disabled else 1.0
    _hint.text = TOOLS[_tool][2]
    if has_item:
        _hint.text = "Drag a handle to resize. Press Enter to edit the label." if can_write else "Drag to move your stroke or press Delete to remove it."
    if not message.is_empty():
        _hint.text = message

func _fit() -> void:
    var scale_xy := _stage.size / Data.EXTENT
    _canvas.size = Data.EXTENT * minf(scale_xy.x, scale_xy.y)
    _canvas.position = (_stage.size - _canvas.size) / 2
    _surface.position = _canvas.position
    _surface.size = _canvas.size
    _surface.queue_redraw()
    if _mode == "edit":
        _place_editor()

func _zoom() -> float:
    return maxf(_surface.size.x / Data.EXTENT.x, 0.001)

func _choose(key: String) -> void:
    _cancel()
    _tool = key
    _selected = -1
    _refresh()
    _surface.grab_focus()

func _replace(item: Dictionary) -> Array:
    var next := _items.duplicate()
    if _selected >= 0:
        next[_selected] = item
    else:
        next.append(item)
    return next

func _commit(next: Array, selection: int) -> void:
    var error := validate(next)
    if error.is_empty() and _items != next:
        _undo.append(_items)
        if _undo.size() > HISTORY:
            _undo.pop_front()
        _redo.clear()
        _items = next
        _selected = selection
    _cancel()
    _refresh(error)

func _cancel() -> void:
    _mode = ""
    _draft = {}
    _panel.hide()

func _history(forward: bool) -> void:
    var source := _redo if forward else _undo
    if source.is_empty():
        return
    var target := _undo if forward else _redo
    target.append(_items)
    _items = source.pop_back()
    _choose("select")

func _remove() -> void:
    if _selected >= 0:
        var next := _items.duplicate()
        next.remove_at(_selected)
        _commit(next, -1)

func _duplicate() -> void:
    if _selected < 0:
        return
    var next := _items.duplicate()
    var original: Dictionary = _items[_selected]
    var bounds := Data.box(original).abs()
    var offset := Vector2(20, 20)
    if original.type == "check":
        offset = Vector2(0, bounds.size.y + 4)
    if bounds.end.x + offset.x > Data.EXTENT.x:
        offset.x *= -1
    if bounds.end.y + offset.y > Data.EXTENT.y:
        offset.y *= -1
    var item := _move(original, offset)
    if item.type == "check":
        item.checked = false
    next.append(item)
    _commit(next, next.size() - 1)

func _recolor(code: String) -> void:
    if _fill.button_pressed:
        var fill := _swatch_color(code)
        _paper = "" if _current_color().to_lower() == fill else fill
    else:
        _ink = code
    if _selected >= 0:
        var item: Dictionary = _items[_selected].duplicate()
        if not _fill.button_pressed:
            item.color = _ink
        elif _paper.is_empty():
            item.erase("fill")
        else:
            item.fill = _paper
        _commit(_replace(item), _selected)
    else:
        _sync_palette()

func _font_size() -> int:
    return int(_items[_selected].get("size", Data.DEFAULT_SIZE)) if _selected >= 0 else _pixels

func _resize_font(change: int) -> void:
    _pixels = clampi(_font_size() + change, 10, 120)
    if _selected >= 0 and _items[_selected].type != "pen":
        var item: Dictionary = _items[_selected].duplicate()
        item.size = _pixels
        _commit(_replace(item), _selected)
    else:
        _refresh()

func _draw_selection() -> void:
    var zoom := _zoom()
    _surface.draw_rect(Rect2(Vector2.ZERO, _surface.size), Color(Paint.PINE, 0.22), false, 1)
    if _mode == "create" and not _draft.is_empty():
        if _draft.type in ["text", "check"]:
            var preview := Data.box(_draft)
            _surface.draw_rect(Rect2(preview.position * zoom, preview.size * zoom), Paint.TEAL, false, 2)
        return
    if _selected < 0:
        return
    var item: Dictionary = _canvas.items[_selected]
    var rect := Data.box(item)
    if item.type not in ["arrow", "line"]:
        _surface.draw_rect(Rect2(rect.position * zoom, rect.size * zoom).grow(4), Paint.TEAL, false, 2)
    if item.type != "pen":
        for corner in [rect.position, rect.end]:
            _surface.draw_circle(corner * zoom, 7, Paint.PINE, true, -1, true)
            _surface.draw_circle(corner * zoom, 4, Paint.WHITE, true, -1, true)

func _hit(pos: Vector2) -> int:
    var tolerance := 8 / _zoom()
    for i in range(_items.size() - 1, -1, -1):
        var item: Dictionary = _items[i]
        var rect := Data.box(item)
        if not rect.abs().grow(tolerance).has_point(pos):
            continue
        if item.type == "pen":
            var prev := Data.point(item.points[0])
            for pair in item.points:
                var current := Data.point(pair)
                if pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, prev, current)) < tolerance:
                    return i
                prev = current
        elif item.type in ["arrow", "line"]:
            if pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, rect.position, rect.end)) < tolerance:
                return i
        elif item.type in ["diamond", "ellipse"]:
            var v := (pos - rect.get_center()).abs() / (rect.size * 0.5 + Vector2.ONE * tolerance)
            if (v.x + v.y if item.type == "diamond" else v.length()) <= 1.0:
                return i
        else:
            return i
    return -1

func _move(item: Dictionary, delta: Vector2) -> Dictionary:
    var bounds := Data.box(item).abs()
    delta = delta.clamp(-bounds.position, Data.EXTENT - bounds.end)
    if delta == Vector2.ZERO:
        return item
    var moved := item.duplicate()
    if item.type == "pen":
        moved.points = []
        for pair in item.points:
            var p := (Data.point(pair) + delta).clamp(Vector2.ZERO, Data.EXTENT)
            moved.points.append([p.x, p.y])
        for key in ["x", "y", "w", "h"]:
            moved.erase(key)
    else:
        moved.x = item.x + delta.x
        moved.y = item.y + delta.y
    return moved

func _board_input(event: InputEvent) -> void:
    if not event is InputEventMouse or _mode == "edit":
        return
    var pos: Vector2 = (event.position / _zoom()).round().clamp(Vector2.ZERO, Data.EXTENT)
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
            _choose("select")
        elif event.button_index == MOUSE_BUTTON_LEFT:
            if event.pressed:
                _start = pos
                _begin(pos, event.double_click)
            elif not _mode.is_empty():
                _drag(pos, event.shift_pressed)
                _release()
    elif event is InputEventMouseMotion and not _mode.is_empty():
        _drag(pos, event.shift_pressed)

func _begin(pos: Vector2, double_click: bool) -> void:
    if _tool == "select":
        if _selected >= 0 and _items[_selected].type != "pen":
            var rect := Data.box(_items[_selected])
            for corner in [rect.position, rect.end]:
                if corner.distance_to(pos) * _zoom() <= 10:
                    _mode = "first" if corner == rect.position else "last"
                    _draft = _items[_selected].duplicate()
                    _start = rect.end if _mode == "first" else rect.position
                    return
        _selected = _hit(pos)
        _refresh()
        if _selected >= 0:
            var item: Dictionary = _items[_selected]
            if item.type == "check" and Data.checkbox(Data.box(item)).grow(4).has_point(pos):
                var changed := item.duplicate()
                changed.checked = not item.get("checked", false)
                _commit(_replace(changed), _selected)
            elif double_click:
                _edit_selected()
            else:
                _mode = "move"
            return
        if not double_click:
            return
        _tool = "text"
    if _items.size() >= Data.MAX_ITEMS:
        _refresh("The board is full. Delete an element to make space.")
        return
    _mode = "create"
    _draft = {"type": "text" if _tool == "bullet" else _tool, "color": _ink}
    if _tool == "pen":
        _point_budget = Data.MAX_POINTS
        for item in _items:
            _point_budget -= item.get("points", []).size()
        _point_budget = mini(_point_budget, Data.MAX_STROKE)
        if _point_budget < 2:
            _cancel()
            _refresh("Delete a pen stroke to make space.")
            return
        _draft.points = [[pos.x, pos.y]]
    else:
        _draft.size = _pixels
        if not _paper.is_empty():
            _draft.fill = _paper
    _drag(pos, false)

func _drag(pos: Vector2, snap: bool) -> void:
    if _mode == "move":
        _draft = _move(_items[_selected], pos - _start)
    elif _draft.type == "pen":
        var points: Array = _draft.points
        if points.size() < _point_budget and pos.distance_to(Data.point(points[-1])) >= 2:
            points.append([pos.x, pos.y])
        elif points.size() >= _point_budget:
            _hint.text = "Stroke limit reached. Release to start a new stroke."
    else:
        var rect := _draw_bounds(pos, snap)
        _draft.x = rect.position.x
        _draft.y = rect.position.y
        _draft.w = rect.size.x
        _draft.h = rect.size.y
    _canvas.items = _replace(_draft)
    _canvas.queue_redraw()
    _surface.queue_redraw()

func _draw_bounds(pos: Vector2, snap: bool) -> Rect2:
    var segment: bool = _draft.type in ["arrow", "line"]
    var delta := pos - _start
    if _mode == "create" and delta.length() < 5:
        var dims := Data.default_size(_draft.type)
        if _tool == "bullet":
            dims = Vector2(380, 212)
        return Rect2(_start.min(Data.EXTENT - dims), dims)
    if snap:
        if segment:
            delta = Vector2.from_angle(snappedf(delta.angle(), PI / 4)) * delta.length()
        elif _draft.type in ["rect", "ellipse", "diamond"]:
            var direction := Vector2(-1 if delta.x < 0 else 1, -1 if delta.y < 0 else 1)
            var room_x := _start.x if direction.x < 0 else Data.EXTENT.x - _start.x
            var room_y := _start.y if direction.y < 0 else Data.EXTENT.y - _start.y
            delta = direction * minf(maxf(absf(delta.x), absf(delta.y)), minf(room_x, room_y))
        pos = (_start + delta).round().clamp(Vector2.ZERO, Data.EXTENT)
    if segment:
        return Rect2(pos, _start - pos) if _mode == "first" else Rect2(_start, pos - _start)
    var bounds := Rect2(_start, pos - _start).abs()
    var minimum := Vector2(84, 40) if _draft.type in ["text", "sticky", "check"] else Vector2(26, 26)
    bounds.size = bounds.size.max(minimum)
    bounds.position = bounds.position.min(Data.EXTENT - bounds.size)
    return bounds

func _release() -> void:
    if _mode == "create":
        if _tool == "pen":
            if _draft.points.size() == 1:
                _draft.points.append(_draft.points[0].duplicate())
            _commit(_replace(_draft), -1)
            return
        if _tool in ["text", "sticky", "check", "bullet"]:
            _open_editor(_draft, _tool == "bullet")
            return
        _tool = "select"
    _commit(_replace(_draft), _selected if _selected >= 0 else _items.size())

func _build_text_editor() -> void:
    _panel = Paint.sheet(self, Paint.PAPER, 20, 10, 10, 6)
    var col := Paint.col(_panel, 8)
    _entry = Paint.text_box(col, "Write a label…", 115)
    _entry.text_changed.connect(_count_text)
    var row := Paint.row(col, 6)
    _counter = Paint.txt(row, "", 14, Paint.SOFT)
    Paint.stretch(_counter)
    Paint.button(row, "Cancel", _dismiss, Paint.FOG, Paint.INK, "", 34, 14, 12, 16)
    Paint.button(row, "Done", _finish_edit, Paint.PINE, Paint.WHITE, "check", 34, 14, 12, 16)
    _panel.hide()

func _place_editor() -> void:
    _panel.size = Vector2(minf(size.x, 400), 0)
    var center := _stage.position + _surface.position + Data.box(_draft).get_center() * _zoom()
    _panel.position = (center - _panel.size / 2).clamp(Vector2.ZERO, (size - _panel.size).max(Vector2.ZERO))

func _edit_selected() -> void:
    if _selected >= 0 and _items[_selected].type != "pen":
        var current: Dictionary = _items[_selected]
        _open_editor(current.duplicate(), current.get("text", "").begins_with("• "))

func _open_editor(item: Dictionary, bullets: bool) -> void:
    _tool = "select"
    _mode = "edit"
    _draft = item
    _bullets = bullets
    _text_budget = Data.MAX_TEXT
    for i in _items.size():
        if i != _selected:
            _text_budget -= _items[i].get("text", "").length()
    _text_budget = mini(_text_budget, Data.MAX_LABEL)
    _entry.placeholder_text = "One idea per line…" if bullets else "Write a label…"
    _entry.text = item.get("text", "")
    if bullets:
        _entry.text = _entry.text.trim_prefix("• ").replace("\n• ", "\n")
    _entry.clear_undo_history()
    _count_text()
    _panel.show()
    _place_editor()
    _entry.grab_focus()
    _entry.select_all()
    _hint.text = "Press Ctrl Enter to apply or Esc to cancel."

func _words() -> String:
    var words := _entry.text
    if _bullets and not words.strip_edges().is_empty():
        words = "• " + words.replace("\n", "\n• ")
    return words

func _count_text() -> void:
    var count := _words().length()
    _counter.text = "%d / %d" % [count, _text_budget]
    _counter.add_theme_color_override("font_color", Paint.CORAL if count > _text_budget else Paint.SOFT)

func _edit_result() -> Array:
    var words := _words()
    if _selected < 0 and words.strip_edges().is_empty() and _draft.type == "text":
        return _items
    var item := _draft.duplicate()
    item.text = words
    return _replace(item)

func _finish_edit() -> void:
    if _words().length() > _text_budget:
        _hint.text = "Shorten this label to %d characters." % _text_budget
        _entry.grab_focus()
        return
    _commit(_edit_result(), _selected if _selected >= 0 else _items.size())
    _surface.grab_focus()

func _dismiss() -> void:
    _cancel()
    _refresh()
    _surface.grab_focus()

func _input(event: InputEvent) -> void:
    if not is_visible_in_tree() or not is_node_ready():
        return
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        if _mode == "edit" and not _panel.get_global_rect().has_point(event.position):
            _finish_edit()
            if _mode == "edit":
                get_viewport().set_input_as_handled()
        return
    if not event is InputEventKey or not event.pressed or event.echo:
        return
    var focus := get_viewport().gui_get_focus_owner()
    if not focus or not is_ancestor_of(focus):
        return
    var command: bool = event.is_command_or_control_pressed()
    var enter: bool = event.keycode in [KEY_ENTER, KEY_KP_ENTER]
    if event.keycode == KEY_ESCAPE:
        if not _mode.is_empty():
            _dismiss()
        elif _selected >= 0 or _tool != "select":
            _choose("select")
        else:
            return
    elif _mode == "edit" and enter and command:
        _finish_edit()
    elif not _mode.is_empty():
        return
    elif command and event.keycode in [KEY_Z, KEY_Y]:
        _history(event.keycode == KEY_Y or event.shift_pressed)
    elif command and event.keycode == KEY_D:
        _duplicate()
    elif event.keycode in [KEY_DELETE, KEY_BACKSPACE]:
        _remove()
    elif enter and focus == _surface:
        _edit_selected()
    else:
        return
    get_viewport().set_input_as_handled()
