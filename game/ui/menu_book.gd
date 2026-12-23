extends Control
## Shared menu shell. A normal Control owns the outer dimensions so that a
## tab's minimum content width cannot move the frame or its navigation.
signal width_expansion_started(tween: Tween)
signal preferences_layout_changed

const U := preload("res://ui/paint.gd")
const MenuLayout := preload("res://ui/menu_layout.gd")
const PUFFIN := preload("res://assets/art/menu_puffin.svg")
const SETTINGS := {
    "environment": ["Environment", "island"],
    "appearance": ["Appearance", "moon"],
    "graphics": ["Display & graphics", "desktop"],
    "audio": ["Audio", "volume"],
    "desktop": ["Desktop & HUD", "grid"],
    "controls": ["Controls", "keyboard"],
    "connectivity": ["Connectivity", "wifi"],
    "integrations": ["Integrations", "group"],
    "agents": ["Agent characters", "agent"],
    "system": ["System", "sliders"],
}
const ISLAND := {
    "bag":["Pockets","bag"], "build":["Build","build"],
    "islands":["Islands","island"], "style":["Outfits","shirt"],
    "devices":["Devices","desktop"], "help":["Island controls","help"]
}
const OWNERS := {
    "window_settings":"desktop", "hud_animation":"desktop", "dock_settings":"desktop", "hud_shortcuts":"desktop",
    "app_shortcuts":"desktop",
    "sound_detail":"audio", "plugins":"integrations", "plugin_details":"integrations", "agent_access":"integrations",
    "connections":"connectivity", "stock_settings":"system", "system_panel":"system", "backup":"system"
}
const TITLES := {
    "window_settings":"Window layout", "dock_settings":"Customize dock", "hud_shortcuts":"Edit HUD",
    "hud_animation":"HUD animation", "app_shortcuts":"App shortcuts", "plugins":"Plugins", "plugin_details":"Plugin settings",
    "sound_detail":"Footsteps & desk keys", "system_panel":"Computer settings", "stock_settings":"Stock settings",
    "connections":"Connections", "backup":"Settings backups"
}
const SLOTS := ["trail", "header", "navigation", "body", "footer"]

var preferred_size := Vector2.ZERO:
    set(value):
        preferred_size = value
        if is_instance_valid(sheet): _fit()

var sheet: PanelContainer
var header: HBoxContainer
var close_button: Button
var body: VBoxContainer
var scroll: ScrollContainer
var picker: OptionButton
var rail: Control
var navigation := {}
var _app
var _tabs: Dictionary
var _tab_keys: Array
var _current := ""
var _navigate: Callable
var _settings := false
var _layout := {}
var _navigation_mode := "rail"
var _navigation_parent: Control
var _plain := false
var _preferences := false
var _stock_plate: StyleBox
var _plain_plate: StyleBox
var _ribbon: PanelContainer
var _puffin: TextureRect
var _menu_pad: MarginContainer
var _column: VBoxContainer
var _content: HBoxContainer
var _trail_pad: MarginContainer
var _heading_pad: MarginContainer
var _body_pad: MarginContainer
var _page: VBoxContainer
var _preferences_title: Label
var _footer_pad: MarginContainer
var _side: MarginContainer
var _side_buttons: VBoxContainer
var _sidebar_dividers := {}
var _side_box: VBoxContainer
var _side_tools: VBoxContainer
var _side_surface: PanelContainer
var _side_insets: MarginContainer
var _side_panel_style: StyleBox
var _side_pane_style: U.Surface
var _side_rule: Control
var _side_search: LineEdit
var _search_area: VBoxContainer
var _search_button: Button
var _side_empty: Label
var _top: MarginContainer
var _top_buttons: HFlowContainer
var _side_inset := 0
var _expanded_width: StringName
var _expansion := 0.
var _tip: PanelContainer
var _tip_label: Label
var _tip_key := ""
var _hover := ""
var _motion := {}
var _trail: HBoxContainer
var _back_button: Button
var _parent: Label
var _local_back: Callable
var _base_parent := ""
var _positioning := false


func setup(app, title: String, subtitle := "", tabs: Dictionary = {}, selected := "", navigate := Callable()) -> VBoxContainer:
    _app = app
    if name.is_empty(): name = "MenuBook"
    _settings = app.mode == "settings" or _settings_index() >= 0 or OWNERS.has(app.mode)
    _tabs = tabs if tabs else SETTINGS if _settings else _island_tabs()
    _tab_keys = _tabs.keys()
    _navigate = navigate if navigate.is_valid() else _switch_page
    if not selected: selected = _origin()
    mouse_filter = MOUSE_FILTER_IGNORE
    app.ui.dim(0.)
    app.ui.overlay.add_child(self)
    app.ui.set_window_panel(self)
    _build_rail()
    sheet = U.sheet(self,U.PAPER,U.R_DIALOG,0,0)
    _stock_plate = sheet.get_theme_stylebox("panel")
    sheet.name = "OptionsPage" if _settings else "MenuSheet"
    U.fill(sheet)
    _menu_pad = U.pad(sheet,U.SELECT,U.XXL)
    _column = U.col(_menu_pad,U.SM)
    _trail_pad = U.pad(_column,0,0)
    _build_trail(_trail_pad)
    _heading_pad = U.pad(_column,0,0)
    _build_header(_heading_pad)
    _content = U.row(_column,U.MD)
    U.stretch(_content,true)
    # Keep the page under the same parent through live composition changes.
    # Some pages add a preview beside the scroll as well as controls inside it.
    _page = U.col(_content,U.SM)
    U.stretch(_page,true)
    scroll = U.scroll(_page)
    scroll.name = "SettingsScroll" if _settings else "MenuScroll"
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
    scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
    scroll.follow_focus = false
    get_viewport().gui_focus_changed.connect(_follow_focus)
    _body_pad = U.pad(scroll,0,U.SM)
    U.stretch(_body_pad,true)
    body = U.col(_body_pad,U.LG)
    body.minimum_size_changed.connect(_queue_navigation_fit)
    if subtitle:
        U.wrap(U.txt(body,subtitle,U.SMALL,U.SOFT,U.REGULAR)).name = "MenuSubtitle"
    _build_perch()
    _tip = U.sheet(self,U.FRAME_RIM,U.R_SMALL,U.MD,U.GAP)
    _tip.name = "MenuTabHint"
    _tip.mouse_filter = MOUSE_FILTER_IGNORE
    _tip_label = U.txt(_tip,"",U.SMALL,U.KEYCAP,U.HEAVY)
    _tip.hide()
    app.ui.overlay.resized.connect(_fit)
    U.watch_palette(self,_refresh_layout)
    select(selected,title)
    _refresh_layout()
    return body


func scroll_page() -> VBoxContainer:
    # This page supplies flowing rows instead of a nested list with its own scroll.
    body.size_flags_vertical = SIZE_SHRINK_BEGIN
    return body


func uses_preferences_layout() -> bool:
    return _preferences


func focus_navigation() -> void:
    var action: Control = navigation.get(_current) if not picker.visible else picker
    if action and action.is_visible_in_tree(): action.grab_focus()


func footer() -> HBoxContainer:
    _footer_pad = U.pad(_page if _preferences else _column,0,0)
    _set_side_insets(_footer_pad)
    _footer_pad.minimum_size_changed.connect(_queue_navigation_fit)
    if _layout.has("slots"): _arrange_slots()
    return U.row(_footer_pad,U.MD,BoxContainer.ALIGNMENT_END)


func expand_width(width: StringName) -> void:
    _expanded_width = width
    var tween := U.motion(self,func(value: float):
        _expansion = value
        _fit(),_expansion,1.,.24)
    width_expansion_started.emit(tween)


func _set_side_insets(container: MarginContainer, trailing_gutter := 0) -> void:
    container.add_theme_constant_override("margin_left",_side_inset)
    container.add_theme_constant_override("margin_right",maxi(_side_inset-trailing_gutter,0))


func _follow_focus(control: Control) -> void:
    if not control or not scroll.is_ancestor_of(control) or not is_visible_in_tree(): return
    # An inner scroller reveals its own focused row. Asking the outer one
    # to reveal that same row can fail while the inner list is still moving.
    var target := control
    var ancestor := control.get_parent()
    while ancestor != scroll:
        if ancestor is ScrollContainer: target = ancestor
        ancestor = ancestor.get_parent()
    scroll.ensure_control_visible(target)


func _settings_index() -> int:
    for i in range(_app.trail.size()-1,-1,-1):
        if _app.trail[i][0] == "settings": return i
    return -1


func _island_tabs() -> Dictionary:
    var items := {}
    for key: String in ISLAND:
        if key == "build" or _app.pages.has(key): items[key] = ISLAND[key]
    if items.has("islands") and _app.locations.current() != "island": items.islands = ["Travel", "location"]
    return items


func _origin() -> String:
    if _settings:
        var i := _settings_index()
        if i >= 0 and _app.mode != "settings": return _app.trail[i][1].get("category","environment")
        return _app.args.get("category",OWNERS.get(_app.mode,"environment"))
    if _tabs.has(_app.mode): return _app.mode
    if _app.mode == "build_catalog": return "build"
    for i in range(_app.trail.size()-1,-1,-1):
        if _tabs.has(_app.trail[i][0]): return _app.trail[i][0]
    if _app.mode == "photo" and _app.pages.has("album"): return "album"
    return "bag"


func _switch_page(key: String) -> void:
    if _settings:
        var index := _settings_index()
        if index >= 0:
            # Return to the original Settings entry and preserve its own caller.
            _app.trail.resize(index+1)
            _app.trail[index][1].category = key
            _app.back()
        else:
            _app.open("settings",{"category":key})
        return
    if key == "build" and _app.pages.has("build_catalog"): key = "build_catalog"
    if key == _app.mode: return
    if _app.trail and _app.trail.back()[0] == key: _app.back()
    else: _app.open(key)


func _build_rail() -> void:
    rail = Control.new()
    rail.mouse_filter = MOUSE_FILTER_IGNORE
    rail.name = "MenuRail"
    add_child(rail)
    _build_navigation(rail)


func _build_navigation(parent: Control) -> void:
    _navigation_parent = parent
    var icon_only := parent == rail
    for key: String in _tab_keys:
        var data: Array = _tabs[key]
        var label := L10n.text(data[0])
        var button := U.category(parent,label,data[1],_activate_tab.bind(key),icon_only)
        button.name = ("Settings" if _settings else "Island") + key.capitalize()
        navigation[key] = button
        if icon_only:
            button.tooltip_text = ""
            button.mouse_entered.connect(_enter.bind(key))
            button.mouse_exited.connect(_leave.bind(key))
            button.focus_entered.connect(_enter.bind(key,true))
            button.focus_exited.connect(_leave.bind(key,true))
        else:
            button.accessibility_name = label
            if parent == _side_buttons:
                button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
                button.tooltip_text = label
                if _preferences: U.bind_appearance(button,^"theme_override_fonts/font",U.font.bind(U.REGULAR))
        U.set_category(button,key == _current)


func _activate_tab(key: String) -> void:
    if _preferences and _side_search and _side_search.is_visible_in_tree():
        _set_sidebar_search(false)
        if navigation.has(key): navigation[key].grab_focus()
    _navigate.call(key)


func _build_trail(parent: Control) -> void:
    _trail = U.row(parent,U.LG)
    _trail.name = "MenuTrail"
    _back_button = U.button(_trail,L10n.text("Back"),_back,U.FACE,U.INK,"back",U.TOOL)
    _back_button.name = "MenuBack"
    _back_button.tooltip_text = L10n.text("Back")
    _back_button.accessibility_name = L10n.text("Back")
    _parent = U.trim(U.txt(_trail,"",U.SMALL,U.INK,U.HEAVY))
    _parent.name = "MenuParent"
    if _app.trail:
        var last: Array = _app.trail.back()
        var id: String = last[0]
        if id == "settings":
            _base_parent = L10n.text(SETTINGS.get(last[1].get("category","environment"),SETTINGS.environment)[0])
        elif ISLAND.has(id):
            _base_parent = L10n.text(ISLAND[id][0])
        else:
            _base_parent = last[1].get("title", L10n.text(TITLES.get(id,id.capitalize())))
    elif OWNERS.has(_app.mode) and not _has_desktop_return():
        _base_parent = L10n.text(SETTINGS[OWNERS[_app.mode]][0])
    local_parent()


func local_parent(title := "", back := Callable()) -> void:
    _local_back = back
    _parent.text = title if title else _base_parent
    _trail.visible = not _parent.text.is_empty()
    _trail_pad.visible = _trail.visible and not _preferences
    _back_button.visible = _trail.visible
    _queue_navigation_fit()


func _back() -> void:
    if _local_back.is_valid(): _local_back.call()
    elif _settings and _back_button.has_focus(true): _app.back(true)
    else: _app.back()


func _has_desktop_return() -> bool:
    return _app.args.has("return_window") or _app.args.has("return_picker") or _app.args.has("return_launcher")


func _build_header(parent: Control) -> void:
    header = U.row(parent,U.SM)
    header.name = "MenuHeader"
    var title := L10n.text("Settings category") if _settings else L10n.text("%s menu") % _app.locations.current_entry().name
    picker = U.dropdown(header,title,_tabs == SETTINGS)
    picker.name = "SettingsCategory" if _settings else "MenuCategory"
    picker.allow_reselect = true
    picker.alignment = HORIZONTAL_ALIGNMENT_LEFT
    U.min_width(picker,U.ACTION)
    U.min_height(picker,U.ACTION)
    U.bind_appearance(picker,^"theme_override_fonts/font",U.heading_font)
    for state in ["normal","hover","pressed","hover_pressed","disabled"]:
        picker.add_theme_stylebox_override(state,StyleBoxEmpty.new())
    for state in ["font_color","font_pressed_color","font_hover_pressed_color"]:
        U.font_color(picker,U.HEADING_INK,state)
    U.font_color(picker,U.INK,&"font_hover_color")
    _fill_picker()
    # Capture the route before a live theme update can reorder the list. The
    # popup finishes dispatching the input before navigation replaces it.
    picker.item_selected.connect(func(index: int): _pick_page.call_deferred(_tab_keys[index]))
    U.gap(header)
    var returning: bool = (_app.mode == "dock_settings" and (not _app.trail.is_empty() or _has_desktop_return())) or (
        _app.mode == "window_settings" and _app.args.has("return_window"))
    close_button = U.round_btn(header,"close",L10n.text("Close settings") if _settings else L10n.text("Close menu"),
        _app.back if returning else _app.close_all,U.ACTION,U.FACE,U.INK)
    close_button.name = "CloseOptions" if _settings else "WindowClose"
    if _settings:
        var title_area := U.pad(parent,U.ACTION,0)
        title_area.mouse_filter = MOUSE_FILTER_IGNORE
        _preferences_title = U.trim(U.txt(title_area,"",U.BODY,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
        _preferences_title.name = "SettingsPageTitle"
        _preferences_title.mouse_filter = MOUSE_FILTER_IGNORE
        _preferences_title.hide()
    header.resized.connect(_size_title)
    header.child_order_changed.connect(_size_title)


func _fill_picker() -> void:
    var title := picker.text
    picker.clear()
    for key: String in _tab_keys: picker.add_item(L10n.text(_tabs[key][0]))
    if _current:
        picker.select(_tab_keys.find(_current))
        picker.text = title


func _pick_page(key: String) -> void:
    var restore_focus: bool = _settings and _app.mode != "settings" and picker.has_focus(true)
    _navigate.call(key)
    if restore_focus and _app.mode == "settings":
        _app.modules.options.restore_settings_focus()


func _build_perch() -> void:
    _ribbon = U.sheet(self,&"ribbon_edge",U.R_CONTROL,0,0)
    _ribbon.name = "MenuRibbon"
    _ribbon.mouse_filter = MOUSE_FILTER_IGNORE
    _ribbon.add_theme_stylebox_override("panel",U.plate(&"ribbon_edge",U.R_CONTROL,0,0,0,U.FRAME_RIM,U.SELECT))
    var inset := U.pad(_ribbon,U.SELECT,U.SELECT)
    U.bind_appearance(inset,^"theme_override_constants/margin_bottom",U.px.bind(U.SNUG))
    var face := U.sheet(inset,&"ribbon",U.R_SMALL,U.XXL,U.XXS)
    face.mouse_filter = MOUSE_FILTER_IGNORE
    var ribbon_row := U.row(face,U.GAP,BoxContainer.ALIGNMENT_CENTER)
    var destination: Dictionary = _app.locations.current_entry()
    U.glyph(ribbon_row,"settings" if _settings else destination.icon,U.ICON,U.KEYCAP)
    U.txt(ribbon_row,L10n.text("Settings") if _settings else destination.name,U.TITLE,U.KEYCAP,U.HEAVY)
    _ribbon.rotation_degrees = -2.
    _puffin = U.texture(self,PUFFIN,0.)
    _puffin.name = "MenuPuffin"
    _ribbon.minimum_size_changed.connect(_size_perch)


func _size_perch() -> void:
    if size.x <= 0.: return
    var badge := _ribbon.get_combined_minimum_size().max(Vector2(0,U.px(U.HERO)))
    var bird_width := float(U.px(U.TILE_SM))
    var left := float(U.px(U.SECTION))
    var ratio := clampf((size.x-left*2.) / (badge.x + bird_width),.1,1.)
    _ribbon.size = badge
    _ribbon.scale = Vector2.ONE * ratio
    _ribbon.pivot_offset = badge * .5
    _ribbon.position = Vector2(left,badge.y * -.22) - badge * .5
    _ribbon.position.x += badge.x * ratio * .5
    perch_puffin(_puffin,left + badge.x*ratio - bird_width*ratio*.11,bird_width*ratio)


static func perch_puffin(bird: TextureRect, left: float, bird_width: float) -> void:
    # The wing roots meet the sheet rim at y=66 in the artwork's 118 × 90 viewBox.
    bird.size = Vector2(118.,90.) * (bird_width/118.)
    bird.position = Vector2(left, U.px(U.SELECT)*.5 - 66.*bird_width/118.)


func select(key: String, title := "") -> void:
    if not _tabs.has(key): key = _tabs.keys()[0]
    _current = key
    _tip.hide()
    picker.select(_tab_keys.find(key))
    picker.text = title if title else L10n.text(_tabs[key][0])
    if _preferences_title: _preferences_title.text = picker.text
    scroll.accessibility_name = picker.text
    for id: String in navigation:
        U.set_category(navigation[id],id == _current)
        if _navigation_mode == "rail": _slide(id)
    _size_title()


func _size_title() -> void:
    if not is_instance_valid(close_button) or not is_inside_tree(): return
    if _preferences and _side and _side.visible: return
    # Use the frame's available width, even while an old, longer caption is
    # still setting the minimum width of the header during a window resize.
    var width := size.x - (_side_inset + U.px(U.SELECT))*2
    for action: Control in header.get_children():
        if action != picker and action.visible:
            width -= action.get_combined_minimum_size().x + header.get_theme_constant("separation")
    var font_token := U.BODY if _preferences else (U.HEADING if _plain or size.x < U.px(U.LIMIT) * 2 else U.DISPLAY)
    var font_size := U.px(font_token)
    var text_size := U.heading_font().get_string_size(picker.text,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size)
    picker.add_theme_font_size_override("font_size",font_size)
    picker.custom_minimum_size.x = clampf(text_size.x + U.px(U.ICON) + U.px(U.LG),U.px(U.ACTION),maxf(width,U.px(U.ACTION)))


func _refresh_layout() -> void:
    var layout := U.Interface.layout("menu",_app.mode,"settings" if _settings else "")
    var order := U.Interface.ordered("settings" if _settings else "island",_tabs.keys())
    if layout == _layout and order == _tab_keys:
        _fit()
        return
    var focus := get_viewport().gui_get_focus_owner()
    var focused_key: Variant = navigation.find_key(focus)
    var keyboard_focus := is_instance_valid(focus) and focus.has_focus(true)
    _layout = layout
    if order != _tab_keys:
        _tab_keys = order
        _fill_picker()
        for index in _tab_keys.size():
            _navigation_parent.move_child(navigation[_tab_keys[index]],index)
    var chrome: String = _layout.get("chrome","stock")
    var was_preferences := _preferences
    _set_chrome(chrome != "stock")
    _set_preferences(_settings and chrome == "preferences")
    _arrange_navigation(_layout.get("navigation", "rail"))
    _skin_sidebar()
    _arrange_sidebar_dividers()
    _arrange_slots()
    _fit()
    _restore_navigation_focus(focused_key,keyboard_focus)
    if was_preferences != _preferences: preferences_layout_changed.emit()


func _set_chrome(plain: bool) -> void:
    if plain == _plain: return
    _plain = plain
    if plain and not _plain_plate:
        _plain_plate = U.plate(U.PAPER,U.R_GROUP,0,0,0,U.CARD_OUTLINE,U.RULE,true,"dialog.menu")
    sheet.add_theme_stylebox_override("panel",_plain_plate if plain else _stock_plate)
    _ribbon.visible = not plain
    _puffin.visible = not plain


func _set_preferences(active: bool) -> void:
    if active == _preferences: return
    _preferences = active
    _heading_pad.reparent(_page if active else _column)
    if active: _page.move_child(_heading_pad,0)
    if _footer_pad:
        _footer_pad.reparent(_page if active else _column)
        if not active:
            _footer_pad.add_theme_constant_override("margin_top",0)
            _footer_pad.add_theme_constant_override("margin_bottom",0)
    _back_button.reparent(header if active else _trail)
    _back_button.get_parent().move_child(_back_button,0)
    _back_button.text = "" if active else L10n.text("Back")
    _back_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if active else HORIZONTAL_ALIGNMENT_LEFT
    U.style_button(_back_button,U.CLEAR if active else U.FACE,U.INK,U.R_SMALL,U.SM)
    U.min_height(header,U.PREFERENCES_HEADER if active else 0)
    U.min_width(close_button,U.PREFERENCES_CLOSE if active else U.ACTION)
    U.min_height(close_button,U.PREFERENCES_CLOSE if active else U.ACTION)
    U.separation(_content,0 if active else U.MD)
    U.separation(_page,0 if active else U.SM)
    if not active:
        picker.show()
        _preferences_title.hide()
    local_parent(_parent.text,_local_back)


func _arrange_navigation(mode: String) -> void:
    if mode == _navigation_mode: return
    _navigation_mode = mode
    _tip.hide()
    _tip_key = ""
    _hover = ""
    for tween: Tween in _motion.values():
        if tween and tween.is_valid(): tween.kill()
    _motion.clear()
    var parent := rail
    match mode:
        "leading", "trailing":
            if not _side:
                _side = U.pad(_content,0,0)
                _side.name = "MenuSidebar"
                var panes := U.row(_side,0)
                _side_surface = U.sheet(panes,U.WHITE,U.R_CARD,0,0,0,true,"card.sidebar")
                _side_rule = U.panel(panes,U.CARD_OUTLINE,0)
                U.min_width(_side_rule,U.RULE)
                _side_panel_style = _side_surface.get_theme_stylebox("panel")
                _side_pane_style = U.plate(U.WHITE,U.R_DIALOG,0,0,0,U.CLEAR,0,true,"card.sidebar") as U.Surface
                _side_pane_style.square_end = SIDE_RIGHT
                _side_pane_style.measure()
                U.min_width(_side_surface,U.BOOK_NAV_WIDTH)
                _side_box = U.col(_side_surface,0)
                if _settings: _build_sidebar_header()
                var view := U.scroll(_side_box)
                U.stretch(view,true)
                view.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
                view.accessibility_name = picker.accessibility_name
                _side_insets = U.pad(view,U.XXS,U.XS)
                U.stretch(_side_insets)
                _side_buttons = U.col(_side_insets,U.XXS)
            _content.move_child(_side,0 if mode == "leading" else 1)
            parent = _side_buttons
        "top":
            if not _top:
                _top = U.pad(_column,0,0)
                _top.name = "MenuTopNavigation"
                _top_buttons = MenuLayout.flow(_top,U.SM)
            parent = _top_buttons
        "picker":
            return
    if parent == _navigation_parent: return
    for button: Button in navigation.values():
        _navigation_parent.remove_child(button)
        button.queue_free()
    navigation.clear()
    _build_navigation(parent)


func _build_sidebar_header() -> void:
    _side_tools = U.col(_side_box,0)
    var bar := U.row(U.pad(_side_tools,U.SNUG,0),U.SNUG)
    bar.name = "SettingsSidebarHeader"
    U.min_height(bar,U.PREFERENCES_HEADER)
    _search_button = U.round_btn(bar,"find",L10n.text("Search settings"),_toggle_sidebar_search,U.TOOL,U.CLEAR,U.INK)
    _search_button.name = "SearchSettings"
    var label := U.trim(U.txt(bar,L10n.text("Settings"),U.BODY,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
    U.stretch(label)
    var menu := PopupMenu.new()
    menu.name = "SettingsMainMenu"
    menu.theme = U.theme()
    U.bind_appearance(menu,^"theme_override_fonts/font",U.font.bind(U.REGULAR))
    bar.add_child(menu)
    menu.add_item(L10n.text("Keyboard shortcuts"),0)
    menu.add_item(L10n.text("Help"),1)
    menu.add_item(L10n.text("About Puffin Bay"),2)
    menu.id_pressed.connect(_activate_sidebar_menu)
    var more := U.round_btn(bar,"more",L10n.text("Main menu"),Callable(),U.TOOL,U.CLEAR,U.INK)
    more.pressed.connect(func():
        var origin := more.get_global_rect()
        var extent := menu.get_contents_minimum_size()
        var left := maxf(U.px(U.SNUG),origin.get_center().x - extent.x * .5)
        menu.popup(Rect2i(Vector2i(left,origin.end.y),Vector2i(extent))))
    more.name = "SettingsMenu"
    _search_area = U.col(U.pad(_side_tools,U.SNUG,0),U.SNUG)
    _side_search = U.input(_search_area,L10n.text("Search settings"),"",U.TOOL)
    _side_search.name = "SettingsSearch"
    _search_area.get_parent().hide()
    _side_search.text_changed.connect(_filter_sidebar)
    _side_search.text_submitted.connect(func(_text: String):
        for key: String in _tab_keys:
            if navigation[key].visible:
                _activate_tab(key)
                break)
    _side_empty = U.wrap(U.txt(_search_area,L10n.text("No matches"),U.SMALL,U.SOFT,U.REGULAR))
    _side_empty.hide()
    U.min_height(U.panel(_side_tools,U.CARD_OUTLINE,0),U.RULE)


func _activate_sidebar_menu(id: int) -> void:
    match id:
        0:
            if _app.feeds.nested: _app.modules.options._edit_keys()
            else: _app.open("stock_settings",{"sections":["input.shortcuts"],"title":"Keyboard shortcuts"})
        1: _app.open("help")
        2: _show_about()


func _show_about() -> void:
    var popup := PopupPanel.new()
    popup.name = "AboutPuffinBay"
    popup.title = L10n.text("About Puffin Bay")
    popup.theme = U.theme()
    popup.add_theme_stylebox_override("panel",U.plate(U.PAPER,U.R_DIALOG,U.XL,U.XL,0,U.CARD_OUTLINE,U.RULE,true,"dialog"))
    add_child(popup)
    var content := U.col(popup,U.MD)
    U.min_width(content,U.WIDE)
    U.txt(content,popup.title,U.HEADING,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    var version := U.txt(content,_app.modules.options.player_update.version(),U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER)
    U.interface_text(version)
    var close := U.button(content,L10n.text("Close"),popup.hide,U.FACE,U.INK,"",U.TOOL)
    close.size_flags_horizontal = SIZE_SHRINK_CENTER
    popup.popup_hide.connect(popup.queue_free)
    popup.popup_centered()
    close.grab_focus()


func _skin_sidebar() -> void:
    if not _side_surface: return
    _side_surface.add_theme_stylebox_override("panel",_side_pane_style if _preferences else _side_panel_style)
    _side_rule.visible = _preferences
    if not _preferences: U.min_width(_side_surface,U.BOOK_NAV_WIDTH)
    for border in ["margin_left","margin_right"]:
        U.separation(_side_insets,U.SNUG if _preferences else U.XXS,border)
    U.separation(_side_buttons,U.RULE if _preferences else U.XXS)
    if _side_tools:
        _side_tools.visible = _preferences
        if not _preferences: _set_sidebar_search(false)
    for button: Button in navigation.values():
        if not button.has_meta(&"tab_title"):
            U.bind_appearance(button,^"theme_override_fonts/font",U.font.bind(U.REGULAR if _preferences else U.HEAVY))
            U.min_height(button,U.PREFERENCES_NAV_ROW if _preferences else U.LARGE)


func _toggle_sidebar_search() -> void:
    _set_sidebar_search(not _search_area.get_parent().visible)
    if not _side_search.is_visible_in_tree(): _search_button.grab_focus()


func _set_sidebar_search(visible_search: bool) -> void:
    _search_area.get_parent().visible = visible_search
    if visible_search:
        _side_search.grab_focus()
    else:
        _side_search.clear()
        _filter_sidebar("")


func _arrange_sidebar_dividers() -> void:
    for divider: Control in _sidebar_dividers.values():
        divider.get_parent().remove_child(divider)
        divider.queue_free()
    _sidebar_dividers.clear()
    if not _preferences or not _side_buttons or _navigation_parent != _side_buttons: return
    var starts: Array = _layout.get("dividers",[])
    for key: String in _tab_keys:
        if not starts.has(key): continue
        var inset := U.pad(_side_buttons,0,U.SNUG)
        inset.name = "SettingsDivider" + key.capitalize()
        var line := U.sheet(inset,U.DIVIDER,0,0,0,0,true,"navigation.divider")
        line.mouse_filter = MOUSE_FILTER_IGNORE
        U.min_height(line,U.RULE)
        _side_buttons.move_child(inset,navigation[key].get_index())
        _sidebar_dividers[key] = inset
    _filter_sidebar(_side_search.text)


func _filter_sidebar(query: String) -> void:
    var needle := query.strip_edges().to_lower()
    var matches := 0
    var divider: Control
    for key: String in _tab_keys:
        if _sidebar_dividers.has(key):
            divider = _sidebar_dividers[key]
            divider.hide()
        var button: Button = navigation[key]
        button.visible = needle.is_empty() or L10n.text(_tabs[key][0]).to_lower().contains(needle)
        if button.visible:
            if divider:
                divider.visible = matches > 0
                divider = null
            matches += 1
    _side_empty.visible = matches == 0


func search_shortcut(event: InputEventKey) -> bool:
    if not _preferences or not _side or not _side.visible or not event.pressed or event.echo:
        return false
    if event.keycode == KEY_ESCAPE and _side_search.is_visible_in_tree():
        _toggle_sidebar_search()
        return true
    if event.keycode == KEY_F and event.is_command_or_control_pressed() and not event.alt_pressed:
        _set_sidebar_search(true)
        _side_search.select_all()
        return true
    return false


func _arrange_slots() -> void:
    # Lateral navigation shares the body's row. The first of those two slots
    # places that row. The separate top navigation can move independently.
    var slots := {"trail": _trail_pad, "header": _heading_pad, "body": _content, "footer": _footer_pad}
    match _navigation_mode:
        "leading", "trailing": slots.navigation = _content
        "top": slots.navigation = _top
    var order: Array = _layout.get("slots", [])
    var placed: Array[Control] = []
    for key: String in order + SLOTS:
        var node: Control = slots.get(key)
        if not node or node.get_parent() != _column or node in placed: continue
        if node.get_index() != placed.size(): _column.move_child(node,placed.size())
        placed.append(node)


func _restore_navigation_focus(key: Variant, keyboard_focus: bool) -> void:
    if key == null: return
    var target: Button = navigation.get(key)
    if not target or not target.is_visible_in_tree(): target = picker if picker.visible else close_button
    if target.is_visible_in_tree() and not target.has_focus(): target.grab_focus(not keyboard_focus)


func _queue_navigation_fit() -> void:
    if _navigation_mode in ["leading","trailing","top"]: _fit.call_deferred()


func _fit() -> void:
    if _positioning or not is_inside_tree(): return
    _positioning = true
    var focus := get_viewport().gui_get_focus_owner()
    var focused_key: Variant = navigation.find_key(focus) if _layout else null
    var keyboard_focus := is_instance_valid(focus) and focus.has_focus(true)
    var area: Vector2 = _app.ui.overlay.size
    var width_token: StringName = _layout.get("width",U.BOOK_WIDE_WIDTH if _preferences else U.BOOK_WIDTH)
    var target := preferred_size if preferred_size != Vector2.ZERO else Vector2(U.px(width_token),U.px(U.BOOK_HEIGHT))
    var gutter := float(U.px(U.LG))
    var top := float(U.px(U.LG if _plain else U.GUTTER))
    var side := clampf(area.x * .055,U.px(U.GUTTER) + U.px(U.XL),U.px(U.TILE_MD))
    var max_height := maxf(area.y - top - gutter,0.)
    var count := navigation.size()
    var minimum_tab_height := U.px(U.TOOL)
    for button: Button in navigation.values():
        minimum_tab_height = maxi(minimum_tab_height,ceili(button.get_combined_minimum_size().y))
    rail.visible = _navigation_mode == "rail" and area.x >= target.x + side + gutter and \
        minf(max_height,target.y) >= (minimum_tab_height + U.px(U.SELECT))*count+gutter*2
    if not rail.visible: side = gutter
    var anchor: String = _layout.get("anchor", "left")
    var max_width := maxf(area.x - side - (side if anchor == "center" else gutter),0.)
    var width := minf(target.x,max_width)
    if _expanded_width:
        var wider := maxf(target.x,U.px(_expanded_width))
        width = lerpf(width,minf(wider,max_width),_expansion)
    size = Vector2(width,minf(target.y,max_height))
    var x := side
    match anchor:
        "center": x = (area.x-size.x)*.5
        "right": x = maxf(area.x-size.x-gutter,0.)
    var y := maxf(top,(area.y-size.y)*.5-(0 if _plain else U.px(U.GAP)))
    match String(_layout.get("align", "")):
        "top": y = top
        "center": y = maxf(top,(area.y-size.y)*.5)
        "bottom": y = maxf(top,area.y-size.y-gutter)
    position = Vector2(x,y)
    var compact := size.x < U.px(U.LIMIT)*2. or size.y < U.px(U.TILE_XL)*3.
    _side_inset = U.px(U.LG) if _plain else U.px(U.LG if compact else U.SECTION) + U.px(U.SNUG) - U.px(U.SELECT)
    _set_side_insets(_trail_pad)
    _set_side_insets(_heading_pad)
    _set_side_insets(_body_pad,U.scroll_thickness())
    if _footer_pad: _set_side_insets(_footer_pad)
    var edge := U.px(U.RULE if _preferences else U.SELECT)
    _menu_pad.add_theme_constant_override("margin_left",edge)
    _menu_pad.add_theme_constant_override("margin_right",edge)
    _menu_pad.add_theme_constant_override("margin_top",edge if _preferences else U.px(U.LG if _plain else U.XXL))
    _menu_pad.add_theme_constant_override("margin_bottom",edge if _preferences else U.px(U.LG if compact or _plain else U.XXL))
    if _navigation_mode == "rail": _fit_rail(gutter)
    if not rail.visible: _tip.hide()
    _size_title()
    if not _plain: _size_perch()
    if _preferences: _fit_preferences()
    else:
        _body_pad.add_theme_constant_override("margin_top",U.px(U.SM))
        _body_pad.add_theme_constant_override("margin_bottom",U.px(U.SM))
        _fit_labeled_navigation()
    _positioning = false
    _restore_navigation_focus(focused_key,keyboard_focus)


func _fit_preferences() -> void:
    var maximum := U.px(U.BOOK_NAV_WIDTH)
    var sidebar_width := clampi(floori(size.x * .25),mini(U.px(U.PREFERENCES_SIDEBAR_MIN),maximum),maximum)
    var gutter := U.px(U.LG)
    var content_minimum := ceili(body.get_combined_minimum_size().x)
    var pane_width := size.x - U.px(U.RULE) * 2
    var wide := _side != null and _navigation_mode == "leading" and size.x > U.px(U.PREFERENCES_BREAKPOINT) \
        and pane_width - sidebar_width >= content_minimum + 2 * gutter
    if _side:
        _side.visible = wide
        _side.add_theme_constant_override("margin_left",0)
        _side.add_theme_constant_override("margin_right",0)
        if wide:
            _side_surface.custom_minimum_size.x = sidebar_width - U.px(U.RULE)
            pane_width -= sidebar_width
        if not wide and _search_area.get_parent().visible: _set_sidebar_search(false)
    var focused := picker.has_focus()
    picker.visible = not wide
    _preferences_title.visible = wide
    if focused and wide:
        var selected: Button = navigation.get(_current)
        if selected: selected.grab_focus(true)
    _heading_pad.add_theme_constant_override("margin_left",U.px(U.SM))
    _heading_pad.add_theme_constant_override("margin_right",U.px(U.SM))
    var content_width := maxi(U.px(U.PREFERENCES_WIDTH),content_minimum)
    var inset := maxi(gutter,roundi((pane_width - content_width) * .5))
    _body_pad.add_theme_constant_override("margin_left",inset)
    _body_pad.add_theme_constant_override("margin_right",maxi(0,inset - U.scroll_thickness()))
    var vertical := U.px(U.XXL)
    _body_pad.add_theme_constant_override("margin_top",vertical)
    _body_pad.add_theme_constant_override("margin_bottom",vertical)
    if _footer_pad:
        _footer_pad.add_theme_constant_override("margin_left",inset)
        _footer_pad.add_theme_constant_override("margin_right",inset)
        _footer_pad.add_theme_constant_override("margin_top",U.px(U.SM))
        _footer_pad.add_theme_constant_override("margin_bottom",U.px(U.MD))


func _fit_rail(gutter: float) -> void:
    rail.position = Vector2(-U.px(U.HERO),gutter)
    rail.size = Vector2(U.px(U.HERO),maxf(size.y-gutter*2,0.))
    var step := (rail.size.y + U.px(U.SELECT))/navigation.size()
    var i := 0
    for key: String in _tab_keys:
        var button: Button = navigation[key]
        button.size = Vector2(U.px(U.ROW_MD),floorf(step*(i+1))-floorf(step*i)-U.px(U.SELECT))
        button.position.y = floorf(i*step)
        _slide(key,false)
        i += 1


func _fit_labeled_navigation() -> void:
    if not _side and not _top: return
    var inner_width := size.x - (U.px(U.SELECT) + _side_inset)*2
    var available_height := size.y - _menu_pad.get_theme_constant("margin_top") - \
        _menu_pad.get_theme_constant("margin_bottom") - _heading_pad.get_combined_minimum_size().y - U.px(U.SM)
    for slot in [_trail_pad,_footer_pad]:
        if slot and slot.visible: available_height -= slot.get_combined_minimum_size().y + U.px(U.SM)
    if _side:
        var leading := _navigation_mode == "leading"
        _side.visible = (leading or _navigation_mode == "trailing") and \
            inner_width >= U.px(U.BOOK_NAV_WIDTH) + U.px(U.LIMIT) + U.px(U.MD) and \
            available_height >= U.px(U.ROW_MD) + U.px(U.TOOL)
        _side.add_theme_constant_override("margin_left",_side_inset if leading else 0)
        _side.add_theme_constant_override("margin_right",0 if leading else _side_inset)
        if _side.visible:
            _body_pad.add_theme_constant_override("margin_left" if leading else "margin_right",0)
    if _top:
        _set_side_insets(_top)
        _top.visible = _navigation_mode == "top" and inner_width >= U.px(U.LIMIT) + U.px(U.PICKER) and \
            available_height >= _top_height(inner_width) + U.px(U.SM) + U.px(U.ROW_MD)


func _top_height(width: float) -> float:
    # Reserve the wrapped rows before showing them so a short window always
    # leaves room to reach the page, with the same destinations in the picker.
    var gap := float(U.px(U.SM))
    var height := 0.
    var row_width := 0.
    var row_height := 0.
    for key: String in _tab_keys:
        var minimum: Vector2 = navigation[key].get_combined_minimum_size()
        if row_width and row_width + gap + minimum.x > width:
            height += row_height + gap
            row_width = 0.
            row_height = 0.
        row_width += (gap if row_width else 0.) + minimum.x
        row_height = maxf(row_height,minimum.y)
    return height + row_height


func _enter(key: String, focus := false) -> void:
    if _navigation_mode != "rail": return
    if not focus: _hover = key
    if focus and _hover: return
    var button: Button = navigation[key]
    _tip_key = key
    _tip_label.text = L10n.text(_tabs[key][0])
    _tip.reset_size()
    _tip.position = Vector2(U.px(U.MD),rail.position.y + button.position.y + (button.size.y - _tip.size.y)*.5)
    _tip.show()
    _slide(key)


func _leave(key: String, focus := false) -> void:
    if _navigation_mode != "rail": return
    if not focus and _hover == key: _hover = ""
    if _tip_key == key and not _hover:
        _tip_key = ""
        _tip.hide()
    _slide(key)


func _slide(key: String, animate := true) -> void:
    var button: Button = navigation[key]
    var x := -float(U.px(U.SM)) if _current == key or _hover == key or button.has_focus() else 0.
    if _motion.get(key) and _motion[key].is_valid(): _motion[key].kill()
    if animate and button.visible and not is_equal_approx(x,button.position.x):
        _motion[key] = U.motion(button,func(value: float): button.position.x = value,button.position.x,x,.12)
    else:
        button.position.x = x
