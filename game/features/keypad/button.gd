extends Button
## A desk switch is a single accessible button. All optional animation and
## drag visuals are drawn locally so the surrounding grid never jumps.
const U = preload("res://ui/paint.gd")
const Layout = preload("res://features/keypad/layout.gd")

signal swap_requested(source: int, dest: int)

var slot: int
var item: Dictionary
var editable := false
var chosen := false
var target := false
var warning := false
var touched := false
var travel := 0.0
var lit := 0.0
var flash := 0.0
var preview := false
var face: StyleBoxFlat
var base: StyleBoxFlat
var rim: StyleBoxFlat
var chip: StyleBoxFlat
var highlight: StyleBoxFlat
var label_size := U.px(U.LEAD)
var nameplate := ""

func _ready() -> void:
    U.watch_draw(self)
    custom_minimum_size = Vector2(188, 156)
    mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    focus_mode = Control.FOCUS_ALL
    for state in ["normal", "hover", "pressed", "disabled", "hover_pressed", "focus"]:
        add_theme_stylebox_override(state, StyleBoxEmpty.new())
    mouse_entered.connect(wake)
    mouse_exited.connect(wake)
    button_down.connect(wake)
    button_up.connect(wake)
    focus_entered.connect(wake)
    focus_exited.connect(wake)
    set_process(false)
    if preview:
        mouse_filter = Control.MOUSE_FILTER_IGNORE
        focus_mode = Control.FOCUS_NONE

func set_key(index: int, value: Dictionary, edit: bool, active: bool, changed: bool, issue: bool) -> void:
    slot = index
    item = value
    editable = edit
    chosen = active and edit
    touched = changed
    warning = issue
    target = false
    var dye: Variant = &"keypad.cap_unassigned" if item.action == "clear" else Layout.tint(item)
    base = U.plate(U.blend(dye, &"keypad.cap_base_shade", 0.33), U.R_DIALOG, 0, 0, 4, &"keypad.cap_base_border", U.FOCUS)
    face = U.plate(dye, U.R_DIALOG, 0, 0, 0, U.blend(dye, &"keypad.cap_edge_tint", 0.32), U.FOCUS)
    rim = U.plate(U.CLEAR, U.R_DIALOG, 0, 0, 0, &"keypad.cap_selection_border", U.RIM, false)
    chip = U.plate(&"keypad.cap_number_fill", U.R_SMALL)
    highlight = U.plate(U.CLEAR, U.R_GROUP, 0, 0, 0, U.CLEAR, 0, false)
    nameplate = item.label if item.action != "clear" else "Assign a key"
    if not nameplate.strip_edges():
        nameplate = Layout.default_label(item.action)
    accessibility_name = "%d. %s" % [index + 1, nameplate]
    var font := U.font(U.HEAVY)
    label_size = U.px(U.HEADING)
    while label_size > U.px(U.SMALL) and font.get_string_size(nameplate, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x > 163:
        label_size -= 1
    if font.get_string_size(nameplate, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x > 163:
        while nameplate and font.get_string_size(nameplate + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x > 163:
            nameplate = nameplate.left(nameplate.length() - 1)
        nameplate += "…"
    queue_redraw()

func pulse() -> void:
    flash = 0.093
    wake()

func wake() -> void:
    if not preview:
        set_process(true)

func _process(dt: float) -> void:
    flash = maxf(flash - dt, 0.0)
    var over := is_hovered()
    var depth := 1.0 if button_pressed or flash > 0 else 0.0
    var light := 1.0 if over else 0.0
    travel = move_toward(travel, depth, dt * (23.0 if depth else 11.0))
    lit = move_toward(lit, light, dt * 9.0)
    queue_redraw()
    if travel == depth and lit == light and not flash:
        set_process(false)

func _draw() -> void:
    if not item:
        return
    var ink := U.foreground(&"keypad.cap_ink")
    var height := size.y - 14
    var top := roundf(1.5 - lit * 1.5 + travel * 9.0)
    var box := Rect2(2, top, size.x - 4, height)
    if chosen or target or (has_focus() and not is_hovered()):
        rim.border_color = U.color(&"keypad.cap_selection_border" if chosen else &"keypad.cap_focus_border")
        draw_style_box(rim, Rect2(-4, -4, size.x + 8, size.y + 8))
    draw_style_box(base, Rect2(1, 11, size.x - 2, height + 2))
    draw_style_box(face, box)
    var glaze := U.color(&"keypad.cap_hover_glaze")
    glaze.a *= lit
    highlight.bg_color = glaze
    draw_style_box(highlight, box)
    # Double rounded edges, a pressed number and a clear etched glyph.
    draw_style_box(chip, Rect2(14, 12 + top, 29, 27))
    draw_string(U.font(U.HEAVY), Vector2(14, top + 32.0), str(slot + 1), HORIZONTAL_ALIGNMENT_CENTER, 29, U.px(U.BODY), ink)
    var stroke := 63 if item.action != "clear" else 45
    var mid := Vector2(size.x * 0.5, top + height * 0.416)
    draw_texture_rect(U.Ink.line(item.icon, ink), Rect2(mid - Vector2.ONE * stroke * 0.5, Vector2.ONE * stroke), false)
    draw_string(U.font(U.HEAVY), Vector2(9, top + height - 19), nameplate, HORIZONTAL_ALIGNMENT_CENTER, size.x - 18, label_size, ink)
    if warning or touched:
        var dot := Vector2(size.x - 25, top + 25.0)
        draw_circle(dot, 11, U.color(&"keypad.cap_badge_edge"), true, -1, true)
        draw_circle(dot, 7, U.color(U.CORAL if warning else U.TEAL), true, -1, true)
    if editable:
        var at := Vector2(size.x - 56 if warning or touched else size.x - 29, top + 19)
        for x in 2:
            for y in 3:
                draw_circle(at + Vector2(x * 6, y * 6), 1.9, U.color(&"keypad.cap_drag_grip"), true, -1, true)

func _get_drag_data(_at: Vector2) -> Variant:
    if not editable or preview:
        return null
    var cover := Control.new()
    var ghost = get_script().new()
    ghost.preview = true
    ghost.set_key(slot, item, false, false, false, false)
    ghost.size = size
    ghost.position = -size * 0.5
    ghost.modulate.a = 0.90
    cover.add_child(ghost)
    set_drag_preview(cover)
    return {"desk_keys": get_parent().get_instance_id(), "from": slot}

func _can_drop_data(_at: Vector2, data: Variant) -> bool:
    return editable and data is Dictionary and data.get("desk_keys") == get_parent().get_instance_id() and data.get("from") != slot

func _drop_data(at: Vector2, data: Variant) -> void:
    if _can_drop_data(at, data):
        swap_requested.emit(data.from, slot)
