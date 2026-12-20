extends RefCounted
## The editor also opens from Settings, so neither corner needs a permanent button.
const U := preload("res://ui/paint.gd")
const Shortcuts := preload("res://ui/hud_shortcuts.gd")
const Catalog := preload("res://ui/hud_shortcut_catalog.gd")
const LABELS := {"top":"Top right", "bottom":"Bottom right", "widgets":"Widgets"}
const DIRECTION_BANK := "HudDirection"
const PAGE := 9
const RED := &"settings.destructive_text"
var options
var hud
var _corner := "top"
var _page := 0
var _tabs: HBoxContainer
var _shortcuts: VBoxContainer
var _widgets: ScrollContainer
var _widget_rows: VBoxContainer
var _widget_slider: HSlider
var _sizing_widgets := false
var _scroll: ScrollContainer
var _pins: VBoxContainer
var _query: LineEdit
var _grid: GridContainer
var _heading: Label
var _pages: HBoxContainer
var _clear: Button
var _count: Label
var _size: HSlider
var _size_readout: Label
var _circles: Button


func setup(owner) -> void:
    options = owner
    hud = options.ui.shortcuts


func draw(args: Dictionary) -> void:
    _corner = args.corner if args.get("corner") in LABELS else "top"
    _page = 0
    var box: VBoxContainer = options._page("Edit HUD", "", "grid", U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT))
    _tabs = U.row(box,U.SM)
    _widgets = U.scroll(box)
    _draw_widgets()
    _shortcuts = U.col(box,U.SM)
    U.stretch(_shortcuts,true)
    _appearance_controls(_shortcuts)
    var directions := U.row(_shortcuts,U.GAP)
    U.txt(directions, "Direction", U.BODY, U.INK, U.HEAVY)
    options._choices(directions,DIRECTION_BANK,Shortcuts.DIRECTIONS.values(),0,_set_direction)
    U.stretch(options._banks[DIRECTION_BANK][0].get_parent())
    var body := U.row(_shortcuts,U.SM)
    U.stretch(body,true)
    var left := U.stretch(U.sheet(body,U.WHITE,U.R_GROUP,U.SM,U.SM))
    var list := U.col(left,U.SM)
    _scroll = U.scroll(list)
    _pins = U.col(_scroll,U.SNUG)
    U.stretch(_pins)
    var summary := U.row(list,U.SM)
    _count = U.txt(summary,"",U.SMALL,U.SOFT,U.REGULAR)
    U.gap(summary)
    _clear = U.button(summary,"Clear",_clear_corner,U.FACE,RED,"minus",U.TOOL)
    _clear.name = "HudClearCorner"
    var right := U.stretch(U.sheet(body,U.WHITE,U.R_GROUP,U.SM,U.SM))
    var library := U.col(right,U.SM)
    var title := U.row(library,U.SM)
    _heading = U.trim(U.txt(title,"",U.BODY,U.DARK,U.HEAVY))
    U.gap(title)
    _pages = U.row(title,U.SM,BoxContainer.ALIGNMENT_END)
    _query = U.input(library,"Search shortcuts and apps")
    _query.name = "FindHudShortcut"
    _query.text_changed.connect(_search)
    _grid = U.grid(U.scroll(library),3,U.SM)
    _grid.size_flags_horizontal = U.H
    var footer := U.row(_shortcuts,U.SM)
    U.button(footer,"Defaults",_reset,U.FACE,U.INK,"undo",U.TOOL).name = "HudDefaults"
    U.button(footer,"Remove all",_clear_all,U.FACE,RED,"trash",U.TOOL).name = "HudClearAll"
    U.gap(footer)
    options._switch(footer,"fps","Show FPS","Display frames per second below the top shortcuts.")
    var finish := U.row(box,U.GAP)
    U.button(finish,"HUD animation",options.app.open.bind("hud_animation"),U.FACE,U.PINE,"play",U.TOOL).name = "OpenHudAnimation"
    U.gap(finish)
    U.button(finish,"Done",options.app.close_all,U.PINE,U.WHITE,"check",U.LARGE).name = "HudDone"
    refresh(args.get("shortcut",""))


func refresh(focus := "") -> void:
    U.clear(_tabs)
    for corner: String in LABELS:
        var active := corner == _corner
        var tab := U.button(_tabs,LABELS[corner],_select.bind(corner),U.FACE,U.INK)
        U.stretch(tab)
        tab.name = "HudTab_" + corner
        U.set_choice(tab,active,false)
    _widgets.visible = _corner == "widgets"
    _shortcuts.visible = not _widgets.visible
    if _widgets.visible:
        _refresh_widget_rows()
        return
    _refresh_appearance()
    var ids: Array = hud.pins[_corner]
    update_clear_button()
    _count.text = "%d of %d shortcuts" % [ids.size(),hud.capacity(_corner)]
    var scroll := _scroll.scroll_vertical
    U.clear(_pins)
    if ids.is_empty():
        U.gap(_pins,U.HAIR,U.TILE_SM)
        var icon := U.glyph(_pins,"plus",U.ICON_FEATURE,U.TEAL)
        icon.size_flags_horizontal = U.MID
        U.wrap(U.txt(_pins,"This corner is empty",U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
        U.wrap(U.txt(_pins,"Add a shortcut or leave it clear.",U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    for i in ids.size():
        var id: String = ids[i]
        var entry: Array = hud.actions[id]
        var tile := U.sheet(_pins,U.MINT if id == focus else U.PAPER,U.R_CONTROL,U.SNUG,U.SNUG)
        var row := U.row(tile,U.SNUG)
        U.texture(row,options.ui.badge(entry[1]),U.ICON_FEATURE)
        var label := U.trim(U.txt(row,entry[0],U.SMALL))
        label.tooltip_text = entry[0]
        var up := U.round_btn(row,"up","Move earlier",_shift.bind(id,-1),U.DENSE,U.WHITE,U.PINE)
        up.name = "HudEarlier_" + id
        up.disabled = i == 0
        var down := U.round_btn(row,"down","Move later",_shift.bind(id,1),U.DENSE,U.WHITE,U.PINE)
        down.name = "HudLater_" + id
        down.disabled = i + 1 == ids.size()
        U.round_btn(row,"close","Remove " + entry[0],_remove.bind(id),U.DENSE,U.WHITE,RED).name = "HudRemove_" + id
        if id == focus: _show_pin.call_deferred(tile)
    if not focus: _scroll.set_deferred("scroll_vertical",scroll)
    _catalog()


func _draw_widgets() -> void:
    var widgets = options.ui.widgets
    var box := U.col(_widgets, U.MD)
    U.stretch(box)
    var settings := U.col(U.sheet(box,U.WHITE,U.R_GROUP,U.LG,U.MD),U.GAP)
    for key in ["show_widgets","game_style"]:
        var label := "Show widgets" if key == "show_widgets" else "Use game theme"
        var row := U.row(settings)
        U.stretch(U.txt(row,label,U.BODY,U.INK,U.HEAVY))
        var toggle := U.toggle(row,label,widgets.get(key),Callable())
        toggle.name = "HudShowWidgets" if key == "show_widgets" else "HudWidgetTheme"
        toggle.pressed.connect(_toggle_widgets.bind(key,toggle))
        _managed_widget(toggle,key)
    var width := U.row(settings,U.SM)
    U.txt(width,"Width",U.BODY,U.INK,U.HEAVY)
    _widget_slider = options._slider(width,"HudWidgetWidth",Vector2(widgets.WIDTH_LIMITS),1.,widgets.width_px)
    _widget_slider.accessibility_name = "Widget column width in pixels"
    U.stretch(_widget_slider)
    var caption := U.txt(width,"%d px" % widgets.width_px,U.BODY,U.PINE,U.HEAVY)
    U.min_width(caption,U.ROW_LG)
    var reset := U.round_btn(width,"undo","Reset width",_reset_width,U.ACTION,U.FACE,U.INK)
    reset.name = "HudWidgetReset"
    _managed_widget(reset,"width_px")
    _widget_slider.editable = not reset.disabled
    if reset.disabled: _widget_slider.tooltip_text = reset.tooltip_text
    _sizing_widgets = false
    _widget_slider.drag_started.connect(func(): _sizing_widgets = true)
    _widget_slider.drag_ended.connect(func(changed: bool):
        _sizing_widgets = false
        if changed: widgets.set_width(roundi(_widget_slider.value)))
    _widget_slider.value_changed.connect(func(value: float):
        widgets.set_width(roundi(value),not _sizing_widgets)
        caption.text = "%d px" % widgets.width_px)
    U.wrap(U.txt(box,"Drag the right edge of the column to resize. Drag a widget or press Alt + Up or Down to reorder it.",U.SMALL,U.SOFT))
    _widget_rows = U.col(U.sheet(box,U.WHITE,U.R_GROUP,U.LG,U.MD),U.SM)
    U.wrap(U.txt(box,"Wear a device or pair a printer to see its widget on the island.",U.SMALL,U.SOFT))


func _managed_widget(button: Button, key: String) -> void:
    if not U.Config.prefers_file(options.ui.widgets.PREFERENCES,key): return
    button.disabled = true
    button.tooltip_text = "Managed in the game configuration."
    button.accessibility_description = button.tooltip_text


func _reset_width() -> void:
    _widget_slider.value = options.ui.widgets.DEFAULT_WIDTH


func _toggle_widgets(key: String, button: Button) -> void:
    var widgets = options.ui.widgets
    if key == "show_widgets": widgets.set_enabled(not widgets.show_widgets)
    else: widgets.set_style(not widgets.game_style)
    U.set_toggle(button,widgets.get(key))


func _refresh_widget_rows() -> void:
    U.clear(_widget_rows)
    var widgets = options.ui.widgets
    var ids: Array[String] = widgets.available_ids()
    for i in ids.size():
        var id: String = ids[i]
        var label: String = widgets.caption(id)
        var row := U.row(_widget_rows,U.SM)
        U.trim(U.txt(row,label,U.BODY,U.INK,U.HEAVY))
        for delta in [-1,1]:
            var symbol := "up" if delta == -1 else "down"
            var move := U.round_btn(row,symbol,"Move %s %s" % [label,symbol],
                _shift_widget.bind(id,i + delta,symbol),U.TOOL,U.FACE,U.PINE)
            move.name = "HudWidget_" + symbol + "_" + id
            move.disabled = i + delta < 0 or i + delta >= ids.size()
            _managed_widget(move,"order")
        var show_card := U.toggle(row,"Show " + label,id not in widgets.hidden_ids,Callable())
        show_card.name = "HudWidget_show_" + id
        show_card.pressed.connect(func():
            widgets.set_hidden_card(id,id not in widgets.hidden_ids)
            U.set_toggle(show_card,id not in widgets.hidden_ids))
        _managed_widget(show_card,"hidden")


func _shift_widget(id: String, position: int, symbol: String) -> void:
    options.ui.widgets._move(id,position,true)
    _refresh_widget_rows()
    var move := _widget_rows.find_child("HudWidget_" + symbol + "_" + id,true,false) as Button
    if move.disabled: move = _widget_rows.find_child("HudWidget_show_" + id,true,false) as Button
    move.grab_focus.call_deferred()


func _show_pin(tile: Control) -> void:
    if is_instance_valid(_scroll) and is_instance_valid(tile) and _scroll.is_ancestor_of(tile):
        _scroll.ensure_control_visible(tile)


func _appearance_controls(parent: Control) -> void:
    var row := U.row(U.sheet(parent,U.WHITE,U.R_CARD,U.MD,U.SNUG))
    U.txt(row,"Icon size",U.SMALL)
    _size = options._slider(row,"HudIconSize",Vector2(Shortcuts.ICON_SIZE_LIMITS),
        Shortcuts.ICON_SIZE_STEP,hud.appearance.icon_size_percent)
    U.stretch(_size)
    _size.accessibility_name = "HUD icon size"
    _size.value_changed.connect(_set_icon_size)
    _size_readout = U.txt(row,"",U.SMALL,U.PINE,U.HEAVY)
    U.min_width(_size_readout, U.HERO)
    U.gap(row,U.LG)
    U.txt(row,"Icon circles",U.SMALL)
    _circles = U.toggle(row,"Circles behind custom icons",false,_toggle_circles)
    _circles.name = "HudCustomIconCircles"
    _circles.tooltip_text = "Give user-supplied app artwork a circular button background."


func _refresh_appearance() -> void:
    var size: int = hud.appearance.icon_size_percent
    _size.set_value_no_signal(size)
    _size.editable = not U.Config.prefers_file(Shortcuts.PREFERENCES,"icon_size_percent")
    _size_readout.text = "%d%%" % size
    var on: bool = hud.appearance.custom_icon_circles
    U.set_toggle(_circles,on)
    _circles.disabled = U.Config.prefers_file(Shortcuts.PREFERENCES,"custom_icon_circles")
    var key := _corner + "_direction"
    var selected: int = Shortcuts.DIRECTIONS.keys().find(hud.appearance[key])
    options._paint_choices(DIRECTION_BANK,selected)
    for button: Button in options._banks[DIRECTION_BANK]:
        button.disabled = U.Config.prefers_file(Shortcuts.PREFERENCES,key)


func _set_icon_size(value: float) -> void:
    hud.set_appearance("icon_size_percent",roundi(value))
    _size_readout.text = "%d%%" % int(hud.appearance.icon_size_percent)


func _toggle_circles() -> void:
    hud.set_appearance("custom_icon_circles",not hud.appearance.custom_icon_circles)
    _refresh_appearance()


func _set_direction(index: int) -> void:
    hud.set_appearance(_corner + "_direction",Shortcuts.DIRECTIONS.keys()[index])
    _refresh_appearance()


func _catalog() -> void:
    U.clear(_grid)
    U.clear(_pages)
    _heading.text = "Add shortcut"
    var ids: Array = hud.pins[_corner]
    var other: Array = hud.pins.bottom if _corner == "top" else hud.pins.top
    var query := _query.text.strip_edges()
    var choices := []
    for id: String in hud.actions:
        if id in ids: continue
        var title: String = hud.actions[id][0]
        if query.is_empty():
            if Catalog.is_device(id,hud.actions[id]) == (_corner == "top"): choices.append(id)
        elif title.containsn(query) or id.containsn(query): choices.append(id)
    if choices.is_empty():
        U.txt(_grid,"No matches",U.SMALL,U.SOFT)
        return
    _page = clampi(_page,0,ceili(float(choices.size()) / PAGE) - 1)
    var first := _page * PAGE
    if choices.size() > PAGE:
        U.round_btn(_pages,"left","Previous",_turn.bind(-1),U.COMPACT,U.FOG,U.PINE).disabled = first == 0
        U.txt(_pages,"%d / %d" % [_page+1,ceili(float(choices.size()) / PAGE)],U.SMALL,U.SOFT)
        U.round_btn(_pages,"right","Next",_turn.bind(1),U.COMPACT,U.FOG,U.PINE).disabled = first + PAGE >= choices.size()
    for i in range(first,mini(first+PAGE,choices.size())):
        var id: String = choices[i]
        var entry: Array = hud.actions[id]
        var move := id in other
        var card := U.button(_grid,"",_add.bind(id),U.FOG if move else U.PAPER,U.PINE,"",U.TILE_SM,0,U.R_CARD)
        U.stretch(card)
        card.name = "HudAdd_" + id
        card.tooltip_text = ("Move " if move else "Add ") + entry[0] + " to " + LABELS[_corner].to_lower()
        card.accessibility_name = card.tooltip_text
        card.disabled = ids.size() >= hud.capacity(_corner)
        if card.disabled: card.tooltip_text = "Remove a shortcut to make room."
        var content := U.col(card,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        U.fill(content,U.XS)
        U.texture(content,options.ui.badge(entry[1]),U.ICON_FEATURE).size_flags_horizontal = U.MID
        var font_size := U.MICRO if str(entry[0]).length() > 11 else U.CAPTION
        var title := U.wrap(U.txt(content,entry[0],font_size,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
        title.max_lines_visible = 2
        title.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
        var mark := ("up" if _corner == "top" else "down") if move else "plus"
        U.anchor(U.glyph(card,mark,U.ICON_SM,U.PINE),Control.PRESET_TOP_RIGHT,
            Vector2.ONE * U.px(U.ICON_SM), Vector2(-1,1) * U.px(U.SNUG))


func _turn(step: int) -> void:
    _page += step
    _catalog()


func _search(_text: String) -> void:
    _page = 0
    _catalog()


func _select(corner: String) -> void:
    _corner = corner
    options.app.args.corner = corner
    _page = 0
    _scroll.scroll_vertical = 0
    _query.clear()
    refresh()


func _add(id: String) -> void:
    if hud.pins[_corner].size() >= hud.capacity(_corner): return
    hud.pins.top.erase(id)
    hud.pins.bottom.erase(id)
    hud.pins[_corner].append(id)
    _query.clear()
    hud.save()
    refresh(id)


func _remove(id: String) -> void:
    hud.pins[_corner].erase(id)
    hud.save()
    refresh()


func _shift(id: String, delta: int) -> void:
    var ids: Array = hud.pins[_corner]
    var target := ids.find(id) + delta
    if target < 0 or target >= ids.size(): return
    ids.erase(id)
    ids.insert(target,id)
    hud.save()
    refresh(id)


func update_clear_button() -> void:
    if _corner == "widgets": return
    _clear.disabled = hud.pins[_corner].is_empty() and not (_corner == "top" and options._fps.visible)


func _clear_corner() -> void:
    hud.pins[_corner].clear()
    if _corner == "top": options.set_frame_rate_visible(false)
    hud.save()
    refresh()


func _clear_all() -> void:
    hud.pins = {"top":[], "bottom":[]}
    options.set_frame_rate_visible(false)
    hud.save()
    refresh()


func _reset() -> void:
    hud.pins = hud.defaults()
    hud.reset_appearance()
    options.set_frame_rate_visible(false)
    hud.save()
    _select("top")
