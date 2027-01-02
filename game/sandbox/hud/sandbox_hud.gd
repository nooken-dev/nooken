extends Control
## The dock packs occupied slots together. Keyboard shortcuts always refer
## to the saved slot numbers, even if a preceding slot is empty.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const DockPins := preload("res://sandbox/hud/dock_pins.gd")
const Bindings := preload("res://desktop/keybindings.gd")
const BEZEL := preload("res://sandbox/hud/bezel.svg")
const SYMBOLS := preload("res://sandbox/hud/symbols.svg")
const ACTIONS := DockPins.DEFAULT_ACTIONS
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
var _row: Array[Control] = []
var _numbers: Dictionary[String, int] = {}
var clock_source: Callable
var motion_time: Callable
var _bar := preload("res://sandbox/hud/status_bar.gd").new()
var _bindings: Bindings
var _state := {"entries":[], "active":"", "system":{}, "windows":0, "can_minimize":false,
    "workspace":1, "tiled":false, "panel":""}
var _scale := 1.
var _pulse := 0.
var _flashing: Button
var _animation: Tween
var _motion = ClassDB.instantiate(&"NookenScrollMotion") if ClassDB.class_exists(&"NookenScrollMotion") else null
var _mode := "slide"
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
    set_process(false)
    _pin_scroll = Enamel.scroll(self, true)
    _pin_scroll.name = "DockAppPins"
    _pin_row = U.row(_pin_scroll, 0)
    resized.connect(_layout)
    U.watch_palette(self, _layout)
    _sync_pins()


func _button(parent: Control, action: String) -> Button:
    # Paint supplies input and focus while the dock paints its own circular face.
    var button := U.round_btn(parent, "", "", action_requested.emit.bind(action), U.MINI, U.CLEAR)
    var index := ACTIONS.find(action)
    if index >= 0:
        button.name = action.capitalize()
        button.toggle_mode = action == "tile"
        button.draw.connect(_draw_button.bind(button, index))
    else:
        var kind := action.trim_prefix(DockPins.LAUNCH_PREFIX)
        button.name = "DockApp_" + kind
        button.draw.connect(_draw_pin.bind(button, kind))
    button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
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
    if owner is Button and _buttons.find_key(owner) != null: _show_hint(owner)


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
    if _pins: _pins.changed.disconnect(_sync_pins)
    _pins = pins
    pins.changed.connect(_sync_pins)
    _sync_pins()


func _sync_pins() -> void:
    # Reuse controls by action, including when a shortcut moves across the
    # scroll boundary. Tree order is also the keyboard traversal order.
    var slots: Array = _pins.slots if _pins else ACTIONS
    var previous := _buttons
    _buttons = {}
    _row.clear()
    _numbers.clear()
    var focused := get_viewport().gui_get_focus_owner()
    for i in slots.size():
        var id: String = slots[i]
        if not id: continue
        if id.begins_with(DockPins.LAUNCH_PREFIX) and not _pins.app_available(id.trim_prefix(DockPins.LAUNCH_PREFIX)):
            continue
        var index := _buttons.size()
        var fixed := index < ACTIONS.size()
        var parent: Control = self if fixed else _pin_row
        var button: Button = previous.get(id)
        if not button:
            button = _button(parent, id)
        elif button.get_parent() != parent:
            button.reparent(parent, false)
            button.show()
            button.modulate.a = 1.
        var order := _hint.get_index() + 1 + index if fixed else index - ACTIONS.size()
        if button.get_index() != order: parent.move_child(button, order)
        _numbers[id] = i + 1
        _buttons[id] = button
        if fixed: _row.append(button)
    for id: String in previous:
        if _buttons.has(id): continue
        var button: Button = previous[id]
        if button == _flashing:
            if _animation: _animation.kill()
            _flashing = null
        button.get_parent().remove_child(button)
        button.queue_free()
    if _buttons.size() > ACTIONS.size(): _row.append(_pin_scroll)
    else: _pin_scroll.hide()
    _layout()
    _refresh()
    if _dock_shown and focused is Button and _buttons.find_key(focused) != null and not focused.disabled:
        if not focused.has_focus(): focused.grab_focus()
        _show_hint.call_deferred(focused)


func slot_hint(id: String) -> String:
    var number: int = _numbers.get(id, 0)
    return str(number) if number > 0 and number <= ACTIONS.size() else ""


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
    for id: String in _buttons:
        var button := _buttons[id]
        var index := ACTIONS.find(id)
        if index >= 0:
            if id == "next": button.disabled = _state.windows == 0
            if id == "hide": button.disabled = not _state.can_minimize
            if id == "tile": button.set_pressed_no_signal(_state.tiled)
            button.accessibility_name = labels[index]
            button.tooltip_text = shortcut_hint(hints[index], SHORTCUTS.get(id, []), slot_hint(id))
        else:
            button.accessibility_name = _pins.app_title(id.trim_prefix(DockPins.LAUNCH_PREFIX))
            button.tooltip_text = shortcut_hint(button.accessibility_name, [], slot_hint(id))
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
    # Keep eight targets and at least one scrollable cell on narrow screens.
    var compact := Enamel.compact(size)
    var desired := U.px(U.SANDBOX_DOCK_COMPACT if compact else U.SANDBOX_DOCK)
    var available := maxf(1., size.x - U.px(U.SM) * 2)
    var cell := maxf(1., floorf(minf(desired, available / maxi(1, _row.size()))))
    _scale = cell / U.metric(U.SANDBOX_DOCK)
    var shown := mini(_buttons.size(), maxi(1, floori(available / cell)))
    var height := cell
    if shown < _buttons.size():
        height += _pin_scroll.get_h_scroll_bar().get_combined_minimum_size().y
    var x := roundf((size.x - shown * cell) * .5)
    var offset := U.px(U.GAP) + U.px(U.RULE) if compact else U.px(U.LG)
    _dock_top = size.y - height - offset
    var depth := ceilf(size.y - _dock_top + U.px(U.SNUG)) if shown else 0.
    var changed := _dock_depth != depth
    _dock_depth = depth

    for id: String in _buttons:
        var button := _buttons[id]
        button.custom_minimum_size = Vector2.ONE * cell
        if button.get_parent() == self:
            button.size = button.custom_minimum_size
            button.position.x = x
            x += cell
        button.queue_redraw()
    if shown > ACTIONS.size():
        _pin_scroll.position.x = x
        _pin_scroll.size = Vector2((shown - ACTIONS.size()) * cell, height)
    if not shown and dock_moving(): _finish_dock()
    else: _present_dock(_dock_offset)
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


func visible_dock_inset() -> float:
    if not visible or _row.is_empty() or not _row[0].visible or _row[0].modulate.a == 0.: return 0.
    var height := size.y - _row[0].position.y
    return height + U.px(U.SNUG) if height > 0. else 0.


func dock_contains(point: Vector2) -> bool:
    if not visible or not _dock_shown: return false
    for item in _row:
        if item.visible and item.modulate.a > 0. and item.get_global_rect().has_point(point): return true
    return false


func first_dock_button() -> Button:
    if visible and _dock_shown:
        for id: String in _buttons:
            if not _buttons[id].disabled: return _buttons[id]
    return null


func dock_moving() -> bool:
    return is_processing()


func _now() -> int:
    return motion_time.call() if motion_time.is_valid() else Time.get_ticks_usec()


func show_dock(value: bool, mode: String, seconds: float) -> void:
    var instant := mode == "none" or seconds <= 0. or U.reduced_motion or _row.is_empty()
    if value == _dock_shown:
        if instant and dock_moving(): _finish_dock()
        return
    _dock_shown = value
    if not value: _hint.hide()
    for id: String in _buttons: _dock_input(_buttons[id])
    _pin_scroll.mouse_behavior_recursive = MOUSE_BEHAVIOR_INHERITED if value else MOUSE_BEHAVIOR_DISABLED
    # A reversal retraces the current effect from the last presented phase.
    # The scene handles desktop reservation separately, once per destination.
    if not dock_moving(): _mode = mode
    if not instant and _motion and _motion.begin_scroll(_dock_offset, 0. if value else 1., _now(), seconds):
        set_process(true)
        _present_dock(_dock_offset)
    else:
        _finish_dock()


func _dock_input(button: Button) -> void:
    button.mouse_filter = Control.MOUSE_FILTER_STOP if _dock_shown else Control.MOUSE_FILTER_IGNORE
    button.focus_mode = Control.FOCUS_ALL if _dock_shown and not button.disabled else Control.FOCUS_NONE


func _process(_delta: float) -> void:
    var phase: float = _motion.offset_at(_now())
    if U.reduced_motion or phase == (0. if _dock_shown else 1.): _finish_dock()
    else: _present_dock(phase)


func _finish_dock() -> void:
    if _motion: _motion.stop()
    set_process(false)
    _present_dock(0. if _dock_shown else 1.)


func _present_dock(phase: float) -> void:
    _dock_offset = phase
    var fade := _mode == "fade"
    var showing := phase < 1. or _dock_shown
    for i in _row.size():
        var item := _row[i]
        var shift := 0. if fade else phase
        if _mode == "stagger":
            # The leading edge tracks the windows. Later cells take a shorter
            # part of the same curve, staying below that edge on both passes.
            var delay := .55 * i / maxi(1, _row.size() - 1)
            shift = minf(1., phase / (1. - delay))
        item.position.y = roundf(_dock_top + shift * _dock_depth)
        item.modulate.a = 1. - phase if fade else 1.
        item.visible = showing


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


func _draw_pin(button: Button, kind: String) -> void:
    var icon := _pins.app_icon(kind)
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
