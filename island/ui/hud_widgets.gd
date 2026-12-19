extends VBoxContainer
## HUD widgets share the watch’s footprint and one saved on-island order.
const U := preload("res://ui/paint.gd")
const Config := U.Config
const EXTENT := Vector2(317, 104)
const RADIUS := 31
const EDGE := Vector2(32, 31)
const GAP := 8
const DEFAULT_ORDER := ["tailscale", "watch", "printer"]
const PREFERENCES := "preferences.hud_widgets"

var _ui
var _order: Array[String] = []
var _cards: Dictionary[String, Button] = {}
var _grips: Dictionary[String, Button] = {}
var _marker := -1.


func setup(ui) -> void:
    _ui = ui
    name = "WearableWidgets"
    mouse_filter = Control.MOUSE_FILTER_PASS
    U.bind_appearance(self, ^"theme_override_constants/separation", U._separation.bind(GAP))
    minimum_size_changed.connect(reflow, CONNECT_DEFERRED)
    _ui.clock.resized.connect(reflow, CONNECT_DEFERRED)
    _accept_drops(self)
    Config.watch(self, [PREFERENCES, "profile"], _read_order)
    _read_order()


func create_card(id: String, title: String, open: Callable) -> Button:
    var color := U.config_color("ui.watch", "clock_background", &"watch.clock_background")
    var card := U.button(self, "", open, color, &"hud_widgets.ink", "", 0, 0, RADIUS)
    card.hide()
    card.focus_mode = Control.FOCUS_ALL
    card.size_flags_horizontal = Control.SIZE_FILL
    U.bind_appearance(card, ^"custom_minimum_size:y", func(): return maxf(EXTENT.y, U.control_size(EXTENT.y)))
    _ui._style_shortcut(card, color, RADIUS, &"watch.clock_hover_background")
    var grip := U.button(card, "", Callable(), U.CLEAR, &"hud_widgets.muted", "grip", 25, 0, 9)
    grip.name = "WidgetGrip"
    grip.tooltip_text = "Drag %s to reorder · Alt + ↑ / ↓" % title
    grip.accessibility_name = "Reorder " + title
    grip.focus_mode = Control.FOCUS_ALL
    grip.mouse_default_cursor_shape = Control.CURSOR_DRAG
    U.bind_appearance(grip, ^"theme_override_constants/icon_max_width", U._icon_width.bind(18))
    U.anchor(grip, Control.PRESET_TOP_RIGHT, Vector2(25, 25), Vector2(-11, 10))
    grip.z_index = 1
    grip.gui_input.connect(_grip_key.bind(id, grip))
    _accept_drops(card, _drag.bind(id, title, card))
    _accept_drops(grip, _drag.bind(id, title, grip))
    _cards[id] = card
    _grips[id] = grip
    card.tree_exiting.connect(_forget.bind(id), CONNECT_ONE_SHOT)
    _read_order()
    return card


func _forget(id: String) -> void:
    _cards.erase(id)
    _grips.erase(id)
    reflow.call_deferred()


func reflow() -> void:
    var shown := _visible_ids()
    var was_visible := visible
    visible = not shown.is_empty()
    if visible != was_visible: _ui.shortcuts.relayout.call_deferred()
    if not visible: return
    var managed := Config.prefers_file(PREFERENCES, "order")
    for id: String in shown: _grips[id].visible = shown.size() > 1 and not managed
    var bottom := EDGE.y
    if _ui.clock.visible: bottom += _ui.clock.size.y + GAP
    U.anchor(self, Control.PRESET_BOTTOM_LEFT, Vector2(EXTENT.x, get_combined_minimum_size().y), Vector2(EDGE.x, -bottom))


func _read_order() -> void:
    var saved := {"order": _ui.db.settings.get("hud_widget_order")}
    var entries: Variant = Config.preferred(saved, PREFERENCES, "order", DEFAULT_ORDER)
    _order.clear()
    if entries is Array:
        for id in entries:
            if id is String and id.is_valid_ascii_identifier() and id not in _order: _order.append(id)
    for id: String in DEFAULT_ORDER + _cards.keys():
        if id not in _order: _order.append(id)
    _apply_order()


func _apply_order() -> void:
    var index := 0
    for id: String in _order:
        if not _cards.has(id): continue
        move_child(_cards[id], index)
        index += 1
    reflow()


func _visible_ids() -> Array[String]:
    return _order.filter(func(id: String): return _cards.has(id) and _cards[id].visible)


func _move(id: String, destination: int) -> void:
    if Config.prefers_file(PREFERENCES, "order"): return
    var shown := _visible_ids()
    var from := shown.find(id)
    var to := clampi(destination, 0, shown.size() - 1)
    if from < 0 or from == to: return
    var next := shown.duplicate()
    next.remove_at(from)
    next.insert(to, id)
    var index := 0
    for i in _order.size():
        if _order[i] in shown:
            _order[i] = next[index]
            index += 1
    _ui.db.settings.hud_widget_order = _order.duplicate()
    _apply_order()
    if not _ui.db.persist("settings", _ui.db.settings):
        _ui.app.toast("Widget order changed for this session. Couldn’t save it.", "help")


func _grip_key(event: InputEvent, id: String, grip: Button) -> void:
    if not (event is InputEventKey and event.pressed and event.alt_pressed): return
    if event.keycode not in [KEY_UP, KEY_DOWN]: return
    var from := _visible_ids().find(id)
    _move(id, from + (-1 if event.keycode == KEY_UP else 1))
    grip.accept_event()


func _accept_drops(control: Control, start := Callable()) -> void:
    control.set_drag_forwarding(start, _can_drop.bind(control), _drop.bind(control))


func _drag(_at: Vector2, id: String, title: String, source: Control) -> Variant:
    if Config.prefers_file(PREFERENCES, "order") or _visible_ids().size() < 2: return null
    var preview := U.sheet(null, &"watch.clock_background", 14, 12, 6)
    preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.txt(preview, title, 15, &"hud_widgets.ink", 850)
    source.set_drag_preview(preview)
    return {"wearable_widget": id}


func _can_drop(at: Vector2, data: Variant, target: Control) -> bool:
    if not data is Dictionary or not data.get("wearable_widget") in _visible_ids(): return false
    if Config.prefers_file(PREFERENCES, "order"): return false
    var shown := _visible_ids()
    var slot := _drop_slot(_local_y(at, target), shown)
    _marker = size.y + GAP * .5 if slot == shown.size() else _cards[shown[slot]].position.y - GAP * .5
    queue_redraw()
    return true


func _drop(at: Vector2, data: Variant, target: Control) -> void:
    var shown := _visible_ids()
    var slot := _drop_slot(_local_y(at, target), shown)
    if shown.find(data.wearable_widget) < slot: slot -= 1
    _move.call_deferred(data.wearable_widget, slot)


func _local_y(at: Vector2, target: Control) -> float:
    return (get_global_transform().affine_inverse() * (target.get_global_transform() * at)).y


func _drop_slot(y: float, shown: Array[String]) -> int:
    for i in shown.size():
        var card := _cards[shown[i]]
        if y < card.position.y + card.size.y * .5: return i
    return shown.size()


func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAG_END:
        _marker = -1.
        queue_redraw()


func _draw() -> void:
    if _marker != -1.:
        draw_line(Vector2(13, _marker), Vector2(size.x - 13, _marker), U.color(&"hud_widgets.drop"), 3., true)
