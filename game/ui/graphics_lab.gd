extends Control
## One editor for the Settings book and the floating live preview. Both read
## the same preferences. Only the current group or tuning page is mounted.
const U := preload("res://ui/paint.gd")
const Effects := preload("res://world/graphics_effects.gd")
const Book := preload("res://ui/menu_book.gd")
const Layout := preload("res://ui/menu_layout.gd")

signal close_requested
signal values_changed(overrides: Dictionary)
signal compare_changed(show_preset: bool)

class EffectRow:
    var title: String
    var card: PanelContainer
    var details: Button
    var toggle: Button
    var slider: HSlider
    var percent: Label
    var reset: Button
    var detail: Label
    var hint: String

var _app
var _book: Book
var _selection: Dictionary
var _panel: PanelContainer
var _group: OptionButton
var _back: Button
var _group_title: Label
var _effect := ""
var _group_scroll := 0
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


func setup_settings(app, book: Book, selection: Dictionary) -> void:
    _app = app
    _book = book
    mouse_filter = MOUSE_FILTER_IGNORE
    set_process(false)
    _toolbar(book.toolbar())
    _scroll = book.scroll
    _cards = U.col(book.scroll_page(),U.GAP)
    var actions := Layout.decisions(book.footer())
    _reset_action(actions,U.TOOL)
    var preview := U.primary(actions,L10n.text("Live preview"),app.open_graphics_lab,"eye",U.TOOL)
    preview.name = "GraphicsLivePreview"
    var shortcut: String = app.ui.key_hint("graphics_lab","F7")
    if shortcut:
        preview.tooltip_text = L10n.text("Shortcut  %s") % shortcut
        preview.accessibility_description = preview.tooltip_text
    app.applied_settings.connect(refresh)
    app.stage.regenerated.connect(refresh)
    get_viewport().size_changed.connect(refresh)
    _open_selection(selection)


func setup(app, selection := {}) -> void:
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
    U.wrap(U.txt(header,L10n.text("Visual effects"),U.HEADING,U.HEADING_INK,U.HEAVY))
    var shortcut: String = app.ui.key_hint("graphics_lab","F7")
    if shortcut: U.key(header,shortcut,U.FRAME_RIM,U.KEYCAP)
    U.round_btn(header,"settings",L10n.text("Visual effects settings"),_open_settings,U.COMPACT).name = "GraphicsSettings"
    U.round_btn(header,"close",L10n.text("Close visual effects"),close_requested.emit,U.COMPACT).name = "CloseGraphicsLab"
    _stats = U.wrap(U.txt(body,"",U.SMALL,U.SOFT))
    _stats.name = "GraphicsFrameTime"
    U.interface_text(_stats)
    _toolbar(U.row(body,U.SM))
    _scroll = U.scroll(body)
    _scroll.name = "GraphicsLabScroll"
    _cards = U.col(_scroll,U.GAP)
    U.stretch(_cards)
    var actions := U.row(body,U.GAP)
    _compare = U.primary(actions,L10n.text("Compare"),_toggle_comparison,"eye",U.COMPACT)
    _compare.name = "GraphicsCompare"
    U.reserve_labels(_compare,[L10n.text("Compare"),L10n.text("Resume")])
    U.stretch(_compare)
    _reset_action(actions,U.COMPACT)
    U.stretch(_reset)
    _open_selection(selection)
    resized.connect(_fit)
    _panel.minimum_size_changed.connect(_fit,CONNECT_DEFERRED)
    U.watch_palette(self,_fit)
    _fit()


func _toolbar(toolbar: HBoxContainer) -> void:
    _group = U.dropdown(toolbar,L10n.text("Effect group"))
    _group.name = "GraphicsLabGroup"
    for group: String in Effects.groups(): _group.add_item(L10n.text(group))
    _group.item_selected.connect(_show_group)
    if _book:
        _back = _book.back_button
    else:
        _back = U.round_btn(toolbar,"left",L10n.text("Back to effects"),_back_to_group,U.COMPACT)
        _back.name = "GraphicsDetailsBack"
    _group_title = U.wrap(U.txt(toolbar,"",U.BODY,U.INK,U.HEAVY))
    _group_title.size_flags_stretch_ratio = 2.
    _status = U.wrap(U.txt(toolbar,"",U.SMALL,U.HEADING_INK,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT))
    _status.name = "GraphicsLabStatus"


func _reset_action(actions: Control, height: StringName) -> void:
    _reset = U.secondary(actions,L10n.text("Reset"),_restore,"reload",height)
    _reset.name = "GraphicsReset"
    _reset.tooltip_text = L10n.text("Reset all groups to your preset")
    _reset.accessibility_description = _reset.tooltip_text


func _open_settings() -> void:
    _app.open("visual_effects",_selection)


func _open_selection(selection: Dictionary) -> void:
    _selection = selection
    _last_on = selection.get("last_on",{})
    _selection.last_on = _last_on
    var id: String = selection.get("effect","")
    if id:
        for entry: Dictionary in Effects.entries():
            if entry.id == id:
                _group.select(Effects.groups().find(entry.group))
                _tune(entry)
                return
    _show_group(maxi(0,Effects.groups().find(selection.get("group",""))))
    _group.grab_focus()


func _show_group(index: int) -> void:
    _group.select(index)
    var group: String = Effects.groups()[index]
    _begin_page("",L10n.text("Visual effects"))
    for entry: Dictionary in Effects.entries():
        if entry.group == group: _add_row(entry)
    refresh()


func _begin_page(id: String, title: String) -> void:
    _effect = id
    _selection.group = Effects.groups()[_group.selected]
    _selection.effect = id
    _group.visible = id.is_empty()
    if _book:
        if id: _book.local_parent(L10n.text("Visual effects"),_back_to_group)
        else: _book.local_parent()
        _book.select("graphics",title)
    else:
        _back.visible = not _group.visible
    _group_title.visible = not _group.visible
    _group_title.text = _group.text
    _rows.clear()
    U.clear(_cards)
    _scroll.scroll_vertical = 0


func _tune(entry: Dictionary) -> void:
    _group_scroll = _scroll.scroll_vertical
    _begin_page(entry.id,L10n.text(entry.label))
    _add_row(entry)
    for option: Dictionary in Effects.tuning(entry.id):
        _add_row(option,true)
    refresh()
    var toggle := _rows[_effect].toggle
    if _book and not toggle.disabled: toggle.grab_focus()
    else: _back.grab_focus()


func _back_to_group() -> void:
    var id := _effect
    _show_group(_group.selected)
    var origin := _rows[id].details
    var card := _rows[id].card
    origin.grab_focus()
    # The list's full extent is available after the cards have been laid out.
    await get_tree().process_frame
    if is_instance_valid(origin) and origin.has_focus():
        _scroll.scroll_vertical = _group_scroll
        # Wait for that scroll to move the cards before checking visibility.
        # The panel may have changed size while the detail page was open.
        await get_tree().process_frame
        if is_instance_valid(origin) and origin.has_focus():
            _scroll.ensure_control_visible(card)


func _add_row(entry: Dictionary, tuning := false) -> void:
    var id: String = entry.id
    var title := L10n.text(entry.label)
    var row := EffectRow.new()
    row.title = title
    _rows[id] = row
    row.card = U.sheet(_cards,U.WHITE,U.R_CONTROL,U.MD,U.SM)
    row.card.mouse_filter = MOUSE_FILTER_IGNORE
    var body := U.col(row.card,U.XS)
    var top := U.row(body,U.SM)
    # Settings has room to keep the caption with its title. On a detail
    # page the book already names the effect, so head its row with the unit.
    var labels := U.stretch(U.col(top,U.XXS,BoxContainer.ALIGNMENT_CENTER)) if _book else top
    var amount := "" if tuning else L10n.text(entry.amount)
    var master: bool = _book != null and id == _effect
    U.wrap(U.txt(labels,amount if master else title,U.BODY,U.INK,U.HEAVY)).name = "GraphicsLabel_" + id
    if _effect.is_empty():
        row.details = U.round_btn(top,"sliders",L10n.text("Tune %s") % title,_tune.bind(entry),U.COMPACT)
        row.details.name = "GraphicsDetails_" + id
    if not tuning:
        row.toggle = U.toggle(top,title,false,_toggle.bind(id),true)
        row.toggle.name = "GraphicsToggle_" + id
    row.hint = L10n.text(entry.hint)
    row.detail = U.wrap(U.txt(labels if _book else body,row.hint,U.CAPTION,U.SOFT,U.REGULAR))
    row.detail.name = "GraphicsHint_" + id
    var line := U.row(body,U.SM)
    var slider_name := title
    if not tuning:
        if not master: U.wrap(U.txt(line,amount,U.CAPTION,U.SOFT))
        slider_name += " · " + amount
    row.slider = HSlider.new()
    row.slider.name = "GraphicsSlider_" + id
    row.slider.min_value = 0.
    row.slider.max_value = 100.
    row.slider.step = 1.
    row.slider.scrollable = false
    row.slider.accessibility_name = slider_name + L10n.text(", percent")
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


func _set_disabled(button: Button, disabled: bool) -> void:
    if disabled and button.has_focus():
        (_back if _effect else _group).grab_focus()
    button.disabled = disabled
    button.focus_mode = FOCUS_NONE if disabled else FOCUS_ALL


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
    var off: bool = not _effect.is_empty() and values.get(_effect,_defaults[_effect]) == 0
    for id: String in _rows:
        var row := _rows[id]
        var value: int = values.get(id,_defaults[id])
        var reason := Effects.unavailable(_app.stage,id)
        row.detail.text = reason if reason else row.hint
        row.slider.editable = not _comparing and reason.is_empty()
        if row.toggle:
            if id == _effect and off and not reason:
                row.detail.text = L10n.text("Turn on %s to adjust these settings.") % row.title
            row.toggle.accessibility_description = row.detail.text
            _set_disabled(row.toggle,not row.slider.editable)
        elif off:
            row.slider.editable = false
        row.slider.accessibility_description = row.detail.text
        row.slider.focus_mode = FOCUS_ALL if row.slider.editable else FOCUS_NONE
        _paint_value(id,value)
        _set_disabled(row.reset,_comparing or _reset_keys(id).is_empty())
    _set_disabled(_reset,_comparing or not changes)
    _status.text = L10n.text("Custom · %d") % changes if changes else L10n.text("Preset")
    if not _compare: return
    _set_disabled(_compare,not changes)
    if _comparing: _status.text = L10n.text("Comparing")
    _compare.text = L10n.text("Resume") if _comparing else L10n.text("Compare")
    _compare.tooltip_text = (L10n.text("Return to your changes") if _comparing
        else L10n.text("Preview your preset without losing your changes"))
    _compare.accessibility_description = _compare.tooltip_text


func _paint_value(id: String, value: int) -> void:
    var row := _rows[id]
    if row.toggle:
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
    if _saved.get(id) == value: return
    var update_controls: bool = not _saved.has(id) or (id == _effect and (_saved[id] == 0) != (value == 0))
    _saved[id] = value
    values_changed.emit(_saved.duplicate())
    # Only the first change and crossing the master switch's zero point
    # can change the enabled controls. Keep other drag steps local to the row.
    if update_controls: refresh()
    else: _paint_value(id,value)


func _reset_keys(id: String) -> Array[String]:
    var keys: Array[String] = []
    if id.is_empty():
        for key: String in _saved:
            if not Effects.managed(key): keys.append(key)
        return keys
    if _saved.has(id) and not Effects.managed(id): keys.append(id)
    for option: Dictionary in Effects.tuning(id):
        if _saved.has(option.id) and not Effects.managed(option.id): keys.append(option.id)
    return keys


func _restore(only := "") -> void:
    if _comparing: return
    var keys := _reset_keys(only)
    if keys.is_empty(): return
    var overrides := _saved.duplicate()
    for id: String in keys:
        overrides.erase(id)
        _last_on.erase(id)
    var target: Control = _back if _effect else _group
    if only and _rows[only].slider.editable:
        var row := _rows[only]
        target = row.toggle if row.toggle else row.slider
    target.grab_focus()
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
    if _book:
        if _effect and _app.mode == "visual_effects" and event.is_action_pressed("ui_cancel") and not _app.busy:
            _back_to_group()
            _app.consume()
        return
    if event is InputEventMouseButton and event.pressed and not contains_point(event.position):
        if has_control_focus(): get_viewport().gui_get_focus_owner().release_focus()
