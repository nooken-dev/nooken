extends RefCounted

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Items := preload("res://desktop/dock_items.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const Layout := preload("res://ui/menu_layout.gd")

var options
var _space
var _shown: Array[String] = []
var _hidden: Array[String] = []
var _implicit: Array[String] = []
var _scrolls: Array[ScrollContainer] = []
var _lists: Array[VBoxContainer] = []
var _message: Label
var _reset: Button
var _add_separator := {}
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
    _add_separator.clear()
    var book = options._book(L10n.text("Customize dock"),"","settings")
    var preferences: bool = book.uses_preferences_layout()
    var box: VBoxContainer = book.body
    U.separation(box, U.XXL if preferences else U.GAP)
    _drag_scroll = Timer.new()
    _drag_scroll.wait_time = .03
    _drag_scroll.timeout.connect(_scroll_while_dragging)
    box.add_child(_drag_scroll)
    var body: Container
    options._dock_choices(box,preferences)
    if preferences: body = Layout.flow(box,U.MD)
    else: body = U.row(box)
    U.stretch(body, true)
    _column(body, L10n.text("On the dock"), true, preferences)
    _column(body, L10n.text("Hidden"), false, preferences)
    var footer: Container = Layout.flow(box,U.GAP) if preferences else U.row(box,U.GAP)
    _reset = U.button(footer, L10n.text("Reset items"), _restore, U.FACE, U.INK, "undo", U.TOOL)
    _reset.name = "ResetDockItems"
    _message = U.trim(U.txt(footer, "", U.CAPTION, U.SOFT, U.REGULAR))
    U.button(footer, L10n.text("Done"), options.app.back, U.ACTIVE, U.ACTIVE_INK, "check", U.TOOL).name = "DoneDockSettings"
    refresh()

func _column(parent: Control, title: String, shown: bool, preferences: bool) -> void:
    var part := "card.preferences" if preferences else "card"
    var card := U.stretch(U.sheet(parent,U.WHITE,U.R_CARD,U.MD,U.MD,0,true,part),true)
    if shown: card.size_flags_stretch_ratio = 1.3
    if preferences: U.min_width(card,U.PICKER)
    var column := U.col(card, U.SM)
    var header: Container = Layout.flow(column,U.SM) if preferences else U.row(column,U.SM)
    U.stretch(U.txt(header,title,U.BODY if preferences else U.LEAD,U.INK,U.HEAVY))
    if shown:
        U.txt(header, L10n.text("Left to right"), U.CAPTION, U.SOFT, U.REGULAR)
        U.min_height(header, U.DENSE)
    else:
        for key: String in Items.SEPARATORS:
            var label := L10n.text(Items.CONTROLS[key][0])
            var button := U.button(header,label,func(): _move(key,true,_shown.size()),
                U.FACE,U.INK,Items.CONTROLS[key][1],U.DENSE)
            button.name = "AddDock" + key.capitalize()
            button.tooltip_text = _hint(key) + L10n.text(" Drag to place it, or click to add it at the end.")
            button.accessibility_name = L10n.text("Add %s") % label
            button.set_drag_forwarding(_drag.bind(button,key),Callable(),Callable())
            _add_separator[key] = button
    var scroll := U.scroll(column)
    if preferences: scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    U.min_height(scroll, U.TILE_LG)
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
    for key in Items.SEPARATORS: _hidden.erase(key)
    _implicit.clear()
    var separators := {}
    for key: String in _space.dock.items:
        if key in Items.SEPARATORS:
            var index: int = separators.get(key,0)
            _shown.append("%s:%d" % [key,index])
            separators[key] = index+1
        elif key.begins_with(Items.HIDDEN_APP):
            _hidden.append(Items.APP + key.trim_prefix(Items.HIDDEN_APP))
        else:
            _shown.append(key)
            _hidden.erase(key)
    for id: int in _space.pages.members():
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
    for button: Button in _add_separator.values(): button.disabled = managed
    _reset.disabled = managed or not options.db.settings.has("dock_items")
    _message.text = L10n.text("Managed by your configuration file.") if managed else L10n.text("Drag to show, hide or reorder.")
    for index in _lists.size():
        var list := _lists[index]
        var shown := index == 0
        var keys := _shown if shown else _hidden
        U.clear(list)
        if keys.is_empty():
            U.txt(list, L10n.text("Drop items here"), U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
        for i in keys.size():
            var row := _item(list, keys[i], shown, i, keys.size(), managed)
            if focus_action and keys[i] == focus_item:
                var focus := row.find_child(focus_action, true, false) as Button
                if not focus or focus.disabled: focus = row.find_child("ToggleDockItem", true, false) as Button
                if not focus.disabled: focus.grab_focus.call_deferred()

func _item(list: VBoxContainer, key: String, shown: bool, index: int, count: int, managed: bool) -> Control:
    var card := U.sheet(list, U.FOG, U.R_SMALL, U.SM, U.XS)
    card.name = "DockItem_" + key.replace(":", "_")
    card.mouse_filter = Control.MOUSE_FILTER_PASS
    var label := _name(key)
    var row := U.row(card, U.SNUG)
    if not managed:
        card.mouse_default_cursor_shape = Control.CURSOR_DRAG
        card.set_drag_forwarding(_drag.bind(card, key), _can_drop.bind(shown), _drop.bind(shown))
    _icon(row, key)
    U.wrap(U.txt(row,label,U.SMALL,U.INK,U.REGULAR))
    card.tooltip_text = _hint(key)
    if shown:
        _action(row, "up", L10n.text("Move ") + label + L10n.text(" earlier"), "MoveDockItemUp",
            _move.bind(key, true, index - 1, "MoveDockItemUp"), managed or index == 0)
        _action(row, "down", L10n.text("Move ") + label + L10n.text(" later"), "MoveDockItemDown",
            _move.bind(key, true, index + 2, "MoveDockItemDown"), managed or index == count - 1)
    var hint := (L10n.text("Hide ") if shown else L10n.text("Show ")) + label
    _action(row, "minus" if shown else "plus", hint, "ToggleDockItem",
        _move.bind(key, not shown, _shown.size(), "ToggleDockItem"), managed)
    return card

func _action(parent: Control, icon: String, hint: String, action_name: String, action: Callable, disabled: bool) -> void:
    var button := U.round_btn(parent, icon, hint, action, U.DENSE, U.FACE, U.INK)
    button.name = action_name
    button.disabled = disabled
    button.mouse_filter = Control.MOUSE_FILTER_PASS
    button.accessibility_name = hint

func _name(key: String) -> String:
    return Apps.choice(key.trim_prefix(Items.APP))[1] if key.begins_with(Items.APP) else L10n.text(Items.CONTROLS[_entry(key)][0])

func _icon(parent: Control, key: String) -> void:
    if key.begins_with(Items.APP):
        U.texture(parent, _space.desk.controls._icon(Apps.choice(key.trim_prefix(Items.APP))[2]), U.ICON_MD)
    else:
        U.glyph(parent, Items.CONTROLS[_entry(key)][1], U.ICON_MD, U.PINE)

func _entry(key: String) -> String:
    var kind := key.get_slice(":",0)
    return kind if kind in Items.SEPARATORS else key

func _hint(key: String) -> String:
    match _entry(key):
        Items.DIVIDER: return L10n.text("Adds a line between items within a dock group.")
        Items.SPLITTER: return L10n.text("Starts a separate outlined dock group.")
        "workspace": return L10n.text("Shows workspaces with open apps.")
        "new": return L10n.text("Appears when this computer has no open apps.")
        Items.WINDOWS: return L10n.text("Open windows from apps without their own dock position.")
        "audio": return L10n.text("Appears when an app has a sound source.")
        "pip": return L10n.text("Appears during Pip activity or when replies are waiting.")
        "watch": return L10n.text("Appears while wearing the Puffin Watch.")
        "focus": return L10n.text("Appears in Focus mode.")
    return _name(key)

func _drag(_at: Vector2, source: Control, key: String) -> Variant:
    if _managed(): return null
    var preview := Control.new()
    var chip := U.sheet(preview, U.FRAME_RIM, U.R_SMALL, U.GAP, U.SM)
    chip.position = Vector2(U.px(U.MD), U.px(U.GAP))
    var row := U.row(chip, U.SNUG)
    _icon(row, key)
    U.txt(row, _name(key), U.SMALL, U.KEYCAP)
    preview.tree_exiting.connect(_clear_indicator)
    source.set_drag_preview(preview)
    return {"dock_editor": _lists[0].get_instance_id(), "item": key}

func _can_drop(_at: Vector2, data: Variant, shown: bool) -> bool:
    if _managed() or not data is Dictionary or data.get("dock_editor") != _lists[0].get_instance_id():
        return false
    if not shown and (data.item in _hidden or data.item in Items.SEPARATORS): return false
    var index := 0 if shown else 1
    var scroll := _scrolls[index]
    var list := _lists[index]
    var count := _shown.size() if shown else _hidden.size()
    var slot := _slot() if shown else 0
    var inset := U.px(U.XXS)
    var marker_y := float(inset)
    if count and shown:
        var row := list.get_child(mini(slot, count - 1)) as Control
        marker_y = list.position.y + row.position.y + (row.size.y + inset if slot == count else -inset)
    if _indicator != scroll:
        _clear_indicator()
        _indicator = scroll
        _drag_scroll.start()
    _drop_y = clampf(marker_y, inset, scroll.size.y - inset)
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
    if _indicator != scroll: return
    var stroke := U.px(U.SELECT)
    scroll.draw_line(Vector2(stroke, _drop_y), Vector2(scroll.size.x - U.px(U.LG), _drop_y), U.color(U.TEAL), stroke, true)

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
    var edge := U.px(U.ICON_LG)
    if at.y < edge:
        _indicator.scroll_vertical -= U.px(U.MD)
    elif at.y > _indicator.size.y - edge:
        _indicator.scroll_vertical += U.px(U.MD)
    if _indicator.scroll_vertical != before:
        _can_drop(at, _indicator.get_viewport().gui_get_drag_data(), _indicator == _scrolls[0])

func _move(key: String, shown: bool, at: int, focus := "") -> void:
    if options.app.mode != "dock_settings" or _managed(): return
    if key in Items.SEPARATORS:
        key = "%s:%d" % [key,_space.dock.items.count(key)]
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
    var separators := {}
    for item in entries:
        var entry := _entry(item)
        if entry in Items.SEPARATORS:
            var index: int = separators.get(entry,0)
            if key == item: focus_item = "%s:%d" % [entry,index]
            separators[entry] = index+1
        items.append(entry)
    _space.set_dock_items(items)
    refresh(focus_item, focus)
    if focus and not shown and _entry(key) in Items.SEPARATORS:
        _add_separator[_entry(key)].grab_focus.call_deferred()

func _restore() -> void:
    _space.set_dock_items(null)
    refresh()
