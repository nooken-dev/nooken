extends Control
## The action illustrations use a 96-unit square. Only the artwork moves
## during a press so that the button targets and their labels stay still.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const BEZEL := preload("res://sandbox/hud/bezel.svg")
const SYMBOLS := preload("res://sandbox/hud/symbols.svg")
const LAUNCHER_HINT := "Ctrl + Alt + A"
const ACTIONS := ["apps", "windows", "next", "tile", "hide", "left", "right", "center"]

signal action_requested(action: String)
signal clock_changed(now: Dictionary)
signal dock_inset_changed

var _buttons: Dictionary[String, Button] = {}
var _caps: Dictionary[StringName, StyleBoxFlat] = {}
var clock_source: Callable
var _bar := preload("res://sandbox/hud/status_bar.gd").new()
var _state := {"entries":[], "active":"", "system":{}, "windows":0, "visible":0,
    "workspace":1, "tiled":false, "panel":""}
var _scale := 1.
var _pulse := 0.
var _flashing: Button
var _animation: Tween
var _dock_slide: Tween
var _dock_shown := true
var _dock_offset := 0.
var _dock_top := 0.
var _dock_depth := 0.


func _ready() -> void:
    mouse_filter = MOUSE_FILTER_IGNORE
    theme = get_window().theme
    texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    U.fill(self)
    _bar.setup(self, action_requested.emit, refresh_clock)
    refresh_clock()
    for role: StringName in [&"sandbox.keycap", &"sandbox.selected", &"sandbox.disabled_keycap"]:
        _caps[role] = U.plate(role, U.R_TRACK, 0, 0, 0, &"sandbox.ink", U.RULE)
    # Use Paint's button input, focus and click handling. The round artwork
    # replaces the face, including the focused and pressed states.
    var empty := StyleBoxEmpty.new()
    for i in ACTIONS.size():
        var id: String = ACTIONS[i]
        var button := U.round_btn(self, "", "", action_requested.emit.bind(id), U.MINI, U.CLEAR)
        button.name = id.capitalize()
        for state in ["normal", "disabled", "hover", "hover_pressed", "pressed", "focus"]:
            button.add_theme_stylebox_override(state, empty)
        button.toggle_mode = id == "tile"
        button.draw.connect(_draw_button.bind(button, i))
        U.watch_draw(button)
        _buttons[id] = button
    resized.connect(_layout)
    U.watch_palette(self, _layout)
    _layout()
    _refresh()


func _notification(what: int) -> void:
    if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready(): _refresh()


func set_status(state: Dictionary) -> void:
    var changed := false
    for key in _state:
        if state.has(key) and _state[key] != state[key]:
            _state[key] = state[key]
            changed = true
    if changed and is_node_ready(): _refresh()


func _refresh() -> void:
    var labels := [L10n.text("Apps", &"sandbox"), L10n.text("Windows"), L10n.text("Next", &"sandbox"),
        L10n.text("Tile"), L10n.text("Hide"), L10n.text("Left"), L10n.text("Right"), L10n.text("Center")]
    var hints := [L10n.text("Open the app launcher"), L10n.text("Show windows and workspaces"),
        L10n.text("Cycle through windows"), L10n.text("Float windows") if _state.tiled else L10n.text("Tile windows"),
        L10n.text("Minimize the active window"), L10n.text("Orbit left"), L10n.text("Orbit right"),
        L10n.text("Center on the player and reset the view")]
    _buttons.next.disabled = _state.windows == 0
    _buttons.hide.disabled = _state.visible == 0
    _buttons.tile.set_pressed_no_signal(_state.tiled)
    for i in ACTIONS.size():
        var button: Button = _buttons[ACTIONS[i]]
        button.accessibility_name = labels[i]
        button.tooltip_text = "%s  ·  %d" % [hints[i], i + 1]
        if i == 0: button.tooltip_text = "%s  ·  %s" % [button.tooltip_text, LAUNCHER_HINT]
        button.accessibility_description = button.tooltip_text
        _dock_input(button)
        button.mouse_default_cursor_shape = CURSOR_ARROW if button.disabled else CURSOR_POINTING_HAND
        button.queue_redraw()
    _bar.update(_state)


func trigger(action: String) -> void:
    var button: Button = _buttons.get(action)
    if not button or button.disabled: return
    if _animation: _animation.kill()
    if _flashing: _flashing.queue_redraw()
    _flashing = button
    _pulse = 1.
    button.queue_redraw()
    if U.reduced_motion:
        _animation = button.create_tween()
        _animation.tween_interval(.12)
        _animation.tween_callback(_flash.bind(0.))
    else:
        _animation = U.motion(button, _flash, 1., 0., .24)


func _flash(value: float) -> void:
    _pulse = value
    _flashing.queue_redraw()


func _layout() -> void:
    # Follow the short edge on wide screens. Keep a legible minimum at the
    # compact game size, then shrink only when the row would run off-screen.
    var desired := maxf(.78, minf(size.x / 1100., size.y / 810.))
    var width := U.px(U.TILE_SM)
    _scale = minf(desired, minf(size.y / 510., size.x / (ACTIONS.size() * width + U.px(U.LG))))
    var cell := roundf(width * _scale)
    var height := cell + roundf(U.px(U.LEAD) * maxf(.9, _scale))
    var x := roundf((size.x - ACTIONS.size() * cell) * .5)
    _dock_top = size.y - height - roundf(U.px(U.SECTION) * _scale)
    _dock_depth = ceilf(size.y - _dock_top + U.px(U.XS) * _scale)
    for id: String in ACTIONS:
        var button := _buttons[id]
        button.size = Vector2(cell, height)
        button.position = Vector2(x, roundf(_dock_top + _dock_depth * _dock_offset))
        button.queue_redraw()
        x += cell
    _bar.update(_state)


func top_inset() -> float:
    return _bar.height


func target(id: String) -> Button:
    if id == "system" or id == "clock": return get_node(id.capitalize())
    return _buttons.get(id)


func bottom_inset() -> float:
    return _dock_depth if _dock_shown else 0.


func show_dock(value: bool) -> void:
    if value == _dock_shown and not (U.reduced_motion and _dock_slide): return
    _dock_shown = value
    if _dock_slide: _dock_slide.kill()
    _dock_slide = null
    for button: Button in _buttons.values():
        _dock_input(button)
    # Resize the work area once, independently of the dock's slide.
    dock_inset_changed.emit()
    var target := 0. if value else 1.
    _dock_slide = U.motion(self, _slide_dock, _dock_offset, target, .22)
    if _dock_slide:
        _dock_slide.finished.connect(func(): _dock_slide = null)


func _dock_input(button: Button) -> void:
    button.mouse_filter = Control.MOUSE_FILTER_STOP if _dock_shown else Control.MOUSE_FILTER_IGNORE
    button.focus_mode = Control.FOCUS_ALL if _dock_shown and not button.disabled else Control.FOCUS_NONE


func _slide_dock(offset: float) -> void:
    _dock_offset = offset
    for button: Button in _buttons.values():
        button.position.y = roundf(_dock_top + offset * _dock_depth)
        button.visible = offset < 1. or _dock_shown


func datetime() -> Dictionary:
    return clock_source.call() if clock_source.is_valid() else Time.get_datetime_dict_from_system()


func refresh_clock() -> void:
    var now := datetime()
    _bar.set_time("%02d:%02d" % [now.hour, now.minute])
    clock_changed.emit(now)


func _draw_button(button: Button, index: int) -> void:
    var edge := button.size.x
    var center := Vector2.ONE * edge * .5
    var active: bool = _state.panel == ACTIONS[index] or (button.toggle_mode and button.button_pressed)
    var down := not button.toggle_mode and button.button_pressed
    var hover := button.is_hovered() and not button.disabled
    var flash := _pulse if _flashing == button else 0.
    var rim := &"sandbox.pressed" if down or flash > .02 else &"sandbox.hover" if hover else &"sandbox.selected"
    var box := Rect2(Vector2.ZERO, Vector2.ONE * edge)
    button.draw_texture_rect(BEZEL, box, false)
    if active or hover or down or flash > .02:
        button.draw_circle(center, edge * .401, U.color(rim), false, U.px(U.SELECT) * _scale, true)
    if button.has_focus(true):
        var focus := float(U.px(U.FOCUS)) * maxf(1., _scale)
        button.draw_circle(center, edge * .47, U.color(&"sandbox.focus"), false, focus * 2., true)
        button.draw_circle(center, edge * .45, U.color(&"sandbox.hover"), false, focus, true)
    var shade := Color(U.color(&"sandbox.disabled_keycap"), .56) if button.disabled else Color.WHITE
    if not U.reduced_motion:
        var bump := -.06 if down else .065 if hover else 0.
        box = box.grow((bump + flash * .09) * edge * .5)
    var unit := SYMBOLS.get_height()
    button.draw_texture_rect_region(SYMBOLS, box, Rect2(index * unit, 0, unit, unit), shade)
    _caption(button, index, active or hover)


func _caption(button: Button, index: int, highlighted: bool) -> void:
    var edge := button.size.x
    var size_px := roundi(U.px(U.BODY) * maxf(.9, _scale))
    var caption := button.accessibility_name.to_upper()
    var gap := U.px(U.XS) * _scale
    var cap := roundf(U.px(U.LEAD) * maxf(.9, _scale))
    var span := Enamel.font(true).get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
    # Condense the miniature legends to fit their keys. Retain
    # the key and tooltip alone if a longer translation still cannot fit.
    var aspect := minf(1., (edge - cap - gap * 2.) / maxf(1., span))
    span *= aspect
    if aspect < .66:
        caption = ""
        span = 0.
        gap = 0.
    var at := Vector2(roundf((edge - span - gap - cap) * .5), edge)
    var role := &"sandbox.disabled_keycap" if button.disabled else &"sandbox.selected" if highlighted else &"sandbox.keycap"
    button.draw_style_box(_caps[role], Rect2(at, Vector2.ONE * cap))
    _text(button, str(index + 1), at + Vector2.ONE * cap * .5, size_px, &"sandbox.key_ink")
    if not caption: return
    button.draw_set_transform(at + Vector2(cap + roundf(gap), 0.), 0., Vector2(aspect, 1.))
    _text(button, caption, Vector2(0., cap * .5), size_px,
        &"sandbox.disabled" if button.disabled else &"sandbox.ink", HORIZONTAL_ALIGNMENT_LEFT)
    button.draw_set_transform(Vector2.ZERO)


func _text(item: Control, words: String, at: Vector2, px: int, role: StringName,
        align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
    if not words: return
    var face := Enamel.font(true)
    var width := face.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
    if align == HORIZONTAL_ALIGNMENT_CENTER: at.x -= width * .5
    at.y += (face.get_ascent(px) - face.get_descent(px)) * .5
    # The pale outline protects strokes as the field moves behind the legend.
    if align == HORIZONTAL_ALIGNMENT_LEFT:
        item.draw_string_outline(face, at.round(), words, HORIZONTAL_ALIGNMENT_LEFT, -1, px,
            U.px(U.SELECT), U.color(&"sandbox.readout"))
    item.draw_string(face, at.round(), words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, U.foreground(role))
