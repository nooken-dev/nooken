extends RefCounted
## The editor also opens from Settings, so neither corner needs a permanent button.
const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Shortcuts := preload("res://ui/hud_shortcuts.gd")
const Catalog := preload("res://ui/hud_shortcut_catalog.gd")
const SECTIONS := ["top","bottom","widgets"]
const DIRECTION_BANK := "HudDirection"
const PAGE := 9
const RED := &"settings.destructive_text"
const MANAGED := "Managed in the game configuration."
const CIRCLES_HELP := "Add a background to custom app icons."
var options
var hud
var _book
var _corner := "top"
var _page := 0
var _locations := {}
var _tabs: Dictionary[String, Button]
var _sections: HBoxContainer
var _shortcuts: VBoxContainer
var _widgets: ScrollContainer
var _widget_rows: VBoxContainer
var _widget_slider: HSlider
var _sizing_widgets := false
var _appearance: GridContainer
var _directions: GridContainer
var _lanes: GridContainer
var _scroll: ScrollContainer
var _pins: VBoxContainer
var _query: LineEdit
var _catalog_scroll: ScrollContainer
var _grid: GridContainer
var _pages: HBoxContainer
var _previous: Button
var _next: Button
var _page_count: Label
var _clear: Button
var _all: Button
var _defaults: Button
var _pending: Button
var _prompt: VBoxContainer
var _editor_scroll := 0
var _count: Label
var _size: HSlider
var _size_readout: Label
var _circles: Button


func setup(owner) -> void:
    options = owner
    hud = options.ui.shortcuts


func draw(args: Dictionary) -> void:
    # The menu trail owns this session. Leaving the editor discards its
    # filters, while Back from HUD animation keeps both shortcuts lists.
    _locations = args.get("hud_locations",{})
    _corner = args.corner if args.get("corner") in SECTIONS else "top"
    _page = args.get("catalog_page",0)
    _pending = null
    _book = options._book(L10n.text("Edit HUD"),"","grid")
    _book.expand_width(U.BOOK_WIDE_WIDTH)
    var box: VBoxContainer = _book.body
    _sections = U.row(box,U.SM)
    _tabs.clear()
    for corner: String in SECTIONS:
        var tab := U.button(_sections,_section_label(corner),_select.bind(corner),U.FACE,U.INK)
        U.stretch(tab)
        tab.name = "HudTab_" + corner
        _tabs[corner] = tab
    _widgets = U.scroll(box)
    _widgets.name = "HudWidgetsScroll"
    _draw_widgets()
    _shortcuts = U.col(box,U.GAP)
    U.stretch(_shortcuts,true)
    _appearance_controls(_shortcuts)
    _directions = U.grid(_shortcuts,2,U.GAP)
    U.txt(_directions,L10n.text("Direction"),U.BODY,U.INK,U.HEAVY)
    options._choices(_directions,DIRECTION_BANK,Shortcuts.DIRECTIONS.values(),0,_set_direction)
    U.stretch(options._banks[DIRECTION_BANK][0].get_parent())
    _lanes = U.grid(_shortcuts,2,U.MD)
    U.stretch(_lanes,true)
    _draw_pins(_lanes)
    _draw_catalog(_lanes)
    _query.text = args.get("catalog_query","")
    var footer := Layout.flow(_shortcuts,U.SM)
    _defaults = U.secondary(footer,L10n.text("Restore defaults"),func(): _ask(_defaults),"undo",U.TOOL)
    _defaults.name = "HudDefaults"
    _all = U.button(footer,L10n.text("Clear both corners"),func(): _ask(_all),U.FACE,RED,"trash",U.TOOL)
    _all.name = "HudClearAll"
    U.gap(footer)
    options._switch(footer, "fps", L10n.text("Show FPS"), L10n.text("Display frames per second below the top shortcuts."))
    _prompt = U.col(box,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(_prompt,true)
    _prompt.hide()
    var finish: HBoxContainer = _book.footer()
    U.secondary(finish,L10n.text("HUD animation"),options.app.open.bind("hud_animation"),"play",U.TOOL).name = "OpenHudAnimation"
    U.gap(finish)
    U.primary(finish,L10n.text("Done"),options.app.close_all,"check",U.LARGE).name = "HudDone"
    box.resized.connect(_fit.bind(box))
    _catalog_scroll.resized.connect(_fit_catalog)
    U.watch_palette(box,_fit.bind(box))
    _fit(box)
    refresh(args.get("shortcut",""))


func focus_corner() -> void:
    _tabs[_corner].grab_focus.call_deferred()


func _section_label(corner: String) -> String:
    return L10n.text("Widgets") if corner == "widgets" else hud.placement_label(corner)


func _draw_pins(parent: Control) -> void:
    var list := U.col(U.stretch(U.sheet(parent,U.WHITE,U.R_GROUP,U.MD,U.SM),true),U.GAP)
    U.min_height(U.txt(list,L10n.text("Pinned shortcuts"),U.BODY,U.DARK,U.HEAVY),U.DENSE)
    _scroll = U.scroll(list)
    _scroll.name = "HudPinnedScroll"
    _pins = U.col(_scroll,U.SNUG)
    U.stretch(_pins)
    var summary := Layout.flow(list,U.SM)
    _count = U.txt(summary,"",U.SMALL,U.SOFT,U.REGULAR)
    U.gap(summary)
    _clear = U.button(summary,L10n.text("Clear this corner"),func(): _ask(_clear),U.FACE,RED,"minus",U.TOOL)
    _clear.name = "HudClearCorner"


func _draw_catalog(parent: Control) -> void:
    var library := U.col(U.stretch(U.sheet(parent,U.WHITE,U.R_GROUP,U.MD,U.SM),true),U.GAP)
    var title := U.row(library,U.SM)
    # Keep the search field level with the first pin when filtering removes the pager.
    U.min_height(title,U.DENSE)
    U.wrap(U.txt(title,L10n.text("Add shortcut"),U.BODY,U.DARK,U.HEAVY))
    _pages = U.row(title,U.SM,BoxContainer.ALIGNMENT_END)
    _previous = U.round_btn(_pages,"left",L10n.text("Previous page"),_turn.bind(-1),U.DENSE,U.FOG,U.PINE)
    _page_count = U.txt(_pages,"",U.SMALL,U.SOFT)
    _next = U.round_btn(_pages,"right",L10n.text("Next page"),_turn.bind(1),U.DENSE,U.FOG,U.PINE)
    _query = U.input(library,L10n.text("Search shortcuts and apps"))
    _query.name = "FindHudShortcut"
    _query.accessibility_name = _query.placeholder_text
    _query.text_changed.connect(_search)
    _catalog_scroll = U.scroll(library)
    _catalog_scroll.name = "HudCatalogScroll"
    _grid = U.grid(_catalog_scroll,3,U.SM)
    U.stretch(_grid)


func _fit(box: VBoxContainer) -> void:
    if box.size.x <= 0.: return
    var minimum := U.px(U.LIMIT) + U.px(U.PICKER) + 2 * U.px(U.MD)
    var paired := box.size.x >= minimum
    _appearance.columns = 2 if paired else 1
    _directions.columns = _appearance.columns
    _lanes.columns = _appearance.columns
    _scroll.custom_minimum_size.y = U.px(U.TILE_SM if paired else U.TILE_LG)
    _catalog_scroll.custom_minimum_size.y = U.px(U.TILE_SM if paired else U.EDIT_TALL)
    _fit_catalog()


func _fit_catalog() -> void:
    var minimum := 3 * U.px(U.TILE_SM) + 2 * U.px(U.SM)
    _grid.columns = 3 if _catalog_scroll.size.x >= minimum else 2


func refresh(focus := "") -> void:
    # Config changes can replace the pins while the question is visible.
    if _pending:
        _show_editor()
        focus_corner()
    for corner: String in SECTIONS:
        _tabs[corner].text = _section_label(corner)
        U.set_choice(_tabs[corner],corner == _corner,false)
    _widgets.visible = _corner == "widgets"
    _shortcuts.visible = not _widgets.visible
    if _widgets.visible:
        _refresh_widget_rows()
        return
    _refresh_appearance()
    var ids: Array = hud.displayed_pins(_corner)
    var managed := _pins_managed()
    update_clear_button()
    _count.text = L10n.text("%d of %d shortcuts") % [ids.size(),hud.capacity(_corner)]
    var scroll := _scroll.scroll_vertical
    U.clear(_pins)
    if ids.is_empty():
        U.gap(_pins,U.HAIR,U.TILE_SM)
        var icon := U.glyph(_pins,"plus",U.ICON_FEATURE,U.TEAL)
        icon.size_flags_horizontal = U.MID
        U.wrap(U.txt(_pins,L10n.text("This corner is empty"),U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
        U.wrap(U.txt(_pins,L10n.text("Add a shortcut or leave it clear."),U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    for i in ids.size():
        var id: String = ids[i]
        var entry: Array = hud.actions[id]
        var tile := U.sheet(_pins,U.MINT if id == focus else U.PAPER,U.R_CONTROL,U.SM,U.XS)
        var row := U.row(tile,U.SM)
        var picture := U.texture(row,null,U.ICON_XL)
        U.bind_icon(picture,options.ui.shortcut_texture.bind(entry[1]))
        U.trim(U.txt(row,entry[0],U.SMALL,U.INK,U.HEAVY))
        tile.tooltip_text = entry[0]
        var up := U.round_btn(row,"up",L10n.text("Move %s earlier") % entry[0],_shift.bind(id,-1),U.DENSE,U.WHITE,U.PINE)
        up.name = "HudEarlier_" + id
        up.disabled = i == 0
        var down := U.round_btn(row,"down",L10n.text("Move %s later") % entry[0],_shift.bind(id,1),U.DENSE,U.WHITE,U.PINE)
        down.name = "HudLater_" + id
        down.disabled = i + 1 == ids.size()
        var remove := U.round_btn(row,"close",L10n.text("Remove ") + entry[0],_remove.bind(id),U.DENSE,U.WHITE,RED)
        remove.name = "HudRemove_" + id
        if managed:
            for action: Button in [up,down,remove]: _lock(action)
        if id == focus: _show_pin.call_deferred(tile)
    if not focus: _scroll.set_deferred("scroll_vertical",scroll)
    _catalog()


func _draw_widgets() -> void:
    var widgets = options.ui.widgets
    var box := U.col(_widgets, U.MD)
    U.stretch(box)
    var settings := U.col(U.sheet(box,U.WHITE,U.R_GROUP,U.LG,U.MD),U.GAP)
    for key in ["show_widgets","game_style"]:
        var label := L10n.text("Show widgets") if key == "show_widgets" else L10n.text("Use game theme")
        var row := U.row(settings)
        U.stretch(U.txt(row,label,U.BODY,U.INK,U.HEAVY))
        var toggle := U.toggle(row,label,widgets.get(key),Callable())
        toggle.name = "HudShowWidgets" if key == "show_widgets" else "HudWidgetTheme"
        toggle.pressed.connect(_toggle_widgets.bind(key,toggle))
        _managed_widget(toggle,key)
    var width := U.row(settings,U.SM)
    U.txt(width,L10n.text("Width"),U.BODY,U.INK,U.HEAVY)
    _widget_slider = options._slider(width,"HudWidgetWidth",Vector2(widgets.WIDTH_LIMITS),1.,widgets.width_px)
    _widget_slider.accessibility_name = L10n.text("Widget column width in pixels")
    U.stretch(_widget_slider)
    _widget_slider.size_flags_vertical = U.MID
    var caption := U.txt(width,L10n.text("%d px") % widgets.width_px,U.BODY,U.PINE,U.HEAVY)
    U.min_width(caption,U.ROW_LG)
    var reset := U.round_btn(width,"undo",L10n.text("Reset width"),_reset_width,U.ACTION,U.FACE,U.INK)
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
    U.wrap(U.txt(box,L10n.text("Drag the right edge of the column to resize. Drag a widget or press Alt + Up or Down to reorder it."),U.SMALL,U.SOFT))
    _widget_rows = U.col(U.sheet(box,U.WHITE,U.R_GROUP,U.LG,U.MD),U.SM)
    U.wrap(U.txt(box,L10n.text("Wear a device or enable a plugin to see its widget on the island."),U.SMALL,U.SOFT))


func _managed_widget(button: Button, key: String) -> void:
    if not U.Config.prefers_file(options.ui.widgets.PREFERENCES,key): return
    _lock(button)


func _lock(button: Button) -> void:
    button.disabled = true
    button.tooltip_text = L10n.text(MANAGED)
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
        var node_id := id.validate_node_name()
        var label: String = widgets.caption(id)
        var row := U.row(_widget_rows,U.SM)
        U.trim(U.txt(row,label,U.BODY,U.INK,U.HEAVY))
        for delta in [-1,1]:
            var symbol := "up" if delta == -1 else "down"
            var move := U.round_btn(row,symbol,L10n.text("Move %s %s") % [label,L10n.text(symbol)],
                _shift_widget.bind(id,i + delta,symbol),U.TOOL,U.FACE,U.PINE)
            move.name = "HudWidget_" + symbol + "_" + node_id
            move.disabled = i + delta < 0 or i + delta >= ids.size()
            _managed_widget(move,"order")
        var show_card := U.toggle(row,L10n.text("Show ") + label,id not in widgets.hidden_ids,Callable())
        show_card.name = "HudWidget_show_" + node_id
        show_card.pressed.connect(func():
            widgets.set_hidden_card(id,id not in widgets.hidden_ids)
            U.set_toggle(show_card,id not in widgets.hidden_ids))
        _managed_widget(show_card,"hidden")


func _shift_widget(id: String, position: int, symbol: String) -> void:
    options.ui.widgets._move(id,position,true)
    _refresh_widget_rows()
    var node_id := id.validate_node_name()
    var move := _widget_rows.find_child("HudWidget_" + symbol + "_" + node_id,true,false) as Button
    if move.disabled: move = _widget_rows.find_child("HudWidget_show_" + node_id,true,false) as Button
    move.grab_focus.call_deferred()


func _show_pin(tile: Control) -> void:
    if is_instance_valid(_scroll) and is_instance_valid(tile) and _scroll.is_ancestor_of(tile):
        _scroll.ensure_control_visible(tile)


func _appearance_controls(parent: Control) -> void:
    _appearance = U.grid(parent,2,U.MD)
    var size := U.col(_appearance,U.XXS)
    U.stretch(size)
    var heading := U.row(size,U.MD)
    U.txt(heading,L10n.text("Icon size"),U.BODY,U.INK,U.HEAVY)
    _size_readout = U.txt(heading,"",U.BODY,U.PINE,U.HEAVY)
    U.min_width(_size_readout,U.HERO)
    _size = options._slider(size,"HudIconSize",Vector2(Shortcuts.ICON_SIZE_LIMITS),
        Shortcuts.ICON_SIZE_STEP,hud.appearance.icon_size_percent)
    _size.accessibility_name = L10n.text("HUD icon size")
    _size.value_changed.connect(_set_icon_size)

    var row := U.row(_appearance,U.MD)
    U.stretch(row)
    var labels := U.col(row,U.XXS)
    U.stretch(labels)
    U.wrap(U.txt(labels,L10n.text("Icon circles"),U.BODY,U.INK,U.HEAVY))
    U.wrap(U.txt(labels,L10n.text(CIRCLES_HELP),U.SMALL,U.SOFT,U.REGULAR))
    _circles = U.toggle(row,L10n.text("Icon circles"),false,_toggle_circles)
    _circles.name = "HudCustomIconCircles"


func _refresh_appearance() -> void:
    var size: int = hud.appearance.icon_size_percent
    _size.set_value_no_signal(size)
    _size.editable = not U.Config.prefers_file(Shortcuts.PREFERENCES,"icon_size_percent")
    _size.tooltip_text = "" if _size.editable else L10n.text(MANAGED)
    _size.accessibility_description = _size.tooltip_text
    _size_readout.text = "%d%%" % size
    var on: bool = hud.appearance.custom_icon_circles
    U.set_toggle(_circles,on)
    _circles.disabled = U.Config.prefers_file(Shortcuts.PREFERENCES,"custom_icon_circles")
    _circles.tooltip_text = L10n.text(MANAGED if _circles.disabled else CIRCLES_HELP)
    _circles.accessibility_description = _circles.tooltip_text
    var key := _corner + "_direction"
    var selected: int = Shortcuts.DIRECTIONS.keys().find(hud.appearance[key])
    options._paint_choices(DIRECTION_BANK,selected)
    for button: Button in options._banks[DIRECTION_BANK]:
        button.disabled = U.Config.prefers_file(Shortcuts.PREFERENCES,key)
        button.tooltip_text = L10n.text(MANAGED) if button.disabled else ""
        button.accessibility_description = button.tooltip_text


func _set_icon_size(value: float) -> void:
    hud.set_appearance("icon_size_percent",roundi(value))
    _size_readout.text = "%d%%" % int(hud.appearance.icon_size_percent)


func _toggle_circles() -> void:
    hud.set_appearance("custom_icon_circles",not hud.appearance.custom_icon_circles)
    _refresh_appearance()


func _set_direction(index: int) -> void:
    hud.set_appearance(_corner + "_direction",Shortcuts.DIRECTIONS.keys()[index])
    _refresh_appearance()


func _catalog(paging := false) -> void:
    if not paging: Motion.finish_reveal(_grid)
    U.clear(_grid)
    var managed := _pins_managed()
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
    var page_total := ceili(float(choices.size()) / PAGE)
    _page = clampi(_page,0,maxi(0,page_total - 1))
    options.app.args.catalog_page = _page
    options.app.args.catalog_query = _query.text
    _pages.visible = page_total > 1
    _previous.disabled = _page == 0
    _next.disabled = _page + 1 >= page_total
    _page_count.text = "%d / %d" % [_page+1,page_total]
    if choices.is_empty():
        U.txt(_grid,L10n.text("No matches"),U.SMALL,U.SOFT)
        return
    var first := _page * PAGE
    for i in range(first,mini(first+PAGE,choices.size())):
        var id: String = choices[i]
        var entry: Array = hud.actions[id]
        var move := id in other
        var card := U.button(_grid,"",_add.bind(id),U.FOG if move else U.PAPER,U.PINE,"",U.TILE_SM,0,U.R_CARD)
        U.stretch(card)
        card.name = "HudAdd_" + id
        card.tooltip_text = (L10n.text("Move ") if move else L10n.text("Add ")) + entry[0] + L10n.text(" to ") + _section_label(_corner).to_lower()
        card.accessibility_name = card.tooltip_text
        card.disabled = ids.size() >= hud.capacity(_corner)
        if card.disabled: card.tooltip_text = L10n.text("Remove a shortcut to make room.")
        if managed: _lock(card)
        # Keep every icon on the same line when a neighboring label wraps.
        var content := U.col(card,U.XXS)
        U.fill(content,U.SNUG)
        var picture := U.texture(content,null,U.ICON_XL)
        picture.size_flags_horizontal = U.MID
        U.bind_icon(picture,options.ui.shortcut_texture.bind(entry[1]))
        var title := U.wrap(U.txt(content,entry[0],U.SMALL,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
        title.max_lines_visible = 2
        title.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
        var mark := ("up" if _corner == "top" else "down") if move else "plus"
        U.anchor(U.glyph(card,mark,U.ICON_SM,U.PINE),Control.PRESET_TOP_RIGHT,
            Vector2.ONE * U.px(U.ICON_SM), Vector2(-1,1) * U.px(U.SNUG))


func _turn(step: int) -> void:
    var focused := _previous if step < 0 else _next
    var had_focus := focused.has_focus()
    _page += step
    Motion.finish_reveal(_shortcuts)
    _catalog(true)
    _catalog_scroll.scroll_vertical = 0
    Motion.reveal(_grid,options.db.settings.get("hud_animation"))
    if had_focus and focused.disabled:
        (_next if step < 0 else _previous).grab_focus.call_deferred()


func _search(_text: String) -> void:
    Motion.finish_reveal(_shortcuts)
    _page = 0
    _catalog()
    _catalog_scroll.scroll_vertical = 0


func _select(corner: String, reset := false) -> void:
    if reset: _locations.clear()
    elif corner == _corner: return
    elif _corner != "widgets":
        _locations[_corner] = {"query":_query.text,"page":_page,
            "pins":_scroll.scroll_vertical,"catalog":_catalog_scroll.scroll_vertical}
    var position: Dictionary = _locations.get(corner,{})
    _corner = corner
    options.app.args.corner = corner
    options.app.args.hud_locations = _locations
    _page = position.get("page",0)
    # Assign the text without triggering a second catalog rebuild.
    _query.text = position.get("query","")
    options.app.args.catalog_query = _query.text
    options.app.args.catalog_page = _page
    refresh()
    if corner != "widgets":
        _scroll.set_deferred("scroll_vertical",position.get("pins",0))
        _catalog_scroll.set_deferred("scroll_vertical",position.get("catalog",0))
    if not reset:
        Motion.reveal(_widgets if _widgets.visible else _shortcuts,options.db.settings.get("hud_animation"))


func _add(id: String) -> void:
    if hud.pins[_corner].size() >= hud.capacity(_corner): return
    var focused := _grid.get_viewport().gui_get_focus_owner()
    var had_focus := focused != null and _grid.is_ancestor_of(focused)
    hud.begin_pin_edit()
    hud.pins.top.erase(id)
    hud.pins.bottom.erase(id)
    hud.pins[_corner].append(id)
    _query.clear()
    hud.save()
    refresh(id)
    if had_focus: _focus_pin("HudRemove_" + id)


func _remove(id: String) -> void:
    hud.begin_pin_edit()
    var ids: Array = hud.pins[_corner]
    var index := ids.find(id)
    var button := _pins.find_child("HudRemove_" + id,true,false) as Button
    var had_focus := button != null and button.has_focus()
    ids.erase(id)
    hud.save()
    refresh()
    if had_focus:
        if ids.is_empty(): _query.grab_focus.call_deferred()
        else: _focus_pin("HudRemove_" + ids[mini(index,ids.size()-1)])


func _shift(id: String, delta: int) -> void:
    var shown: Array = hud.displayed_pins(_corner)
    var target := shown.find(id) + delta
    if target < 0 or target >= shown.size(): return
    var action := ("HudEarlier_" if delta < 0 else "HudLater_") + id
    var button := _pins.find_child(action,true,false) as Button
    var had_focus := button != null and button.has_focus()
    hud.begin_pin_edit()
    var ids: Array = hud.pins[_corner]
    ids.erase(id)
    ids.insert(target,id)
    hud.save()
    refresh(id)
    if had_focus: _focus_pin(action,"HudRemove_" + id)


func _focus_pin(action: String, fallback := "") -> void:
    var button := _pins.find_child(action,true,false) as Button
    if button and button.disabled: button = _pins.find_child(fallback,true,false) as Button
    if button: button.grab_focus.call_deferred()


func update_clear_button() -> void:
    if _corner == "widgets": return
    var managed := _pins_managed()
    var fps := _can_hide_fps()
    _clear.disabled = hud.pins[_corner].is_empty() and not (_corner == "top" and fps)
    _all.disabled = hud.pins.top.is_empty() and hud.pins.bottom.is_empty() and not fps
    _defaults.disabled = false
    for button: Button in [_clear,_all,_defaults]:
        button.tooltip_text = ""
        button.accessibility_description = ""
        if managed: _lock(button)


func _pins_managed() -> bool:
    # Saving either list writes the pair, including moves between corners.
    return U.Config.prefers_file(Shortcuts.PREFERENCES,"top") \
        or U.Config.prefers_file(Shortcuts.PREFERENCES,hud._pin_key("bottom"))


func _can_hide_fps() -> bool:
    return options._fps.visible and not options.switch_managed("fps")


func _ask(trigger: Button) -> void:
    if _pending or trigger.disabled or _pins_managed(): return
    var reset := trigger == _defaults
    var both := trigger == _all
    var empty: bool = hud.pins.top.is_empty() and hud.pins.bottom.is_empty() if both else hud.pins[_corner].is_empty()
    var fps_only := not reset and empty
    var title: String
    var detail: String
    if fps_only:
        title = L10n.text("Hide the FPS counter?")
        detail = L10n.text("There are no pinned shortcuts to remove.")
    elif reset:
        title = L10n.text("Restore HUD defaults?")
        detail = L10n.text("Replace shortcuts in both corners and reset icon size, icon circles and direction.")
    elif both:
        title = L10n.text("Clear both corners?")
        detail = L10n.text("Remove all pinned shortcuts from both corners.")
    else:
        title = L10n.text("Clear this corner?")
        detail = L10n.text("Remove pinned shortcuts from %s only. The other corner stays the same.") % _section_label(_corner)
    if not fps_only and (reset or both or _corner == "top") and _can_hide_fps():
        detail += " " + L10n.text("This also hides the FPS counter.")

    _pending = trigger
    _editor_scroll = _book.scroll.scroll_vertical
    Motion.finish_reveal(_shortcuts)
    Motion.finish_reveal(_grid)
    _sections.hide()
    _shortcuts.hide()
    _book.show_footer(false)
    _book.local_parent("",cancel_prompt)
    U.clear(_prompt)
    var actions := Layout.confirmation(_prompt,title,detail,"HudChange")
    var cancel := U.cancel(actions,L10n.text("Cancel"),cancel_prompt)
    cancel.name = "HudCancelChange"
    cancel.accessibility_description = title + " " + detail
    var icon := "undo" if reset else "trash" if both and not fps_only else "minus"
    var confirm := U.danger(actions,L10n.text("Hide FPS") if fps_only else trigger.text,_confirm_change,icon)
    confirm.name = "HudConfirmChange"
    confirm.accessibility_description = detail
    _prompt.show()
    _book.turn_page()
    cancel.grab_focus()


func _show_editor() -> void:
    _pending = null
    _prompt.hide()
    _sections.show()
    _shortcuts.show()
    _book.show_footer(true)
    _book.local_parent()
    _book.turn_page()


func cancel_prompt() -> bool:
    if not is_instance_valid(_pending): return false
    var trigger := _pending
    _show_editor()
    _book.scroll.set_deferred("scroll_vertical",_editor_scroll)
    trigger.grab_focus()
    return true


func _confirm_change() -> void:
    if not is_instance_valid(_pending): return
    var trigger := _pending
    _show_editor()
    if trigger.disabled or _pins_managed():
        focus_corner()
        return
    if trigger == _defaults:
        hud.pins = hud.defaults()
        hud.reset_appearance()
    elif trigger == _all:
        hud.pins = {"top":[], "bottom":[]}
    else:
        hud.begin_pin_edit()
        hud.pins[_corner].clear()
    if trigger != _clear or _corner == "top": options.set_frame_rate_visible(false)
    hud.save()
    if trigger == _defaults: _select("top",true)
    else: refresh()
    _book.scroll.scroll_vertical = 0
    focus_corner()
