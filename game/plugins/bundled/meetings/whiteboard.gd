extends Control
## A board is an ordered list of elements. History shares untouched elements.
## A drag or text edit replaces one copy only when the gesture is complete.
const Paint = preload("res://ui/paint.gd")
const Canvas = preload("res://plugins/bundled/meetings/whiteboard_canvas.gd")
const Data = preload("res://plugins/bundled/meetings/whiteboard_data.gd")
const TOOLS := {
    "select": ["Select", "pointer", "Drag to move. Double-click to edit. Right-click for layers."],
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
# Fill swatches are written into the artwork and use the same mix in all modes.
const FILL_STOCK := Color("fffffa")
signal task_changed(index: int, element: Dictionary)
var infinite := false
var _panning := false
var _pan_button: MouseButton
var _infinity: Button
var _navigation_bar: HBoxContainer
var _percent: Button
var _hand: Button
var _progress: Label
var _menu: PanelContainer
var _layers: Array[Button] = []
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
var _checks: Array[int] = []
var _tools := {}
var _swatches := {}
var _actions := {}
var _font_label: Label
var _fill: Button

static func validate(items: Variant) -> String:
    return Data.validate(items)

func setup(items: Array, expanded := false) -> void:
    infinite = expanded
    _panning = false
    var error := Data.validate(items, infinite)
    _items = items.duplicate(true) if error.is_empty() else []
    _undo.clear()
    _redo.clear()
    _tool = "select"
    _mode = ""
    _selected = -1
    _draft = {}
    if is_node_ready():
        _panel.hide()
        _menu.hide()
        _canvas.setup(_items, infinite)
        _fit()
        _refresh(error)

func elements() -> Array:
    if _mode == "edit":
        var pending := _edit_result()
        if Data.validate(pending, infinite).is_empty():
            return pending.duplicate(true)
    return _items.duplicate(true)

func _init() -> void:
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    size_flags_horizontal = SIZE_EXPAND_FILL
    size_flags_vertical = SIZE_EXPAND_FILL

func _ready() -> void:
    var column := Paint.col(self, Paint.SM)
    Paint.fill(column)
    _toolbar(column)
    _stage = Paint.gap(column)
    _stage.resized.connect(_fit)
    _canvas = Canvas.new()
    _canvas.editor = true
    _canvas.setup(_items, infinite)
    _stage.add_child(_canvas)
    _surface = Control.new()
    _surface.name = "BoardSurface"
    _surface.clip_contents = true
    _surface.focus_mode = FOCUS_CLICK
    _surface.gui_input.connect(_board_input)
    _surface.draw.connect(_draw_selection)
    _stage.add_child(_surface)
    Paint.watch_draw(_surface)
    _navigation(column)
    _context_menu()
    _build_text_editor()
    _fit()
    _refresh()

func _navigation(column: Control) -> void:
    var row := Paint.row(column, Paint.SM, BoxContainer.ALIGNMENT_CENTER)
    _infinity = Paint.button(row, L10n.text("Infinite canvas"), _expand, Paint.FOG, Paint.INK, "", Paint.COMPACT)
    _infinity.name = "InfiniteCanvas"
    _infinity.tooltip_text = L10n.text("Draw beyond the page. Pan with the middle mouse button or Space and drag.")
    _hint = Paint.txt(row, "", Paint.CAPTION, Paint.SOFT, Paint.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
    Paint.trim(_hint)
    Paint.stretch(_hint)
    _progress = Paint.txt(row, "", Paint.SMALL, Paint.PINE)
    _navigation_bar = Paint.row(row, Paint.XS)
    _hand = Paint.button(_navigation_bar, L10n.text("Pan"), _toggle_pan, Paint.FOG, Paint.INK, "move", Paint.COMPACT)
    _hand.name = "PanCanvas"
    Paint.round_btn(_navigation_bar,"minus",L10n.text("Zoom out"),_scale.bind(.8),Paint.DENSE,Paint.FOG,Paint.INK)
    _percent = Paint.button(_navigation_bar,"100%",_reset_zoom,Paint.CLEAR,Paint.INK,"",Paint.COMPACT,Paint.XS)
    _percent.tooltip_text = L10n.text("Reset zoom")
    _percent.custom_minimum_size.x = 58
    Paint.round_btn(_navigation_bar,"plus",L10n.text("Zoom in"),_scale.bind(1.25),Paint.DENSE,Paint.FOG,Paint.INK)
    Paint.button(_navigation_bar, L10n.text("Fit all"), _fit_all, Paint.FOG, Paint.INK, "", Paint.COMPACT).name = "FitAll"

func _expand() -> void:
    if infinite and not Data.validate(_items).is_empty():
        _hint.text = L10n.text("Move everything inside the original page before switching back.")
        return
    infinite = not infinite
    _canvas.infinite = infinite
    _panning = false
    _canvas.center_point = Data.EXTENT * .5
    _canvas.magnification = 1.
    _fit()
    _refresh()

func _toggle_pan() -> void:
    var enable := not _panning
    _choose("select")
    _panning = enable
    _refresh()

func _fit_all() -> void:
    _canvas.fit_content()
    _refresh()

func _reset_zoom() -> void:
    _scale(1. / _canvas.magnification)

func _scale(factor: float, anchor := Vector2.INF) -> void:
    if not infinite or _mode: return
    if not anchor.is_finite(): anchor = _surface.size * .5
    var under := (anchor - _canvas.origin()) / _zoom()
    _canvas.magnification = clampf(_canvas.magnification * factor, .00025, 5.)
    _canvas.center_point = under - (anchor - _surface.size * .5) / _zoom()
    _refresh()

func _context_menu() -> void:
    _menu = Paint.sheet(self, Paint.WHITE, Paint.R_CONTROL, Paint.SNUG, Paint.SNUG)
    _menu.name = "BoardLayers"
    var list := Paint.col(_menu, Paint.XXS)
    for label in ["Bring to front", "Bring forward", "Send backward", "Send to back"]:
        var button := Paint.button(list, label, _reorder.bind(_layers.size()), Paint.CLEAR, Paint.INK, "", Paint.COMPACT)
        button.name = label.replace(" ","")
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.custom_minimum_size.x = 184
        _layers.append(button)
    list.add_child(HSeparator.new())
    Paint.button(list,L10n.text("Duplicate"),func(): _menu.hide(); _duplicate(),Paint.CLEAR,Paint.INK,"copy", Paint.COMPACT)
    Paint.button(list,L10n.text("Delete"),func(): _menu.hide(); _remove(),Paint.CLEAR,Paint.CORAL,"trash", Paint.COMPACT)
    _menu.hide()

func _show_layers(pos: Vector2, pointer: Vector2) -> void:
    _choose("select")
    _selected = _hit(pos)
    _refresh()
    if _selected < 0: return
    for i in _layers.size():
        var disabled := _selected == (_items.size()-1 if i < 2 else 0)
        _layers[i].disabled = disabled
        _layers[i].modulate.a = .35 if disabled else 1.
    _menu.show()
    _menu.reset_size()
    var at := _stage.position + _surface.position + pointer + Vector2(5,5)
    _menu.position = at.clamp(Vector2.ZERO, (size - _menu.size).max(Vector2.ZERO))

func _reorder(action: int) -> void:
    _menu.hide()
    if _selected < 0: return
    var next := _items.duplicate()
    var element: Dictionary = next.pop_at(_selected)
    var to := clampi([next.size(), _selected+1, _selected-1, 0][action], 0, next.size())
    next.insert(to, element)
    _commit(next, to)
    _surface.grab_focus()

func _toolbar(column: VBoxContainer) -> void:
    var bar := HFlowContainer.new()
    bar.alignment = FlowContainer.ALIGNMENT_CENTER
    Paint.separation(bar, Paint.GAP, &"h_separation")
    Paint.separation(bar, Paint.XS, &"v_separation")
    column.add_child(bar)
    var row := _group(bar)
    for key in TOOLS:
        if key == "rect":
            row = _group(bar)
        var info: Array = TOOLS[key]
        var symbol: String = info[1]
        var custom := symbol.begins_with("M")
        var button := Paint.button(row, "", _choose.bind(key), Paint.CLEAR, Paint.INK, "" if custom else symbol, Paint.TOOL, 0)
        if custom: Paint.bind_appearance(button, ^"icon", _path_icon.bind(symbol))
        Paint.min_width(button, Paint.TOOL)
        Paint.icon_width(button, Paint.ICON_MD)
        button.tooltip_text = info[0]
        button.accessibility_name = info[0]
        button.accessibility_description = info[2]
        button.name = key
        _tools[key] = button
    row = _group(bar)
    _fill = Paint.button(row, L10n.text("Ink"), func(): _sync_palette(), Paint.SEA, Paint.PINE, "", Paint.DENSE, Paint.SNUG)
    _fill.toggle_mode = true
    Paint.min_width(_fill, Paint.ACTION)
    _fill.tooltip_text = L10n.text("Switch between ink and fill. Pick the same fill again to clear it.")
    for code in COLORS:
        var swatch := Paint.button(row, "", _recolor.bind(code), Paint.CLEAR, Paint.INK, "", Paint.DENSE, 0)
        Paint.min_width(swatch, Paint.DENSE)
        swatch.tooltip_text = COLORS[code]
        swatch.accessibility_name = COLORS[code]
        swatch.draw.connect(_draw_swatch.bind(swatch, code))
        Paint.watch_draw(swatch)
        _swatches[code] = swatch
    row = _group(bar)
    _action(row, "minus", L10n.text("Smaller text"), _resize_font.bind(-2))
    _font_label = Paint.txt(row, "", Paint.SMALL, Paint.INK, Paint.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
    Paint.min_width(_font_label, Paint.DENSE)
    _action(row, "plus", L10n.text("Larger text"), _resize_font.bind(2))
    row = _group(bar)
    _action(row, "undo", L10n.text("Undo  ·  Ctrl Z"), _history.bind(false))
    _action(row, "redo", L10n.text("Redo  ·  Ctrl Y"), _history.bind(true))
    _action(row, "edit", L10n.text("Edit label  ·  Enter"), _edit_selected)
    _action(row, "copy", L10n.text("Duplicate  ·  Ctrl D"), _duplicate)
    _action(row, "trash", L10n.text("Delete  ·  Del"), _remove)

func _group(parent: Control) -> HBoxContainer:
    return Paint.row(Paint.sheet(parent, Paint.WHITE, Paint.R_CONTROL, Paint.XS, Paint.XS), Paint.HAIR, BoxContainer.ALIGNMENT_CENTER)

func _path_icon(key: String) -> Texture2D:
    var img := Image.new()
    var color := Paint.svg_color(Paint.INK)
    img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="72" height="72"><path d="%s" stroke="%s" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round" fill="none"/></svg>' % [key,color])
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func _action(row: HBoxContainer, key: String, hint: String, callback: Callable) -> void:
    var button := Paint.round_btn(row, key, hint, callback, Paint.COMPACT, Paint.CLEAR, Paint.INK)
    button.name = key
    _actions[key] = button

func _swatch_color(code: String) -> String:
    if not _fill.button_pressed:
        return code
    return "#" + FILL_STOCK.lerp(Color(code), 0.24).to_html(false)

func _draw_swatch(button: Button, code: String) -> void:
    var center := button.size / 2
    var color := Color(_swatch_color(code))
    button.draw_circle(center, 11, color, true, -1, true)
    if _current_color().to_lower() == _swatch_color(code):
        button.draw_circle(center, 14, Color(code), false, 2, true)
        button.draw_circle(center, 3, Color(code) if _fill.button_pressed else Paint.color(&"whiteboard.swatch_dot"), true, -1, true)

func _current_color() -> String:
    if _selected < 0:
        return _paper if _fill.button_pressed else _ink
    if _fill.button_pressed:
        return _items[_selected].get("fill", "")
    return _items[_selected].get("color", Data.DEFAULT_COLOR)

func _sync_palette() -> void:
    _fill.text = L10n.text("Fill") if _fill.button_pressed else L10n.text("Ink")
    for button in _swatches.values():
        button.queue_redraw()

func _refresh(message := "") -> void:
    _canvas.items = _items
    _canvas.queue_redraw()
    _surface.queue_redraw()
    _surface.mouse_default_cursor_shape = CURSOR_ARROW if _tool == "select" else CURSOR_CROSS
    for key in _tools:
        _tools[key].add_theme_stylebox_override("normal", Paint.plate(Paint.SUN if key == _tool else Paint.CLEAR, Paint.R_SMALL))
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
    _infinity.text = L10n.text("∞  Infinite canvas") if not infinite else L10n.text("∞  Infinite canvas  ✓")
    _infinity.add_theme_stylebox_override("normal",Paint.plate(Paint.MINT if infinite else Paint.FOG,Paint.R_SMALL,Paint.MD))
    _navigation_bar.visible = infinite
    _hand.add_theme_stylebox_override("normal",Paint.plate(Paint.SUN if _panning else Paint.FOG,Paint.R_SMALL,Paint.GAP))
    _percent.text = ("%.2f%%" if _canvas.magnification < .01 else "%.0f%%") % (_canvas.magnification * 100.)
    var done := 0
    _checks.clear()
    for i in _items.size():
        var task: Dictionary = _items[i]
        if task.type == "check":
            _checks.append(i)
            if task.get("checked",false): done += 1
    _progress.visible = not _checks.is_empty()
    _progress.text = L10n.text("%d / %d done") % [done, _checks.size()]
    _hint.text = TOOLS[_tool][2]
    if infinite and _tool == "select": _hint.text = L10n.text("Scroll to zoom  ·  Space + drag to pan  ·  Right-click for layers")
    if _panning:
        _surface.mouse_default_cursor_shape = CURSOR_MOVE
        _hint.text = L10n.text("Drag to pan. Choose Select to edit.")
    if has_item:
        _hint.text = L10n.text("Drag a handle to resize. Right-click for layers.") if can_write else L10n.text("Drag to move your stroke or press Delete to remove it.")
    if has_item and _items[_selected].type == "check": _hint.text = L10n.text("Click the box to tick it. Press Enter to edit the task.")
    if not message.is_empty():
        _hint.text = message

func _fit() -> void:
    var scale_xy := _stage.size / Data.EXTENT
    _canvas.size = _stage.size if infinite else Data.EXTENT * minf(scale_xy.x, scale_xy.y)
    _canvas.position = (_stage.size - _canvas.size) / 2
    _surface.position = _canvas.position
    _surface.size = _canvas.size
    _surface.queue_redraw()
    if _mode == "edit":
        _place_editor()

func _zoom() -> float:
    return maxf(_canvas.zoom(), .00001)

func _choose(key: String) -> void:
    _cancel()
    _panning = false
    _menu.hide()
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
    var error := Data.validate(next, infinite)
    if error.is_empty() and _items != next:
        _undo.append(_items)
        if _undo.size() > HISTORY:
            _undo.pop_front()
        _redo.clear()
        _set_items(next)
        _selected = selection
    _cancel()
    _refresh(error)

func _set_items(next: Array) -> void:
    var previous := _items
    _items = next
    if next.size() != previous.size(): return
    for i in next.size():
        if next[i].type != "check" or previous[i].type != "check": continue
        if next[i].get("checked",false) == previous[i].get("checked",false): continue
        if next[i].merged({"checked":false},true) == previous[i].merged({"checked":false},true):
            task_changed.emit(i,next[i])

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
    _set_items(source.pop_back())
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
    if not infinite and bounds.end.x + offset.x > Data.EXTENT.x:
        offset.x *= -1
    if not infinite and bounds.end.y + offset.y > Data.EXTENT.y:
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
    var offset := _canvas.origin()
    _surface.draw_rect(Rect2(Vector2.ZERO, _surface.size), Paint.color(&"whiteboard.canvas_border"), false, 1)
    if _mode == "create" and not _draft.is_empty():
        if _draft.type in ["text", "check"]:
            var preview := Data.box(_draft)
            _surface.draw_rect(Rect2(offset + preview.position * zoom, preview.size * zoom), Paint.color(&"whiteboard.selection_border"), false, 2)
        return
    if _selected < 0:
        return
    var item: Dictionary = _canvas.items[_selected]
    var rect := Data.box(item)
    if item.type not in ["arrow", "line"]:
        _surface.draw_rect(Rect2(offset + rect.position * zoom, rect.size * zoom).grow(4), Paint.color(&"whiteboard.selection_border"), false, 2)
    if item.type != "pen":
        for corner in [rect.position, rect.end]:
            _surface.draw_circle(offset + corner * zoom, 7, Paint.color(&"whiteboard.handle_outer"), true, -1, true)
            _surface.draw_circle(offset + corner * zoom, 4, Paint.color(&"whiteboard.handle_inner"), true, -1, true)

func _hit(pos: Vector2) -> int:
    var tolerance := minf(12., 8 / _zoom())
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
    if not infinite: delta = delta.clamp(-bounds.position, Data.EXTENT - bounds.end)
    if delta == Vector2.ZERO:
        return item
    var moved := item.duplicate()
    if item.type == "pen":
        moved.points = []
        for pair in item.points:
            var p := Data.point(pair) + delta
            if not infinite: p = p.clamp(Vector2.ZERO, Data.EXTENT)
            moved.points.append([p.x, p.y])
        for key in ["x", "y", "w", "h"]:
            moved.erase(key)
    else:
        moved.x = item.x + delta.x
        moved.y = item.y + delta.y
    return moved

func _board_input(event: InputEvent) -> void:
    if _mode == "edit": return
    if event is InputEventMagnifyGesture and infinite:
        _scale(event.factor, event.position)
        _surface.accept_event()
        return
    if event is InputEventPanGesture and infinite and not _mode:
        _canvas.center_point += event.delta * 28. / _zoom()
        _refresh()
        _surface.accept_event()
        return
    if not event is InputEventMouse: return
    var pos: Vector2 = ((event.position - _canvas.origin()) / _zoom()).round()
    if not infinite: pos = pos.clamp(Vector2.ZERO, Data.EXTENT)
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
            _show_layers(pos, event.position)
            _surface.accept_event()
        elif infinite and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            if event.pressed:
                _scale(1.18 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1. / 1.18, event.position)
            _surface.accept_event()
        elif _mode == "pan":
            if not event.pressed and event.button_index == _pan_button:
                _mode = ""
                _refresh()
        elif infinite and event.pressed and not _mode and (event.button_index == MOUSE_BUTTON_MIDDLE or
                (event.button_index == MOUSE_BUTTON_LEFT and (_panning or Input.is_key_pressed(KEY_SPACE)))):
            _mode = "pan"
            _pan_button = event.button_index
            _start = event.position
            _surface.mouse_default_cursor_shape = CURSOR_DRAG
        elif event.button_index == MOUSE_BUTTON_LEFT:
            if event.pressed:
                _start = pos
                _begin(pos, event.double_click)
            elif not _mode.is_empty():
                _drag(pos, event.shift_pressed)
                _release()
    elif event is InputEventMouseMotion:
        if _mode == "pan":
            _canvas.center_point -= (event.position - _start) / _zoom()
            _start = event.position
            _canvas.queue_redraw()
            _surface.queue_redraw()
        elif _mode:
            _drag(pos, event.shift_pressed)
        elif _tool == "select" and not _panning:
            # Avoid testing every pen segment for each mouse motion.
            _surface.mouse_default_cursor_shape = CURSOR_ARROW
            for i in _checks:
                if Data.checkbox(Data.box(_items[i])).grow(4).has_point(pos) and _hit(pos) == i:
                    _surface.mouse_default_cursor_shape = CURSOR_POINTING_HAND
                    break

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
        _refresh(L10n.text("The board is full. Delete an element to make space."))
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
            _refresh(L10n.text("Delete a pen stroke to make space."))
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
            _hint.text = L10n.text("Stroke limit reached. Release to start a new stroke.")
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
        return Rect2(_start if infinite else _start.min(Data.EXTENT - dims), dims)
    if snap:
        if segment:
            delta = Vector2.from_angle(snappedf(delta.angle(), PI / 4)) * delta.length()
        elif _draft.type in ["rect", "ellipse", "diamond"]:
            var direction := Vector2(-1 if delta.x < 0 else 1, -1 if delta.y < 0 else 1)
            var room_x := _start.x if direction.x < 0 else Data.EXTENT.x - _start.x
            var room_y := _start.y if direction.y < 0 else Data.EXTENT.y - _start.y
            var side := maxf(absf(delta.x), absf(delta.y))
            delta = direction * (side if infinite else minf(side, minf(room_x, room_y)))
        pos = (_start + delta).round()
        if not infinite: pos = pos.clamp(Vector2.ZERO, Data.EXTENT)
    if segment:
        return Rect2(pos, _start - pos) if _mode == "first" else Rect2(_start, pos - _start)
    var bounds := Rect2(_start, pos - _start).abs()
    var minimum := Vector2(84, 40) if _draft.type in ["text", "sticky", "check"] else Vector2(26, 26)
    bounds.size = bounds.size.max(minimum)
    if not infinite: bounds.position = bounds.position.min(Data.EXTENT - bounds.size)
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
    _panel = Paint.sheet(self, Paint.PAPER, Paint.R_CARD, Paint.GAP, Paint.GAP)
    var col := Paint.col(_panel, Paint.SM)
    _entry = Paint.text_box(col, L10n.text("Write a label…"), Paint.EDIT_SHORT)
    _entry.text_changed.connect(_count_text)
    var row := Paint.row(col, Paint.SNUG)
    _counter = Paint.txt(row, "", Paint.CAPTION, Paint.SOFT)
    Paint.stretch(_counter)
    Paint.button(row, L10n.text("Cancel"), _dismiss, Paint.FOG, Paint.INK, "", Paint.DENSE, Paint.MD, Paint.R_SMALL, Paint.SMALL)
    Paint.button(row, L10n.text("Done"), _finish_edit, Paint.PINE, Paint.WHITE, "check", Paint.DENSE, Paint.MD, Paint.R_SMALL, Paint.SMALL)
    _panel.hide()

func _place_editor() -> void:
    _panel.size = Vector2(minf(size.x, 400), 0)
    var center := _stage.position + _surface.position + _canvas.origin() + Data.box(_draft).get_center() * _zoom()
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
    _entry.placeholder_text = L10n.text("One idea per line…") if bullets else L10n.text("Write a label…")
    _entry.text = item.get("text", "")
    if bullets:
        _entry.text = _entry.text.trim_prefix("• ").replace("\n• ", "\n")
    _entry.clear_undo_history()
    _count_text()
    _panel.show()
    _place_editor()
    _entry.grab_focus()
    _entry.select_all()
    _hint.text = L10n.text("Press Ctrl Enter to apply or Esc to cancel.")

func _words() -> String:
    var words := _entry.text
    if _bullets and not words.strip_edges().is_empty():
        words = "• " + words.replace("\n", "\n• ")
    return words

func _count_text() -> void:
    var count := _words().length()
    _counter.text = "%d / %d" % [count, _text_budget]
    Paint.font_color(_counter, Paint.CORAL if count > _text_budget else Paint.SOFT)

func _edit_result() -> Array:
    var words := _words()
    if _selected < 0 and words.strip_edges().is_empty() and _draft.type == "text":
        return _items
    var item := _draft.duplicate()
    item.text = words
    return _replace(item)

func _finish_edit() -> void:
    if _words().length() > _text_budget:
        _hint.text = L10n.text("Shorten this label to %d characters.") % _text_budget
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
    if _menu.visible:
        if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
            _menu.hide()
            get_viewport().set_input_as_handled()
            return
        if event is InputEventMouseButton and event.pressed:
            if _menu.get_global_rect().has_point(event.position): return
            _menu.hide()
            if event.button_index == MOUSE_BUTTON_LEFT:
                get_viewport().set_input_as_handled()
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
    elif command and event.keycode in [KEY_BRACKETLEFT,KEY_BRACKETRIGHT] and _selected >= 0:
        var up: bool = event.keycode == KEY_BRACKETRIGHT
        _reorder((0 if up else 3) if event.shift_pressed else (1 if up else 2))
    elif command and event.keycode == KEY_D:
        _duplicate()
    elif event.keycode in [KEY_DELETE, KEY_BACKSPACE]:
        _remove()
    elif enter and focus == _surface:
        _edit_selected()
    else:
        return
    get_viewport().set_input_as_handled()
