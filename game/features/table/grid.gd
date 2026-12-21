extends Control
## Draw only visible cells. Column letters, row numbers and an optional
## heading record stay pinned while scrolling in either direction.
const U = preload("res://ui/paint.gd")
const Sheet = preload("res://features/table/sheet.gd")
# One set of measurements drives the viewport, hit testing and drawing.
var BAR: float
var NUM: float
var TOP: float
var ROW: float
var _inset: int
var _body: int
var _axis: int
const RULE := &"table.grid_rule"
const AXIS := &"table.axis_surface"
const STRIPE := &"table.row_stripe"
const HEADER := &"table.frozen_cell"
const ACTIVE := &"table.selected_cell"
const MATCH := &"table.matched_cell"
const RAIL := &"table.blank_rail"

signal selected
signal edit_requested
var sheet: Sheet
var before: Callable
var h := HScrollBar.new()
var v := VScrollBar.new()
var edge := PackedFloat32Array()
var frozen := 0
var page := 1
var drag := ""
var start := Vector2i.ZERO
var drag_pos := Vector2.ZERO
var next_scroll := 0.0
var divider := -1
var grab_width := 0.0
var grab_x := 0.0
var fitting := false

func _ready() -> void:
    U.watch_palette(self, _measure)
    _measure()


func _measure() -> void:
    BAR = maxf(U.px(U.TABLE_BAR), U.scroll_thickness())
    NUM = U.px(U.TABLE_AXIS)
    _body = U.px(U.BODY)
    _axis = U.px(U.SMALL)
    _inset = U.px(U.MD)
    TOP = maxf(U.px(U.TABLE_HEAD), U.font(U.HEAVY).get_height(_axis) + U.px(U.SM))
    ROW = maxf(U.px(U.TABLE_ROW), U.font(U.HEAVY).get_height(_body) + U.px(U.SM))
    fit()

func setup(source: Sheet, commit: Callable) -> void:
    sheet = source
    accessibility_name = source.filename
    before = commit
    focus_mode = Control.FOCUS_ALL
    clip_contents = true
    mouse_filter = Control.MOUSE_FILTER_STOP
    mouse_default_cursor_shape = Control.CURSOR_CROSS
    custom_minimum_size = Vector2(510, 245)
    U.stretch(self, true)
    for bar in [h, v]:
        add_child(bar)
        bar.step = 1.0
        bar.focus_mode = Control.FOCUS_NONE
        bar.value_changed.connect(_scrolled)
    resized.connect(fit)
    set_process(false)
    fit()

func _scrolled(_value: float) -> void:
    if not fitting:
        sheet.scroll = Vector2(h.value, v.value)
        queue_redraw()

func fit() -> void:
    if not sheet or size.x < 200 or size.y < 150:
        return
    fitting = true
    var available := size - Vector2(BAR, BAR)
    frozen = 1 if sheet.header else 0
    page = maxi(1, floori((available.y - TOP) / ROW) - frozen)
    var limits := sheet.bounds()
    edge.resize(limits.x + 1)
    edge[0] = 0.0
    var minimum := clampf(floorf((available.x - NUM - 135.0) / maxf(6, sheet.width)), 145, 217)
    for x in limits.x:
        if not sheet.sizes.has(x):
            sheet.sizes[x] = _best(x, false, minimum) if x < sheet.width else minimum
        edge[x + 1] = edge[x] + sheet.sizes[x]
    var rail := U.scroll_thickness()
    h.position = Vector2(NUM, size.y - rail)
    h.size = Vector2(available.x - NUM, rail)
    v.position = Vector2(size.x - rail, TOP)
    v.size = Vector2(rail, available.y - TOP)
    h.max_value = maxf(available.x - NUM, edge[-1])
    v.max_value = maxf(page, limits.y - frozen)
    h.page = available.x - NUM
    v.page = page
    h.value = sheet.scroll.x
    v.value = sheet.scroll.y
    sheet.scroll = Vector2(h.value, v.value)
    fitting = false
    queue_redraw()

func _best(x: int, all_rows: bool, minimum := 90.0) -> float:
    var width := minimum
    var end := mini(1000 if all_rows else 32, sheet.rows.size())
    var maximum := 660.0 if all_rows else 302.0
    for y in end:
        var text := sheet.value(x, y).left(70).replace("\n", "  ")
        if text:
            var font := U.font(U.HEAVY if sheet.header and y == 0 else U.REGULAR)
            width = maxf(width, 2 * _inset + U.px(U.SM) + font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _body).x)
            if width > maximum:
                return maximum
    return ceilf(width)

func _column_at(local_x: float) -> int:
    var at := local_x - NUM + h.value
    return clampi(edge.bsearch(at, false) - 1, 0, edge.size() - 2)

func _cell_at(p: Vector2) -> Vector2i:
    var row := maxi(0, floori((p.y - TOP) / ROW))
    if row >= frozen:
        row += int(v.value)
    return Vector2i(_column_at(p.x), row).min(sheet.bounds() - Vector2i.ONE)

func rect_of(cell: Vector2i) -> Rect2:
    var y := cell.y if cell.y < frozen else cell.y - int(v.value)
    return Rect2(NUM + edge[cell.x] - h.value, TOP + y * ROW, edge[cell.x + 1] - edge[cell.x], ROW)

func reveal() -> void:
    if edge.size() < sheet.bounds().x + 1:
        fit()
    if edge.is_empty():
        return
    var x := sheet.cursor.x
    var y := sheet.cursor.y
    if edge[x + 1] > h.value + h.page:
        h.value = edge[x + 1] - h.page
    if edge[x] < h.value:
        h.value = edge[x]
    if y >= frozen:
        if y < int(v.value) + frozen:
            v.value = y - frozen
        if y >= int(v.value) + frozen + page:
            v.value = y - frozen - page + 1
    queue_redraw()

func jump(cell: Vector2i, extend := false) -> void:
    sheet.select(cell, extend)
    if cell == Vector2i.ZERO and not extend:
        v.value = 0.0
    reveal()
    selected.emit()

func _near_edge(p: Vector2) -> int:
    if p.y >= TOP or p.x < NUM:
        return -1
    var x := _column_at(p.x - 5)
    return x if absf(p.x - NUM + h.value - edge[x + 1]) <= 5.0 else -1

func _get_tooltip(p: Vector2) -> String:
    if edge.is_empty() or drag or p.y > size.y - BAR or p.x > size.x - BAR:
        return ""
    if _near_edge(p) >= 0:
        return "Drag to resize · Double-click to fit"
    var cell := _cell_at(p)
    if p.y < TOP:
        return "Select all cells" if p.x < NUM else "Select column " + Sheet.letter(cell.x)
    if p.x < NUM:
        return "Select row " + str(cell.y + 1)
    var value := sheet.value(cell.x, cell.y)
    if value.is_empty():
        return ""
    var first_line := value.left(100)
    if value.length() <= 100 and not first_line.contains("\n") and not first_line.contains("\r") and not first_line.contains("\t"):
        var font := U.font(U.HEAVY if cell.y < frozen else U.REGULAR)
        if font.get_string_size(first_line, HORIZONTAL_ALIGNMENT_LEFT, -1, _body).x < rect_of(cell).size.x - 2 * _inset:
            return ""
    var lines := PackedStringArray()
    for line: String in value.left(290).replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        while line.length() > 54 and lines.size() < 5:
            lines.append(line.left(54))
            line = line.substr(54)
        if lines.size() >= 5:
            return "\n".join(lines) + "…"
        lines.append(line)
    return "\n".join(lines) + ("…" if value.length() > 290 else "")

func _select_drag(p: Vector2) -> void:
    var cell := _cell_at(p)
    var a := start
    match drag:
        "rows":
            a.x = 0
            cell.x = sheet.width - 1
        "columns":
            a.y = 0
            cell.y = sheet.rows.size() - 1
    if a == sheet.anchor and cell == sheet.cursor:
        return
    sheet.anchor = a
    sheet.cursor = cell
    selected.emit()
    queue_redraw()

func _process(dt: float) -> void:
    next_scroll -= dt
    if next_scroll > 0:
        return
    next_scroll = 0.065
    if drag != "rows":
        if drag_pos.x < NUM:
            h.value -= 43
        elif drag_pos.x > size.x - BAR:
            h.value += 43
    if drag != "columns":
        if drag_pos.y < TOP:
            v.value -= 1
        elif drag_pos.y > size.y - BAR:
            v.value += 1
    _select_drag(drag_pos)

func _gui_input(event: InputEvent) -> void:
    if edge.is_empty():
        return
    if event is InputEventPanGesture:
        h.value += event.delta.x * 65
        v.value += event.delta.y * 2
        accept_event()
    elif event is InputEventMouseMotion:
        if drag == "resize":
            sheet.sizes[divider] = clampf(grab_width + event.position.x - grab_x, 80, 730)
            fit()
        elif not drag.is_empty():
            drag_pos = event.position
            _select_drag(drag_pos)
        elif _near_edge(event.position) >= 0:
            mouse_default_cursor_shape = Control.CURSOR_HSIZE
        elif event.position.y < TOP or event.position.x < NUM:
            mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
        else:
            mouse_default_cursor_shape = Control.CURSOR_CROSS
    elif event is InputEventMouseButton:
        if event.button_index != MOUSE_BUTTON_LEFT:
            if event.pressed:
                var amount: float = event.factor if event.factor > 0 else 1.0
                if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_LEFT]:
                    amount = -amount
                if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
                    if event.shift_pressed:
                        h.value += amount * 132.0
                    else:
                        v.value += amount * 3.0
                elif event.button_index in [MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
                    h.value += amount * 132.0
            accept_event()
            return
        if not event.pressed:
            drag = ""
            set_process(false)
            return
        if before.is_valid() and not before.call():
            return
        grab_focus()
        var p: Vector2 = event.position
        var hit := _near_edge(p)
        if hit >= 0:
            if event.double_click:
                sheet.sizes[hit] = _best(hit, true)
                fit()
            else:
                drag = "resize"
                divider = hit
                grab_width = sheet.sizes[hit]
                grab_x = p.x
        elif p.x < NUM and p.y < TOP:
            sheet.all()
            selected.emit()
            queue_redraw()
        else:
            start = sheet.anchor if event.shift_pressed else _cell_at(p)
            drag = "rows" if p.x < NUM else ("columns" if p.y < TOP else "cells")
            drag_pos = p
            _select_drag(p)
            if event.double_click and drag == "cells":
                drag = ""
                edit_requested.emit()
            else:
                next_scroll = 0.16
                set_process(true)
        accept_event()

func _text(rect: Rect2, text: String, weight: StringName, px: int, paint: Variant, align: int) -> void:
    var font := U.font(weight)
    var baseline := rect.position + Vector2(0, roundf((rect.size.y - font.get_height(px)) * 0.5 + font.get_ascent(px)))
    draw_string(font, baseline, text, align, rect.size.x, px, U.foreground(paint))

func _cell(at: Vector2i, a: Vector2i, b: Vector2i) -> void:
    var rect := rect_of(at)
    var selected_cell := at.x >= a.x and at.x <= b.x and at.y >= a.y and at.y <= b.y
    var heading := at.y < frozen and at.x < sheet.width
    var field := sheet.draft if at == sheet.cursor and sheet.drafting else sheet.value(at.x, at.y)
    var found := not sheet.query.is_empty() and field.containsn(sheet.query)
    var actual := at.y < sheet.rows.size() and at.x < sheet.width
    var bg := U.WHITE if at.y % 2 == 0 else STRIPE
    if not actual:
        bg = RAIL
    if heading:
        bg = HEADER
    if selected_cell:
        bg = ACTIVE
    if found:
        bg = MATCH
    draw_rect(rect, U.color(bg))
    if field:
        var text := field.left(190).replace("\r\n", "\n").replace("\r", "\n").replace("\n", "  ↵  ").replace("\t", "   ")
        var numeric := not heading and text.is_valid_float()
        var content := rect.grow_individual(-_inset, 0, -_inset, 0)
        _text(content, text, U.HEAVY if heading else U.REGULAR, _body, U.DARK if heading else U.INK,
            HORIZONTAL_ALIGNMENT_RIGHT if numeric else HORIZONTAL_ALIGNMENT_LEFT)

func _draw() -> void:
    if not sheet or edge.size() != sheet.bounds().x + 1:
        return
    draw_rect(Rect2(Vector2.ZERO, size), U.color(RAIL))
    var a := sheet.first()
    var b := sheet.last()
    var start_col := _column_at(NUM)
    var end_col := _column_at(size.x) + 1
    var visible_rows: Array[int] = []
    if frozen:
        visible_rows.append(0)
    var first_row := int(v.value) + frozen
    for y in range(first_row, mini(first_row + page + 1, sheet.bounds().y)):
        visible_rows.append(y)
    for y in visible_rows:
        for x in range(start_col, end_col):
            _cell(Vector2i(x, y), a, b)
    # Draw shared rules after all fills so the next cell never covers
    # half a line at fractional DPI or on the smallest supported window.
    for x in range(start_col, end_col):
        var line_x := NUM + edge[x + 1] - h.value
        draw_line(Vector2(line_x, TOP), Vector2(line_x, size.y), U.color(RULE), U.px(U.RULE))
    for y in visible_rows:
        var line_y := rect_of(Vector2i(0, y)).end.y
        draw_line(Vector2(NUM, line_y), Vector2(size.x, line_y),
            U.color(&"table.frozen_rule" if y < frozen else RULE), U.px(U.FOCUS if y < frozen else U.RULE))
    if sheet.cursor.y in visible_rows:
        var selected_rect := rect_of(sheet.cursor)
        var stroke := U.px(U.SELECT)
        draw_rect(selected_rect.grow(-stroke * .5), U.color(U.PINE), false, stroke)
        draw_circle(selected_rect.end - Vector2(3, 3), 4, U.color(U.PINE), true, -1, true)
    draw_rect(Rect2(0, 0, size.x, TOP), U.color(AXIS))
    draw_rect(Rect2(0, 0, NUM, size.y), U.color(AXIS))
    for x in range(start_col, end_col):
        var rect := Rect2(NUM + edge[x] - h.value, 0, edge[x + 1] - edge[x], TOP)
        var marked := x >= a.x and x <= b.x
        draw_rect(rect, U.color(U.PINE if marked else AXIS))
        var code := Sheet.letter(x)
        if x == sheet.sort_col:
            code += "  ↑" if sheet.ascending else "  ↓"
        _text(rect, code, U.HEAVY, _axis, U.WHITE if marked else U.DARK, HORIZONTAL_ALIGNMENT_CENTER)
        draw_line(rect.end, rect.position + Vector2(rect.size.x, 0), U.color(&"table.axis_rule"))
    for y in visible_rows:
        var rect := Rect2(0, rect_of(Vector2i(0, y)).position.y, NUM, ROW)
        var marked := y >= a.y and y <= b.y
        draw_rect(rect, U.color(U.PINE if marked else AXIS))
        _text(rect, str(y + 1), U.HEAVY, _axis, U.WHITE if marked else U.DARK, HORIZONTAL_ALIGNMENT_CENTER)
        draw_line(rect.end, rect.position + Vector2(0, ROW), U.color(&"table.axis_rule"))
    draw_rect(Rect2(0, 0, NUM, TOP), U.color(&"table.corner_surface"))
    draw_colored_polygon(PackedVector2Array([Vector2(NUM*.4, TOP*.65), Vector2(NUM*.6, TOP*.3), Vector2(NUM*.6, TOP*.65)]), U.color(&"table.corner_mark"))
    draw_rect(Rect2(size.x - BAR, 0, BAR, size.y), U.color(RAIL))
    draw_rect(Rect2(0, size.y - BAR, size.x, BAR), U.color(RAIL))
