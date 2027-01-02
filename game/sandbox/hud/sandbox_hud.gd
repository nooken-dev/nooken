extends Control
## The dock keeps an invariant slot per action. The round art responds to
## hover and press without displacing adjacent controls or their shortcuts.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const DockPins := preload("res://sandbox/hud/dock_pins.gd")
const Bindings := preload("res://desktop/keybindings.gd")
const BEZEL := preload("res://sandbox/hud/bezel.svg")
const SYMBOLS := preload("res://sandbox/hud/symbols.svg")
const ACTIONS := ["apps", "windows", "next", "tile", "hide", "left", "right", "center"]
const SHORTCUTS := {"apps":["launcher", "all_apps"], "windows":["screens", "desktop_screens"],
    "next":["focus_right", "next"], "hide":["minimize"]}

signal action_requested(action: String)
signal clock_changed(now: Dictionary)
signal dock_inset_changed

var _buttons: Dictionary[String, Button] = {}
var _empty := StyleBoxEmpty.new()
var _hint: PanelContainer
var _hint_text: Label
var _pins: DockPins
var _pin_scroll: ScrollContainer
var _pin_row: HBoxContainer
var _pin_buttons: Dictionary[String, Button] = {}
var _pin_entries: Array = []
var clock_source: Callable
var _bar := preload("res://sandbox/hud/status_bar.gd").new()
var _bindings: Bindings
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
    _bar.setup(self, action_requested.emit, refresh_clock, workspace_hint, shortcut_hint)
    refresh_clock()
    _hint = U.sheet(self, U.CLEAR, 0, 0, 0)
    _hint.add_theme_stylebox_override("panel", Enamel.tooltip())
    _hint.mouse_filter = MOUSE_FILTER_IGNORE
    _hint_text = Enamel.label(U.txt(_hint, "", U.CAPTION, &"sandbox.chrome_text"))
    _hint.hide()
    for i in ACTIONS.size():
        var id: String = ACTIONS[i]
        var button := _button(self, id.capitalize(), id)
        button.toggle_mode = id == "tile"
        button.draw.connect(_draw_button.bind(button, i))
        _buttons[id] = button
    _pin_scroll = Enamel.scroll(self, true)
    _pin_scroll.name = "DockAppPins"
    _pin_row = U.row(_pin_scroll, 0)
    resized.connect(_layout)
    U.watch_palette(self, _layout)
    _layout()
    _refresh()


func _button(parent: Control, key: String, action: String) -> Button:
    # Paint supplies input and focus while the dock paints its own circular face.
    var button := U.round_btn(parent, "", "", action_requested.emit.bind(action), U.MINI, U.CLEAR)
    button.name = key
    for state: String in ["normal", "disabled", "hover", "hover_pressed", "pressed", "focus"]:
        button.add_theme_stylebox_override(state, _empty)
    button.focus_entered.connect(_show_hint.bind(button), CONNECT_DEFERRED)
    button.focus_exited.connect(_hint.hide)
    U.watch_draw(button)
    return button


func _show_hint(button: Button) -> void:
    # Hover uses Godot's tooltip. Keyboard focus gets the same shortcut immediately.
    if not is_instance_valid(button) or not button.has_focus(true) or not _dock_shown: return
    _hint_text.text = button.tooltip_text
    _hint.reset_size()
    var x := button.get_global_rect().get_center().x - _hint.size.x * .5
    _hint.position = Vector2(clampf(x, 0., maxf(0., size.x - _hint.size.x)),
        _dock_top - _hint.size.y - U.px(U.XS)).round()
    _hint.show()


func set_bindings(bindings: Bindings, workspace_count: int) -> void:
    _bindings = bindings
    _bar.add_workspaces(workspace_count)
    refresh_shortcut_hints()


func refresh_shortcut_hints() -> void:
    _refresh()
    var owner := get_viewport().gui_get_focus_owner()
    if owner is Button and owner in _buttons.values(): _show_hint(owner)


func shortcut_hint(title: String, ids: Array, extra := "") -> String:
    var parts := PackedStringArray([title])
    if extra: parts.append(extra)
    if _bindings:
        for id: String in ids:
            var label := _bindings.hint(id)
            if label and label not in parts: parts.append(label)
    return "  ·  ".join(parts)


func workspace_hint(page: int) -> String:
    var title := L10n.text("Workspace %d") % page
    var alternate := "Ctrl + %d" % (page % 10) if _bindings and _bindings.prefix != KEY_MASK_CTRL else ""
    return shortcut_hint(title, ["page%d" % page], alternate)


func set_pins(pins: DockPins) -> void:
    _pins = pins
    pins.changed.connect(_sync_pins)
    _sync_pins()


func _sync_pins() -> void:
    var entries: Array = []
    var choices := _pins.apps()
    for kind in _pins.ids:
        for app: Dictionary in choices:
            if app.kind == kind:
                entries.append([kind, app.title, _pins.app_icon(kind)])
                break
    if entries == _pin_entries: return

    var restore := ""
    for kind in _pin_buttons:
        if _pin_buttons[kind].has_focus():
            restore = kind
            break
    _pin_entries = entries
    _pin_buttons.clear()
    U.clear(_pin_row)
    for entry: Array in entries:
        var kind: String = entry[0]
        var button := _button(_pin_row, "DockApp_" + kind, "launch:" + kind)
        button.accessibility_name = entry[1]
        button.tooltip_text = entry[1]
        button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
        button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
        button.draw.connect(_draw_pin.bind(button, entry[2]))
        _dock_input(button)
        _pin_buttons[kind] = button
    _layout()
    if _dock_shown and _pin_buttons.has(restore): _pin_buttons[restore].grab_focus()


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
        L10n.text("Reset the camera view")]
    _buttons.next.disabled = _state.windows == 0
    _buttons.hide.disabled = _state.visible == 0
    _buttons.tile.set_pressed_no_signal(_state.tiled)
    for i in ACTIONS.size():
        var button: Button = _buttons[ACTIONS[i]]
        button.accessibility_name = labels[i]
        button.tooltip_text = shortcut_hint(hints[i], SHORTCUTS.get(ACTIONS[i], []), str(i + 1))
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
    # Keep the action controls available while additional app pins scroll.
    var compact := Enamel.compact(size)
    var desired := U.px(U.SANDBOX_DOCK_COMPACT if compact else U.SANDBOX_DOCK)
    var count := _pin_buttons.size()
    var gap := U.px(U.SM) if count else 0
    var available := maxf(1., size.x - U.px(U.SM) * 2 - gap)
    var slots := ACTIONS.size() + int(count > 0)
    var cell := maxf(1., floorf(minf(desired, available / slots)))
    _scale = cell / U.metric(U.SANDBOX_DOCK)
    var actions_width := ACTIONS.size() * cell
    var shown := mini(count, maxi(0, floori((available - actions_width) / cell)))
    var pin_width := shown * cell
    var height := cell
    if count > shown:
        height = maxf(height, cell + _pin_scroll.get_h_scroll_bar().get_combined_minimum_size().y)
    var x := roundf((size.x - actions_width - gap - pin_width) * .5)
    var offset := U.px(U.GAP) + U.px(U.RULE) if compact else U.px(U.LG)
    _dock_top = size.y - height - offset
    var depth := ceilf(size.y - _dock_top + U.px(U.SNUG))
    var changed := _dock_depth != depth
    _dock_depth = depth

    for id: String in ACTIONS:
        var button := _buttons[id]
        button.size = Vector2.ONE * cell
        button.position.x = x
        button.queue_redraw()
        x += cell
    for button: Button in _pin_buttons.values():
        button.custom_minimum_size = Vector2.ONE * cell
        button.queue_redraw()
    _pin_scroll.position.x = x + gap
    _pin_scroll.size = Vector2(pin_width, height)
    _slide_dock(_dock_offset)
    if _hint.visible:
        var focused := get_viewport().gui_get_focus_owner()
        if focused is Button: _show_hint.call_deferred(focused)
    _bar.update(_state)
    if changed: dock_inset_changed.emit()


func top_inset() -> float:
    return _bar.height


func target(id: String) -> Button:
    if id in ["system", "sound", "power", "wifi", "bluetooth"]: return get_node("System")
    if id == "clock": return get_node("Clock")
    return _buttons.get(id)


func bottom_inset() -> float:
    return _dock_depth if _dock_shown else 0.


func show_dock(value: bool) -> void:
    if value == _dock_shown and not (U.reduced_motion and _dock_slide): return
    _dock_shown = value
    if not value: _hint.hide()
    if _dock_slide: _dock_slide.kill()
    _dock_slide = null
    for button: Button in _buttons.values():
        _dock_input(button)
    for button: Button in _pin_buttons.values():
        _dock_input(button)
    _pin_scroll.mouse_filter = MOUSE_FILTER_STOP if value else MOUSE_FILTER_IGNORE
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
    var top := roundf(_dock_top + offset * _dock_depth)
    var showing := offset < 1. or _dock_shown
    for button: Button in _buttons.values():
        button.position.y = top
        button.visible = showing
    _pin_scroll.position.y = top
    _pin_scroll.visible = showing and not _pin_buttons.is_empty()


func datetime() -> Dictionary:
    return clock_source.call() if clock_source.is_valid() else Time.get_datetime_dict_from_system()


func refresh_clock() -> void:
    var now := datetime()
    _bar.set_time("%02d:%02d" % [now.hour, now.minute])
    clock_changed.emit(now)


func _draw_button(button: Button, index: int) -> void:
    var active: bool = _state.panel == ACTIONS[index] or (button.toggle_mode and button.button_pressed)
    var box := _draw_bezel(button, active)
    var shade := Color(U.color(&"sandbox.disabled_keycap"), .56) if button.disabled else Color.WHITE
    var unit := SYMBOLS.get_height()
    button.draw_texture_rect_region(SYMBOLS, box, Rect2(index * unit, 0, unit, unit), shade)


func _draw_pin(button: Button, icon: Texture2D) -> void:
    var box := _draw_bezel(button, false).grow(-button.size.x * .22)
    if icon:
        button.draw_texture_rect(icon, box, false)
        return
    # Some desktop entries omit their icon. Keep their name available on the tile.
    var face := Enamel.font()
    var px := U.px(U.CAPTION)
    var text := button.accessibility_name
    if face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > box.size.x:
        while text.length() > 1 and face.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > box.size.x:
            text = text.left(-1)
        text += "…"
    var baseline := box.get_center().y + .5 * (face.get_ascent(px) - face.get_descent(px))
    button.draw_string(face, Vector2(box.position.x, baseline).round(), text, HORIZONTAL_ALIGNMENT_CENTER,
        box.size.x, px, U.foreground(&"sandbox.keycap"))


func _draw_bezel(button: Button, active: bool) -> Rect2:
    var edge := button.size.x
    var center := Vector2.ONE * edge * .5
    var down := not button.toggle_mode and button.button_pressed
    var hover := button.is_hovered() and not button.disabled
    var flash := _pulse if _flashing == button else 0.
    var rim := &"sandbox.pressed" if down or flash > .02 else &"sandbox.hover" if hover else &"sandbox.selected"
    var box := Rect2(Vector2.ZERO, Vector2.ONE * edge)
    button.draw_texture_rect(BEZEL, box, false)
    if active or hover or down or flash > .02:
        button.draw_circle(center, edge * .401, U.color(rim), false, U.px(U.FOCUS) * _scale, true)
    if button.has_focus(true):
        var focus := float(U.px(U.FOCUS)) * maxf(1., _scale)
        button.draw_circle(center, edge * .47, U.color(&"sandbox.focus"), false, focus * 2., true)
        button.draw_circle(center, edge * .45, U.color(&"sandbox.hover"), false, focus, true)
    if U.reduced_motion: return box
    var bump := -.06 if down else .065 if hover else 0.
    return box.grow((bump + flash * .09) * edge * .5)
