extends Control
## Host for the bottom-left HUD. Cards keep their own artwork and live plugin data.
## A single width and order survive resizing and unloading plugins.
const U := preload("res://ui/paint.gd")
const AppKeys := preload("res://desktop/app_key_shortcuts.gd")
const Config := U.Config
const PREFERENCES := "preferences.hud_widgets"
const DEFAULT_ORDER := ["tailscale", "printer", "watch", "clock"]
const DEFAULT_WIDTH := 360
const WIDTH_LIMITS := Vector2i(168, 544)
const RESIZE := preload("res://ui/widget_resize.gd")

signal presentation_changed
signal preferences_changed

var width_px := DEFAULT_WIDTH
var actual_width := DEFAULT_WIDTH
var game_style := false
var _recipe_compact := false
var show_widgets := true
var compact := false
var hidden_ids: Array[String] = []
var _ui
var _order: Array[String] = []
var _cards: Dictionary[String, Button] = {}
var _offered: Dictionary[String, bool] = {}
var _captions: Dictionary[String, String] = {}
var _heights: Dictionary[String, Callable] = {}
var _stack := Control.new()
var _edge := RESIZE.new()
var _toggle: Button
var _restore: Button
var _collapsed := false
var _expansion := 1.
var _transition: Tween
var _toggle_alpha := 0.
var _toggle_fade: Tween
var _time: HBoxContainer
var _clock_info: VBoxContainer
var _local_weather: Label
var _project: Label
var _dragged := ""
var _grab: Vector2
var _cursor: Vector2
var _slot := -1
var _centers: Array[float] = []
var _ghost := Rect2()
var _slides: Dictionary[String, Tween] = {}
var _destinations: Dictionary[String, Vector2] = {}
var _laying_out := false


func setup(ui) -> void:
    _ui = ui
    name = "WearableWidgets"
    mouse_filter = Control.MOUSE_FILTER_PASS
    set_process_input(false)
    _accept_drops(self)
    _stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(_stack)
    add_child(_edge)
    _edge.setup(self)
    _toggle = U.round_btn(self, "collapse", L10n.text("Collapse widgets"), _toggle_widgets, U.COMPACT)
    _toggle.name = "ToggleWidgets"
    _toggle.modulate.a = 0.
    _toggle.minimum_size_changed.connect(reflow, CONNECT_DEFERRED)
    _restore = _ui._shortcut(self, "widget_stack", "", _toggle_widgets, "Expand widgets", false)
    _restore.name = "RestoreWidgets"
    _restore.modulate.a = 0.
    _restore.hide()
    _watch_controls(self)
    _watch_controls(_edge)
    _watch_controls(_toggle)
    _watch_controls(_restore)
    _build_clock()
    U.watch_palette(self, _interface_changed)
    U.watch_draw(self)
    Config.watch(self, [PREFERENCES, "profile"], _read_preferences)
    _recipe_compact = U.Interface.compact_hud()
    _read_preferences()


func _build_clock() -> void:
    var clock := create_card("clock", L10n.text("Clock & weather"),
        _ui.app.open.bind("settings", {"category":"environment"}))
    _ui.clock = clock
    clock.name = "IslandClock"
    clock.accessibility_name = L10n.text("Clock and weather. Open Environment settings.")
    clock.tooltip_text = L10n.text("Clock and weather\nOpen Environment settings\nRight-click or Shift + F10 to edit widgets")
    _time = U.row(clock, U.SM, BoxContainer.ALIGNMENT_BEGIN)
    U.fill(_time)
    var readout := U.col(_time, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    var top := U.row(readout, U.SM)
    _ui.stamp = U.txt(top, "", U.CLOCK, &"hud_widgets.ink", U.HEAVY)
    _ui.badge_clock = U.glyph(top, "sun", U.ICON_XL, U.SUN)
    _ui.date = U.txt(readout, "", U.LEAD, &"hud_widgets.ink", U.HEAVY)
    U.gap(_time)
    _clock_info = U.col(_time, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    _local_weather = U.txt(_clock_info, "", U.LEAD, &"hud_widgets.ink", U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT)
    _project = U.trim(U.txt(_clock_info, "", U.SMALL, &"hud_widgets.ink", U.STRONG, HORIZONTAL_ALIGNMENT_RIGHT))
    _clock_info.size_flags_horizontal = U.H
    _clock_info.hide()
    _time.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED


func create_card(id: String, title: String, open: Callable, measure_height := Callable()) -> Button:
    var card := U.button(_stack, "", open, U.CLEAR, &"hud_widgets.ink", "", 0, 0, U.R_FRAME)
    card.hide()
    card.accessibility_name = title
    card.accessibility_description = L10n.text("Drag or press Alt + Up or Down to reorder. Right-click or Shift + F10 to edit widgets.")
    card.gui_input.connect(_card_input.bind(id, card))
    _watch_controls(card)
    _accept_drops(card, _drag.bind(id))
    _cards[id] = card
    _offered[id] = false
    _captions[id] = title
    if measure_height.is_valid(): _heights[id] = measure_height
    if id not in _order: _order.append(id)
    card.tree_exiting.connect(_forget.bind(id, card), CONNECT_ONE_SHOT)
    card.minimum_size_changed.connect(reflow, CONNECT_DEFERRED)
    card.visibility_changed.connect(reflow, CONNECT_DEFERRED)
    _skin(id)
    return card


func _forget(id: String, card: Button) -> void:
    if _cards.get(id) != card: return
    if id == _dragged: _clear_drag()
    _stop_slide(id)
    _cards.erase(id)
    _offered.erase(id)
    _captions.erase(id)
    _heights.erase(id)
    _destinations.erase(id)
    reflow.call_deferred()


func show_card(id: String, on: bool) -> void:
    if not _cards.has(id): return
    _offered[id] = on
    _ui._reveal(_cards[id], on and id not in hidden_ids)


func _read_preferences() -> void:
    var saved: Variant = _ui.db.settings.get("hud_widgets", {})
    if not saved is Dictionary: saved = {}
    var width: Variant = Config.preferred(saved, PREFERENCES, "width_px", DEFAULT_WIDTH)
    width_px = clampi(int(width), WIDTH_LIMITS.x, WIDTH_LIMITS.y) if width is int or width is float else DEFAULT_WIDTH
    var show_all: Variant = Config.preferred(saved, PREFERENCES, "show_widgets", true)
    var themed: Variant = Config.preferred(saved, PREFERENCES, "game_style", false)
    if _recipe_compact:
        if not saved.has("width_px") and Config.local_value(PREFERENCES,"width_px") == null: width_px = U.px(U.WIDGET_WIDTH)
        if not saved.has("game_style") and Config.local_value(PREFERENCES,"game_style") == null: themed = true
    show_widgets = show_all if show_all is bool else true
    game_style = themed if themed is bool else false
    hidden_ids = _identifiers(Config.preferred(saved, PREFERENCES, "hidden", []))
    var legacy := {"order":_ui.db.settings.get("hud_widget_order")}
    _order = _identifiers(Config.preferred(legacy, PREFERENCES, "order", DEFAULT_ORDER))
    for id: String in DEFAULT_ORDER + _cards.keys():
        if id not in _order: _order.append(id)
    for id: String in _cards: show_card(id, _offered[id])
    _refresh_style()
    preferences_changed.emit()


func _identifiers(entries: Variant) -> Array[String]:
    var result: Array[String] = []
    if entries is Array:
        for id in entries:
            if id is String and id.is_valid_ascii_identifier() and id not in result: result.append(id)
    return result


func _save(field: String, value: Variant) -> void:
    if Config.prefers_file(PREFERENCES, field): return
    if field == "order":
        # Keep previous profiles and older clients on the same order key.
        _ui.db.settings.hud_widget_order = _order.duplicate()
    else:
        if not _ui.db.settings.get("hud_widgets") is Dictionary: _ui.db.settings.hud_widgets = {}
        _ui.db.settings.hud_widgets[field] = value
    if not _ui.db.persist("settings", _ui.db.settings):
        _ui.app.toast(L10n.text("Widget changes apply to this session only. Couldn’t save settings."), "help")
    preferences_changed.emit()


func set_width(value: int, commit := true) -> void:
    if Config.prefers_file(PREFERENCES, "width_px"): return
    width_px = clampi(value, WIDTH_LIMITS.x, WIDTH_LIMITS.y)
    reflow()
    if commit: _save("width_px", width_px)


func set_style(on: bool) -> void:
    if Config.prefers_file(PREFERENCES, "game_style"): return
    game_style = on
    _refresh_style()
    _save("game_style", game_style)


func set_enabled(on: bool) -> void:
    if Config.prefers_file(PREFERENCES, "show_widgets"): return
    show_widgets = on
    reflow()
    _save("show_widgets", show_widgets)


func set_hidden_card(id: String, hide_card: bool) -> void:
    if Config.prefers_file(PREFERENCES, "hidden") or not _cards.has(id): return
    hidden_ids.erase(id)
    if hide_card: hidden_ids.append(id)
    show_card(id, _offered[id])
    reflow()
    _save("hidden", hidden_ids.duplicate())


func _skin(id: String) -> void:
    if id in ["printer", "watch", "tailscale"]: return # These cards bind their own artwork and surface roles.
    var card := _cards[id]
    if game_style:
        U.style_button(card,U.FACE,U.INK,U.R_GROUP,0,U.CLEAR,true,null,0,"button.widget")
    elif id == "clock":
        U.style_button(card, U.CLEAR, &"hud_widgets.ink", U.R_CARD)
        for state in ["normal","hover","pressed","hover_pressed","disabled"]:
            card.add_theme_stylebox_override(state, U.plate(U.CLEAR, U.R_CARD))
    else:
        var surface := U.config_color("ui.watch", "clock_background", &"watch.clock_background")
        U.style_button(card, surface, &"hud_widgets.ink", U.R_FRAME)
        card.add_theme_stylebox_override("hover", U.plate(&"watch.clock_hover_background", U.R_FRAME))
    if id == "clock" and is_instance_valid(_time):
        var text := U.INK if game_style else &"hud_widgets.ink"
        for label: Label in [_ui.stamp, _ui.date, _local_weather, _project]:
            U.font_color(label, text)
            U.over_world(label, 0 if game_style else U.SELECT)
        U.inset_x(_time, U.LG if game_style else U.XS, U.LG if game_style else U.XS)


func _refresh_style() -> void:
    for id: String in _cards: _skin(id)
    presentation_changed.emit()
    reflow()


func _interface_changed() -> void:
    var compact_recipe := U.Interface.compact_hud()
    if compact_recipe != _recipe_compact:
        _recipe_compact = compact_recipe
        _read_preferences()
    else:
        _refresh_style()


func _visible_ids() -> Array[String]:
    return _order.filter(func(id: String): return _cards.has(id) and _cards[id].visible)


func _watch_controls(control: Control) -> void:
    control.mouse_entered.connect(_update_controls, CONNECT_DEFERRED)
    control.mouse_exited.connect(_update_controls, CONNECT_DEFERRED)
    control.focus_entered.connect(_update_controls, CONNECT_DEFERRED)
    control.focus_exited.connect(_update_controls, CONNECT_DEFERRED)
    control.child_entered_tree.connect(_watch_tooltip)


func _watch_tooltip(child: Node) -> void:
    # Godot adds its tooltip to the owner, then sets the final size before showing it.
    if child is PopupPanel and child.theme_type_variation == &"TooltipPanel":
        child.visibility_changed.connect(_place_tooltip.bind(child), CONNECT_ONE_SHOT)


func _place_tooltip(tip: PopupPanel) -> void:
    if not tip.visible or not tip.is_embedded(): return
    # Leave the whole route from a card to Collapse and the resize strip clear.
    var gap := U.px(U.SM)
    var bounds := get_viewport_rect().grow(-gap)
    var column := get_global_transform_with_canvas() * Rect2(Vector2.ZERO, size)
    var owner_control := tip.get_parent() as Control
    var anchor := owner_control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, owner_control.size)
    var above := column.position.y - (_toggle.size.y if not _collapsed else 0.) - gap - tip.size.y
    var beside := column.end.x + (_edge.size.x if _edge.visible else 0.) + gap
    var at := Vector2(anchor.get_center().x - tip.size.x * .5, above)
    if (anchor.position.y > column.position.y or above < bounds.position.y) and beside + tip.size.x <= bounds.end.x:
        at = Vector2(beside, anchor.get_center().y - tip.size.y * .5)
    tip.position = Vector2i(at.clamp(bounds.position, bounds.end - Vector2(tip.size)).round())


func _update_controls() -> void:
    if not is_inside_tree(): return
    var over := get_viewport().gui_get_hovered_control()
    var focus := get_viewport().gui_get_focus_owner()
    var reveal := _dragged.is_empty() and (
        over == self or (over and is_ancestor_of(over)) or (focus and is_ancestor_of(focus)))
    _edge.update_hover(reveal and not _collapsed)
    var target := 1. if reveal and not _collapsed else 0.
    if target == _toggle_alpha: return
    _toggle_alpha = target
    if _toggle_fade: _toggle_fade.kill()
    _toggle_fade = U.motion(_toggle, func(alpha: float): _toggle.modulate.a = alpha,
        _toggle.modulate.a, target, .12, U.QUINT)


func _toggle_widgets() -> void:
    var focused := (_restore if _collapsed else _toggle).has_focus()
    _collapsed = not _collapsed
    if _transition: _transition.kill()
    if not _dragged.is_empty(): _clear_drag()
    _set_interactive(_stack, not _collapsed)
    _set_interactive(_restore, _collapsed)
    _toggle.visible = not _collapsed
    if _collapsed: _edge.hide()
    reflow()
    if focused: (_restore if _collapsed else _toggle).grab_focus()
    _transition = U.motion(self, _set_expansion, _expansion, 0. if _collapsed else 1., .24, U.QUART)
    _update_controls()


func _set_interactive(control: Control, on: bool) -> void:
    control.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED if on else Control.MOUSE_BEHAVIOR_DISABLED
    control.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if on else Control.FOCUS_BEHAVIOR_DISABLED


func _set_expansion(value: float) -> void:
    _expansion = value
    # Keep both states anchored to the same bottom edge while the layout changes.
    _stack.position.y = size.y - _stack.size.y + (1. - value) * U.px(U.SM)
    _stack.modulate.a = value
    _stack.visible = value > 0. or not _collapsed
    _restore.modulate.a = 1. - value
    _restore.visible = value < 1. or _collapsed


func available_ids() -> Array[String]:
    return _order.filter(func(id: String): return _cards.has(id))


func caption(id: String) -> String:
    return _captions.get(id, id)


func _fit_clock() -> void:
    var small := actual_width < U.px(U.PICKER)
    var tiny := compact or small
    _clock_info.visible = not compact and actual_width >= U.px(U.WIDGET_ILLUSTRATED_WIDTH) + U.px(U.TOOL)
    U.type_size(_ui.stamp, U.TITLE if tiny else U.CLOCK)
    U.type_size(_ui.date, U.CAPTION if tiny else U.LEAD)
    _ui.badge_clock.visible = _ui.stamp.get_combined_minimum_size().x + U.px(U.SECTION) + U.px(U.ICON_XL) < actual_width
    if _clock_info.visible:
        _project.text = _ui.db.project().name
        _local_weather.text = L10n.weather(str(_ui.app.stage.weather.mode).capitalize())


func reflow() -> void:
    if _laying_out or not is_inside_tree() or not is_instance_valid(_ui.clock): return
    _laying_out = true
    var shown := _visible_ids()
    if not _dragged.is_empty() and (not show_widgets or _dragged not in shown): _clear_drag()
    var previous := get_rect()
    var changed := visible != (show_widgets and not shown.is_empty())
    visible = show_widgets and not shown.is_empty()
    if visible:
        var bounds: Rect2 = _ui.widget_space()
        _ui._size_shortcut(_restore, false)
        _restore.reset_size()
        _toggle.reset_size()
        if _collapsed:
            size = _restore.size
            position = Vector2(bounds.position.x, bounds.end.y - size.y)
        else:
            _layout_stack(shown, bounds)
        _restore.position = Vector2(0., size.y - _restore.size.y)
        _set_expansion(_expansion)
        changed = changed or get_rect() != previous
    if changed: _ui.shortcuts.relayout.call_deferred()
    _laying_out = false


func _gap(small: bool) -> int:
    return U.scaled(_ui.hud_gap("widget_gap_px",U.SNUG if small else U.GAP),"spacing")


func _layout_stack(shown: Array[String], bounds: Rect2) -> void:
    var maximum := mini(WIDTH_LIMITS.y, int(bounds.size.x) - U.px(U.ICON_MD))
    var width := maxi(1, mini(width_px, maximum))
    var wanted := _gap(false) * (shown.size() - 1)
    for id in shown:
        if _heights.has(id):
            wanted += int(_heights[id].call(width, false))
            continue
        match id:
            "clock": wanted += U.px(U.TILE_SM)
            _: wanted += U.px(U.WIDGET_HEIGHT)
    var small := _recipe_compact or wanted + _toggle.size.y > bounds.size.y
    var resized_cards := width != actual_width or small != compact
    actual_width = width
    compact = small
    if resized_cards: presentation_changed.emit()
    _fit_clock()
    var gap := _gap(compact)
    var height := gap * (shown.size() - 1)
    for id in shown:
        var card := _cards[id]
        var h := U.px(U.HERO) if compact else U.px(U.WIDGET_HEIGHT)
        if _heights.has(id): h = int(_heights[id].call(actual_width, compact))
        elif id == "clock":
            var content := ceili(_time.get_combined_minimum_size().y)
            if game_style: content += 2 * U.px(U.SM)
            h = maxi(U.px(U.HERO) if compact else U.px(U.ROW_LG), content)
        card.size = Vector2(actual_width, h)
        height += ceili(card.size.y)
    size = Vector2(actual_width, height)
    _stack.size = size
    position = Vector2(bounds.position.x, bounds.end.y - height)
    _toggle.position = Vector2(maxf(0., actual_width - _toggle.size.x), -_toggle.size.y)
    _edge.fit(maximum)
    _place(shown, gap, false)


func _stop_slide(id: String) -> void:
    if _slides.has(id):
        _slides[id].kill()
        _slides.erase(id)


func _place(shown: Array[String], gap: int, animate: bool) -> void:
    if _dragged in shown:
        shown = shown.duplicate()
        shown.erase(_dragged)
        shown.insert(clampi(_slot,0,shown.size()), _dragged)
    var y := 0.
    for id in shown:
        var card := _cards[id]
        var target := Vector2(0, y)
        y += card.size.y + gap
        if id == _dragged:
            _ghost = Rect2(target, card.size)
            queue_redraw()
            continue
        if not animate and _destinations.get(id) == target and _slides.has(id) and _slides[id].is_running():
            continue
        _destinations[id] = target
        _stop_slide(id)
        if animate and card.position != target:
            var slide := U.motion(card, card.set_position, card.position, target, .175, U.QUINT)
            if slide: _slides[id] = slide
        else:
            card.position = target


func _move(id: String, destination: int, include_inactive := false) -> void:
    if Config.prefers_file(PREFERENCES, "order"): return
    var shown := available_ids() if include_inactive else _visible_ids()
    var from := shown.find(id)
    if from < 0: return
    var to := clampi(destination, 0, shown.size() - 1)
    if from != to:
        shown.remove_at(from)
        shown.insert(to, id)
        var index := 0
        for i in _order.size():
            if _order[i] in shown:
                _order[i] = shown[index]
                index += 1
        _save("order", _order)
    _place(_visible_ids(), _gap(compact), true)


func _card_input(event: InputEvent, id: String, card: Button) -> void:
    if AppKeys.context_event(event):
        _ui.app.open("hud_shortcuts", {"corner":"widgets"})
        card.accept_event()
        return
    if not (event is InputEventKey and event.pressed and event.alt_pressed): return
    if event.keycode not in [KEY_UP, KEY_DOWN]: return
    var from := _visible_ids().find(id)
    _move(id, from + (-1 if event.keycode == KEY_UP else 1))
    card.accept_event()


func _accept_drops(control: Control, start := Callable()) -> void:
    control.set_drag_forwarding(start, _can_drop, _drop)


func _drag(at: Vector2, id: String) -> Variant:
    var shown := _visible_ids()
    if Config.prefers_file(PREFERENCES, "order") or shown.size() < 2 or id not in shown: return null
    _centers.clear()
    for key in shown: _centers.append(_cards[key].get_rect().get_center().y)
    _dragged = id
    _update_controls()
    _slot = shown.find(id)
    _grab = at
    var card := _cards[id]
    _cursor = card.position + _grab
    _stop_slide(id)
    _ghost = card.get_rect()
    card.z_index = 1
    card.mouse_default_cursor_shape = Control.CURSOR_DRAG
    set_process_input(true)
    queue_redraw()
    return {"wearable_widget": id}


func _input(event: InputEvent) -> void:
    if _dragged.is_empty() or not event is InputEventMouse: return
    # Use the event's viewport position throughout. A moving card is not a
    # stable coordinate space, and a virtual pointer can differ from the OS.
    _cursor = get_global_transform_with_canvas().affine_inverse() * event.position
    if not is_visible_in_tree() or _dragged not in _visible_ids():
        _clear_drag()
        reflow()
        return
    var card := _cards[_dragged]
    card.position = _cursor - _grab
    var slot := _drop_slot(card.get_rect().get_center().y)
    if slot != _slot:
        _slot = slot
        _place(_visible_ids(), _gap(compact), true)


func _drop_slot(y: float) -> int:
    # Original centers remain fixed while the other cards animate out of the way.
    var slot := 0
    for i in range(1, _centers.size()):
        var midpoint := (_centers[i-1] + _centers[i]) * .5
        if y > midpoint + (-U.px(U.XS) if i <= _slot else U.px(U.XS)): slot += 1
    return slot


func _can_drop(_at: Vector2, data: Variant) -> bool:
    if not data is Dictionary or data.get("wearable_widget") != _dragged or _dragged.is_empty(): return false
    if Config.prefers_file(PREFERENCES, "order"): return false
    return Rect2(Vector2.ZERO, size).grow(U.px(U.GUTTER)).has_point(_cursor)


func _drop(at: Vector2, data: Variant) -> void:
    if not _can_drop(at, data): return
    var id := _dragged
    var slot := _drop_slot(_cursor.y - _grab.y + _cards[id].size.y * .5)
    _clear_drag()
    _move(id, slot)


func _clear_drag() -> void:
    if _cards.has(_dragged):
        _cards[_dragged].z_index = 0
        _cards[_dragged].mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    _dragged = ""
    _update_controls()
    _slot = -1
    set_process_input(false)
    queue_redraw()


func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAG_END and not _dragged.is_empty():
        _clear_drag()
        _place(_visible_ids(), _gap(compact), true)


func _draw() -> void:
    if _dragged.is_empty(): return
    var radius := minf(U.px(U.R_GROUP),_ghost.size.y * .5)
    var dash := U.px(U.SM)
    var stroke := U.px(U.FOCUS)
    var ink := U.color(&"hud_widgets.ink")
    draw_style_box(U.plate(U.alpha(&"watch.clock_background",.34),U.R_GROUP,0,0,0,
        &"hud_widgets.drop",U.FOCUS,false),_ghost)
    var center := _ghost.get_center()
    var inset := _ghost.size * .5 - Vector2.ONE * radius
    for i in 4:
        var axis := Vector2.RIGHT.rotated(i * PI * .5)
        var side := Vector2.DOWN.rotated(i * PI * .5)
        var corner := center + (axis + side) * inset
        var from := corner + axis * radius
        draw_dashed_line(from,from - side * inset * 2.,ink,stroke,dash,true,true)
        draw_arc(corner,radius,i * PI * .5,(i+1) * PI * .5,16,ink,stroke,true)
