extends RefCounted

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Items := preload("res://desktop/dock_items.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const DIVIDER_ROW := Items.DIVIDER + ":"

var options
var _space
var _shown: Array[String] = []
var _hidden: Array[String] = []
var _implicit: Array[String] = []
var _scrolls: Array[ScrollContainer] = []
var _lists: Array[VBoxContainer] = []
var _message: Label
var _reset: Button
var _add_divider: Button
var _indicator: ScrollContainer
var _drop_y := 0.
var _drag_scroll: Timer

func setup(owner) -> void:
    options = owner

func draw(_args: Dictionary) -> void:
    _space = options.app.monitors.workspace
    _clear_indicator()
    _scrolls.clear()
    _lists.clear()
    var box: VBoxContainer = options._page("Customize dock", "Drag items to show, hide or reorder them.", "settings", 840, 715)
    _drag_scroll = Timer.new()
    _drag_scroll.wait_time = .03
    _drag_scroll.timeout.connect(_scroll_while_dragging)
    box.add_child(_drag_scroll)
    var position := U.row(U.sheet(box, U.WHITE, U.R_CONTROL, U.LG, U.GAP))
    var label := U.stretch(U.col(position, 0))
    U.txt(label, "Dock position", U.BODY, U.INK, U.HEAVY)
    U.txt(label, "Live preview at the screen edge", U.CAPTION, U.SOFT, U.REGULAR)
    options._choices(position, "dock_position", ["Top", "Bottom"], _space.dock.EDGES.find(_space.dock.edge), options._pick_dock_position)
    var body := U.row(box)
    U.stretch(body, true)
    _column(body, "On the dock", true)
    _column(body, "Hidden", false)
    var footer := U.row(box, U.GAP)
    _reset = U.button(footer, "Reset items", _restore, U.FOG, U.INK, "undo", U.TOOL)
    _reset.name = "ResetDockItems"
    _message = U.trim(U.txt(footer, "", U.CAPTION, U.SOFT, U.REGULAR))
    U.button(footer, "Done", options.app.back, U.PINE, U.WHITE, "check", U.TOOL).name = "DoneDockSettings"
    refresh()

func _column(parent: Control, title: String, shown: bool) -> void:
    var card := U.stretch(U.sheet(parent, U.WHITE, U.R_CARD, U.MD, U.MD))
    if shown: card.size_flags_stretch_ratio = 1.3
    var column := U.col(card, U.SM)
    var header := U.row(column, U.SM)
    U.stretch(U.txt(header, title, U.LEAD, U.INK, U.HEAVY))
    if shown:
        U.txt(header, "Left to right", U.CAPTION, U.SOFT, U.REGULAR)
        header.custom_minimum_size.y = U.control_size(32)
    else:
        _add_divider = U.button(header, "Divider", func(): _move(Items.DIVIDER, true, _shown.size()),
            U.FOG, U.PINE, "plus", U.DENSE)
        _add_divider.name = "AddDockDivider"
        _add_divider.tooltip_text = "Drag to place a divider, or click to add one at the end."
        _add_divider.accessibility_name = "Add divider"
        _add_divider.set_drag_forwarding(_drag.bind(_add_divider, Items.DIVIDER), Callable(), Callable())
    var scroll := U.scroll(column, 455)
    scroll.name = "ShownDockItems" if shown else "HiddenDockItems"
    scroll.set_drag_forwarding(Callable(), _can_drop.bind(shown), _drop.bind(shown))
    scroll.draw.connect(_draw_indicator.bind(scroll))
    U.watch_draw(scroll)
    scroll.mouse_exited.connect(_leave_lane.bind(scroll))
    _scrolls.append(scroll)
    _lists.append(U.stretch(U.col(scroll, U.XS)) as VBoxContainer)

func _managed() -> bool:
    return Config.prefers_file(_space.dock.SECTION, "items")

func refresh(focus_item := "", focus_action := "") -> void:
    _shown.clear()
    _hidden.assign(Items.CONTROLS.keys())
    _hidden.erase(Items.DIVIDER)
    _implicit.clear()
    var dividers := 0
    for key: String in _space.dock.items:
        if key == Items.DIVIDER:
            # Each divider needs a distinct row while it is being moved.
            _shown.append(DIVIDER_ROW + str(dividers))
            dividers += 1
        elif key.begins_with(Items.HIDDEN_APP):
            _hidden.append(Items.APP + key.trim_prefix(Items.HIDDEN_APP))
        else:
            _shown.append(key)
            _hidden.erase(key)
    for id: int in _space.ids(_space.computer):
        var key: String = Items.APP + _space.feeds.info(id).kind
        if key not in _shown and key not in _hidden and key not in _implicit: _implicit.append(key)
    var fallback := _shown.find(Items.WINDOWS)
    if fallback >= 0:
        for key in _implicit:
            _shown.insert(fallback, key)
            fallback += 1
    else:
        _hidden.append_array(_implicit)
    var managed := _managed()
    _add_divider.disabled = managed
    _reset.disabled = managed or not options.db.settings.has("dock_items")
    _message.text = "Dock items are managed by the game configuration." if managed else "Changes save automatically."
    for index in _lists.size():
        var list := _lists[index]
        var shown := index == 0
        var keys := _shown if shown else _hidden
        U.clear(list)
        if keys.is_empty():
            U.txt(list, "Drop items here", U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
        for i in keys.size():
            var row := _item(list, keys[i], shown, i, keys.size(), managed)
            if focus_action and keys[i] == focus_item:
                var focus := row.find_child(focus_action, true, false) as Button
                if not focus or focus.disabled: focus = row.find_child("ToggleDockItem", true, false) as Button
                if not focus.disabled: focus.grab_focus.call_deferred()

func _item(list: VBoxContainer, key: String, shown: bool, index: int, count: int, managed: bool) -> Control:
    var card := U.sheet(list, U.FOG, U.R_SMALL, U.SM, U.XXS)
    card.name = "DockItem_" + key.replace(":", "_")
    card.mouse_filter = Control.MOUSE_FILTER_PASS
    var label := _name(key)
    var row := U.row(card, U.SNUG)
    if not managed:
        card.mouse_default_cursor_shape = Control.CURSOR_DRAG
        card.set_drag_forwarding(_drag.bind(card, key), _can_drop.bind(shown), _drop.bind(shown))
        U.glyph(row, "move", U.ICON_SM, U.SOFT)
    _icon(row, key)
    U.trim(U.txt(row, label, U.SMALL))
    card.tooltip_text = _hint(key)
    if shown:
        _action(row, "up", "Move " + label + " earlier", "MoveDockItemUp",
            _move.bind(key, true, index - 1, "MoveDockItemUp"), managed or index == 0)
        _action(row, "down", "Move " + label + " later", "MoveDockItemDown",
            _move.bind(key, true, index + 2, "MoveDockItemDown"), managed or index == count - 1)
    var hint := ("Hide " if shown else "Show ") + label
    _action(row, "minus" if shown else "plus", hint, "ToggleDockItem",
        _move.bind(key, not shown, _shown.size(), "ToggleDockItem"), managed)
    return card

func _action(parent: Control, icon: String, hint: String, action_name: String, action: Callable, disabled: bool) -> void:
    var button := U.round_btn(parent, icon, hint, action, U.DENSE, U.WHITE, U.PINE)
    button.name = action_name
    button.disabled = disabled
    button.mouse_filter = Control.MOUSE_FILTER_PASS
    button.accessibility_name = hint
    button.add_theme_stylebox_override("focus", U.plate(U.CLEAR, U.R_CONTROL, 0, 0, 0, U.TEAL, U.FOCUS))

func _name(key: String) -> String:
    return Apps.choice(key.trim_prefix(Items.APP))[1] if key.begins_with(Items.APP) else Items.CONTROLS[_entry(key)][0]

func _icon(parent: Control, key: String) -> void:
    if key.begins_with(Items.APP):
        U.texture(parent, _space.desk.controls._icon(Apps.choice(key.trim_prefix(Items.APP))[2]), U.ICON_MD)
    else:
        U.glyph(parent, Items.CONTROLS[_entry(key)][1], U.ICON_MD, U.PINE)

func _entry(key: String) -> String:
    return Items.DIVIDER if key.begins_with(DIVIDER_ROW) else key

func _hint(key: String) -> String:
    match key:
        Items.WINDOWS: return "Open windows from apps without their own dock position."
        "audio": return "Appears when an app has a sound source."
        "pip": return "Appears during Pip activity or when replies are waiting."
        "watch": return "Appears while wearing the Puffin Watch."
        "focus": return "Appears in Focus mode."
    return _name(key)

func _drag(_at: Vector2, source: Control, key: String) -> Variant:
    if _managed(): return null
    var preview := Control.new()
    var chip := U.sheet(preview, U.PINE, U.R_SMALL, U.GAP, U.SM)
    chip.position = Vector2(12, 10)
    var row := U.row(chip, U.SNUG)
    U.glyph(row, "move", U.ICON_SM, U.WHITE)
    U.txt(row, _name(key), U.SMALL, U.WHITE)
    preview.tree_exiting.connect(_clear_indicator)
    source.set_drag_preview(preview)
    return {"dock_editor": _lists[0].get_instance_id(), "item": key}

func _can_drop(_at: Vector2, data: Variant, shown: bool) -> bool:
    if _managed() or not data is Dictionary or data.get("dock_editor") != _lists[0].get_instance_id():
        return false
    if not shown and (data.item in _hidden or data.item == Items.DIVIDER): return false
    var index := 0 if shown else 1
    var scroll := _scrolls[index]
    var list := _lists[index]
    var count := _shown.size() if shown else _hidden.size()
    var slot := _slot() if shown else 0
    var marker_y := 2.
    if count and shown:
        var row := list.get_child(mini(slot, count - 1)) as Control
        marker_y = list.position.y + row.position.y + (row.size.y + 2. if slot == count else -2.)
    if _indicator != scroll:
        _clear_indicator()
        _indicator = scroll
        _drag_scroll.start()
    _drop_y = clampf(marker_y, 2., scroll.size.y - 2.)
    scroll.queue_redraw()
    return true

func _drop(_at: Vector2, data: Variant, shown: bool) -> void:
    var slot := _slot() if shown else 0
    _move.call_deferred(data.item, shown, slot)

func _pointer_in(control: Control) -> Vector2:
    # The Windows presenter delivers its mouse positions through viewport input.
    return control.get_global_transform().affine_inverse() * options.app._pointer

func _slot() -> int:
    var list := _lists[0]
    var y := _pointer_in(list).y
    for i in _shown.size():
        var row := list.get_child(i) as Control
        if y < row.position.y + row.size.y * .5: return i
    return _shown.size()

func _draw_indicator(scroll: ScrollContainer) -> void:
    if _indicator == scroll: scroll.draw_line(Vector2(3, _drop_y), Vector2(scroll.size.x - 16, _drop_y), U.color(U.TEAL), 3., true)

func _leave_lane(scroll: ScrollContainer) -> void:
    if _indicator == scroll: _clear_indicator()

func _clear_indicator() -> void:
    if is_instance_valid(_indicator): _indicator.queue_redraw()
    _indicator = null
    if is_instance_valid(_drag_scroll): _drag_scroll.stop()

func _scroll_while_dragging() -> void:
    if not is_instance_valid(_indicator): return
    var at := _pointer_in(_indicator)
    if not Rect2(Vector2.ZERO, _indicator.size).has_point(at):
        _clear_indicator()
        return
    var before := _indicator.scroll_vertical
    if at.y < 28.:
        _indicator.scroll_vertical -= 12
    elif at.y > _indicator.size.y - 28.:
        _indicator.scroll_vertical += 12
    if _indicator.scroll_vertical != before:
        _can_drop(at, _indicator.get_viewport().gui_get_drag_data(), _indicator == _scrolls[0])

func _move(key: String, shown: bool, at: int, focus := "") -> void:
    if options.app.mode != "dock_settings" or _managed(): return
    if key == Items.DIVIDER:
        key = DIVIDER_ROW + str(_space.dock.items.count(Items.DIVIDER))
    var entries := _shown.duplicate()
    var from := entries.find(key)
    if from >= 0 and from < at: at -= 1
    entries.erase(key)
    if shown: entries.insert(clampi(at, 0, entries.size()), key)
    if entries == _shown: return

    # Keep the automatic window group when the edit leaves it together.
    var implicit := _implicit.filter(func(item: String): return item in entries)
    var fallback := entries.find(Items.WINDOWS)
    if fallback >= implicit.size() and entries.slice(fallback - implicit.size(), fallback) == implicit:
        for item in implicit: entries.erase(item)
    var hidden: Array[String] = _space.dock.items.filter(func(item: String): return item.begins_with(Items.HIDDEN_APP))
    if key.begins_with(Items.APP):
        var hidden_key := Items.HIDDEN_APP + key.trim_prefix(Items.APP)
        hidden.erase(hidden_key)
        if not shown: hidden.append(hidden_key)
    entries.append_array(hidden)
    var items: Array[String] = []
    var focus_item := key
    var dividers := 0
    for item in entries:
        var entry := _entry(item)
        if entry == Items.DIVIDER:
            if key == item: focus_item = DIVIDER_ROW + str(dividers)
            dividers += 1
        items.append(entry)
    _space.set_dock_items(items)
    refresh(focus_item, focus)
    if focus and not shown and _entry(key) == Items.DIVIDER: _add_divider.grab_focus.call_deferred()

func _restore() -> void:
    _space.set_dock_items(null)
    refresh()
