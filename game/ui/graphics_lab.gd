extends Control
## Only the sheet receives pointer input. The island keeps running behind it.
const U := preload("res://ui/paint.gd")
const Effects := preload("res://world/graphics_effects.gd")

signal close_requested
signal values_changed(overrides: Dictionary)
signal compare_changed(show_preset: bool)

class EffectRow:
    var toggle: Button
    var slider: HSlider
    var percent: Label
    var reset: Button
    var detail: Label
    var hint: String

var _app
var _panel: PanelContainer
var _group: OptionButton
var _stats: Label
var _status: Label
var _scroll: ScrollContainer
var _cards: VBoxContainer
var _compare: Button
var _reset: Button
var _rows: Dictionary[String, EffectRow] = {}
var _saved := {}
var _defaults := {}
var _last_on := {}
var _comparing := false
var _timer := 0.
var _dragging := false
var _moved := false
var _grab := Vector2.ZERO


func setup(app) -> void:
    _app = app
    name = "GraphicsLab"
    mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(self)
    _panel = U.sheet(self,U.PAPER,U.R_GROUP,U.LG,U.LG)
    _panel.name = "GraphicsLabPanel"
    _panel.mouse_filter = MOUSE_FILTER_STOP
    _panel.mouse_force_pass_scroll_events = false
    var body := U.col(_panel,U.GAP)
    var header := U.row(body,U.SM)
    header.name = "GraphicsLabHeader"
    header.mouse_filter = MOUSE_FILTER_STOP
    header.mouse_default_cursor_shape = CURSOR_MOVE
    header.gui_input.connect(_drag_header)
    U.glyph(header,"grip",U.ICON,U.SOFT)
    U.wrap(U.txt(header,L10n.text("Graphics lab"),U.HEADING,U.HEADING_INK,U.HEAVY))
    var shortcut: String = app.ui.key_hint("graphics_lab","F7")
    if shortcut: U.key(header,shortcut,U.FRAME_RIM,U.KEYCAP)
    U.round_btn(header,"close",L10n.text("Close Graphics lab"),close_requested.emit,U.COMPACT).name = "CloseGraphicsLab"
    _stats = U.wrap(U.txt(body,"",U.SMALL,U.SOFT))
    _stats.name = "GraphicsFrameTime"
    U.interface_text(_stats)
    var toolbar := U.row(body,U.SM)
    _group = U.dropdown(toolbar,L10n.text("Effect group"))
    _group.name = "GraphicsLabGroup"
    for group: String in Effects.groups(): _group.add_item(L10n.text(group))
    _group.item_selected.connect(_show_group)
    _status = U.wrap(U.txt(toolbar,"",U.SMALL,U.HEADING_INK,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT))
    _status.name = "GraphicsLabStatus"
    _scroll = U.scroll(body)
    _scroll.name = "GraphicsLabScroll"
    _cards = U.col(_scroll,U.GAP)
    U.stretch(_cards)
    var actions := U.row(body,U.GAP)
    _compare = U.primary(actions,L10n.text("Compare"),_toggle_comparison,"eye",U.COMPACT)
    _compare.name = "GraphicsCompare"
    U.reserve_labels(_compare,[L10n.text("Compare"),L10n.text("Resume")])
    U.stretch(_compare)
    _reset = U.secondary(actions,L10n.text("Reset"),_restore,"reload",U.COMPACT)
    _reset.name = "GraphicsReset"
    _reset.tooltip_text = L10n.text("Reset all groups to your preset")
    _reset.accessibility_description = _reset.tooltip_text
    U.stretch(_reset)
    _show_group(0)
    resized.connect(_fit)
    _panel.minimum_size_changed.connect(_fit,CONNECT_DEFERRED)
    U.watch_palette(self,_fit)
    _fit()
    _group.grab_focus()


func _show_group(index: int) -> void:
    _group.select(index)
    var group: String = Effects.groups()[index]
    _rows.clear()
    U.clear(_cards)
    for entry: Dictionary in Effects.entries():
        if entry.group == group: _add_row(entry)
    _scroll.scroll_vertical = 0
    refresh()


func _add_row(entry: Dictionary) -> void:
    var id: String = entry.id
    var title := L10n.text(entry.label)
    var amount := L10n.text(entry.amount)
    var row := EffectRow.new()
    _rows[id] = row
    var card := U.sheet(_cards,U.WHITE,U.R_CONTROL,U.MD,U.SM)
    card.mouse_filter = MOUSE_FILTER_IGNORE
    var body := U.col(card,U.XS)
    var top := U.row(body,U.SM)
    U.wrap(U.txt(top,title,U.BODY,U.INK,U.HEAVY)).name = "GraphicsLabel_" + id
    row.toggle = U.toggle(top,title,false,_toggle.bind(id))
    row.toggle.name = "GraphicsToggle_" + id
    row.hint = L10n.text(entry.hint)
    row.detail = U.wrap(U.txt(body,row.hint,U.CAPTION,U.SOFT,U.REGULAR))
    row.detail.name = "GraphicsHint_" + id
    var line := U.row(body,U.SM)
    U.wrap(U.txt(line,amount,U.CAPTION,U.SOFT))
    row.slider = HSlider.new()
    row.slider.name = "GraphicsSlider_" + id
    row.slider.min_value = 0.
    row.slider.max_value = 100.
    row.slider.step = 1.
    row.slider.scrollable = false
    row.slider.accessibility_name = title + " · " + amount + L10n.text(", percent")
    row.slider.size_flags_stretch_ratio = 2.
    U.stretch(row.slider)
    U.min_height(row.slider,U.DENSE)
    U.style_slider(row.slider)
    line.add_child(row.slider)
    row.slider.value_changed.connect(_set_value.bind(id))
    row.percent = U.txt(line,"",U.SMALL,U.HEADING_INK,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT)
    U.interface_text(row.percent)
    U.min_width(row.percent,U.LARGE)
    row.reset = U.round_btn(line,"reload",L10n.text("Reset %s to preset") % title,_restore.bind(id),U.DENSE)
    row.reset.name = "GraphicsReset_" + id


func refresh() -> void:
    _saved = Effects.saved(_app.db.settings)
    _defaults = Effects.defaults(_app.stage)
    var changes := 0
    for id: String in _saved:
        if not Effects.managed(id): changes += 1
    if _comparing and not changes:
        _comparing = false
        compare_changed.emit(false)
    var values := Effects.values({} if _comparing else _app.db.settings)
    for id: String in _rows:
        var row := _rows[id]
        var value: int = values.get(id,_defaults[id])
        var reason := Effects.unavailable(_app.stage,id)
        row.detail.text = reason if reason else row.hint
        row.toggle.accessibility_description = row.detail.text
        row.slider.accessibility_description = row.detail.text
        row.toggle.disabled = _comparing or not reason.is_empty()
        row.slider.editable = not row.toggle.disabled
        row.slider.focus_mode = FOCUS_ALL if row.slider.editable else FOCUS_NONE
        _paint_value(id,value)
        row.reset.disabled = _comparing or not _saved.has(id) or Effects.managed(id)
    _compare.disabled = not changes
    _reset.disabled = _comparing or not changes
    _status.text = L10n.text("Custom · %d") % changes if changes else L10n.text("Preset")
    if _comparing: _status.text = L10n.text("Comparing")
    _compare.text = L10n.text("Resume") if _comparing else L10n.text("Compare")
    _compare.tooltip_text = (L10n.text("Return to your changes") if _comparing
        else L10n.text("Preview your preset without losing your changes"))
    _compare.accessibility_description = _compare.tooltip_text


func _paint_value(id: String, value: int) -> void:
    var row := _rows[id]
    if value > 0 and not _comparing: _last_on[id] = value
    U.set_toggle(row.toggle,value > 0)
    row.slider.set_value_no_signal(value)
    row.percent.text = "%d%%" % value


func _toggle_comparison() -> void:
    _comparing = not _comparing
    compare_changed.emit(_comparing)
    refresh()


func _toggle(id: String) -> void:
    var value := roundi(_rows[id].slider.value)
    var initial: int = _defaults[id]
    _set_value(0 if value else _last_on.get(id,initial if initial else 50),id)


func _set_value(amount: float, id: String) -> void:
    if not _rows[id].slider.editable: return
    var value := roundi(amount)
    var first := not _saved.has(id)
    _saved[id] = value
    values_changed.emit(_saved.duplicate())
    # The first change enables Compare and Reset. Later drag samples only
    # move this effect's controls and leave the scroll position intact.
    if first: refresh()
    else: _paint_value(id,value)


func _restore(only := "") -> void:
    if _comparing: return
    var overrides := _saved.duplicate()
    for id: String in _saved:
        if (not only or only == id) and not Effects.managed(id):
            overrides.erase(id)
            _last_on.erase(id)
    if only and not _rows[only].toggle.disabled: _rows[only].toggle.grab_focus()
    else: _group.grab_focus()
    values_changed.emit(overrides)
    refresh()


func _process(delta: float) -> void:
    _timer -= delta
    if _timer > 0.: return
    _timer = .5
    if get_viewport().disable_3d:
        _stats.text = L10n.text("3D rendering paused in Work Focus")
        return
    var fps: int = _app.world_rendering.frames_per_second()
    _stats.text = L10n.text("%d FPS     %.1f ms/frame") % [fps,1000./fps] if fps > 0 else L10n.text("Measuring frame rate…")


func _fit() -> void:
    var margin := Vector2.ONE * U.px(U.LG)
    var preferred := Vector2(U.px(U.LIMIT) + U.px(U.SHORT),U.px(U.BOOK_HEIGHT))
    _panel.size = preferred.min(size - 2. * margin)
    var edge := (size - _panel.size - margin).max(margin)
    _panel.position = _panel.position.clamp(margin,edge) if _moved else Vector2(edge.x,margin.y)


func _drag_header(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _dragging = event.pressed
        _grab = event.position
    elif event is InputEventMouseMotion and _dragging:
        if not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            _dragging = false
            return
        _moved = true
        _panel.position = (_panel.position + event.position - _grab).round()
        _fit()


func contains_point(canvas_position: Vector2) -> bool:
    return _panel.get_global_rect().has_point(canvas_position)


func has_control_focus() -> bool:
    var focus := get_viewport().gui_get_focus_owner()
    return focus != null and _panel.is_ancestor_of(focus)


func dropdown_open() -> bool:
    return _group.get_popup().visible


func _input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and not contains_point(event.position):
        if has_control_focus(): get_viewport().gui_get_focus_owner().release_focus()
