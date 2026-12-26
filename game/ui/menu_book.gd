extends Control
## Settings frame. A normal Control owns the outer dimensions so that a
## category's minimum content width cannot move the frame or its navigation.
signal width_expansion_started(tween: Tween)

const U := preload("res://ui/paint.gd")
const MenuLayout := preload("res://ui/menu_layout.gd")
const Motion := preload("res://ui/hud_motion.gd")
const BarsKit := preload("res://ui/bars/kit.gd")
const MARK := preload("res://assets/art/nooken-mark.png")
const SETTINGS := {
    "environment": ["Environment", "island"],
    "appearance": ["Appearance", "paint"],
    "graphics": ["Display & graphics", "desktop"],
    "audio": ["Audio", "volume"],
    "desktop": ["Desktop", "tiled"],
    "hud": ["Island HUD", "grid"],
    "controls": ["Controls", "keyboard"],
    "connectivity": ["Connectivity", "wifi"],
    "integrations": ["Integrations", "group"],
    "agents": ["Agents", "agent"],
    "system": ["System", "sliders"],
}
# Under the bar HUD, Settings uses the bar Settings' names and order, so the
# two Settings windows read as one.
const BARS_SETTINGS := {
    "appearance": ["Appearance", "paint"],
    "environment": ["Island and weather", "island"],
    "graphics": ["Display", "desktop"],
    "audio": ["Sound", "volume"],
    "desktop": ["Desktop", "tiled"],
    "hud": ["Dock and HUD", "grid"],
    "controls": ["Keyboard", "keyboard"],
    "integrations": ["Plugins", "group"],
    "agents": ["Agents", "agent"],
    "connectivity": ["Network", "wifi"],
    "system": ["System", "sliders"],
}
# Bar HUD Settings text: body and navigation in screen pixels at the reference size.
const BARS_BODY_PX := 14.
# Side of a navigation icon under the bar HUD, in screen pixels at the reference size.
const BARS_NAV_ICON_PX := 16.
const OWNERS := {
    "window_settings":"desktop", "hud_animation":"hud", "dock_settings":"desktop", "hud_shortcuts":"hud",
    "app_shortcuts":"desktop", "displays":"graphics", "help":"controls", "player_characters":"appearance",
    "sound_detail":"audio", "devices":"integrations", "plugins":"integrations", "plugin_details":"integrations",
    "plugin_catalog":"integrations", "plugin_install":"integrations",
    "agent_access":"agents",
    "connections":"connectivity", "stock_settings":"system", "system_panel":"system", "backup":"system"
}
const TITLES := {
    "window_settings":"Window layout", "dock_settings":"Customize dock", "hud_shortcuts":"Edit HUD",
    "hud_animation":"HUD animation", "app_shortcuts":"App shortcuts", "plugins":"Plugins", "plugin_details":"Plugin settings",
    "plugin_catalog":"Browse plugins", "plugin_install":"Review plugin",
    "sound_detail":"Footsteps", "system_panel":"Computer settings", "stock_settings":"Stock settings",
    "connections":"Connections", "backup":"Settings backups", "displays":"Displays",
    "agent_access":"Agent access", "player_characters":"Player characters", "help":"Island controls"
}
const SLOTS := ["trail", "header", "navigation", "body", "footer"]

var sheet: PanelContainer
var header: HBoxContainer
var header_space: Control
var close_button: Button
var body: VBoxContainer
var scroll: ScrollContainer
var picker: OptionButton
var rail: Control
var navigation := {}
var _app
var _tab_keys: Array
var _current := ""
var _searching := false
var _navigate: Callable
var _layout := {}
var _navigation_mode := ""
var _navigation_parent: Control
var _plain := false
var _stock_plate: StyleBox
var _plain_plate: StyleBox
var _ribbon: PanelContainer
var _menu_pad: MarginContainer
var _spread: HBoxContainer
var _column: VBoxContainer
var _content: HBoxContainer
var _trail_pad: MarginContainer
var _heading_pad: MarginContainer
var _page_title: Label
var _body_pad: MarginContainer
var _footer_pad: MarginContainer
var _footer: HBoxContainer
var _side: MarginContainer
var _side_view: ScrollContainer
var _side_pad: MarginContainer
var _side_buttons: VBoxContainer
var _top: MarginContainer
var _top_buttons: HFlowContainer
var _side_inset := 0
var _sidebar_width := 0
var _expanded_width: StringName
var _expansion := 0.
var _return_width := 0.
## Whether the bar HUD draws this window: its names, size and type scale.
var _bars := false
var _tabs: Dictionary = SETTINGS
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


func setup(app, title: String, subtitle := "", selected := "", navigate := Callable()) -> VBoxContainer:
    _app = app
    if name.is_empty(): name = "MenuBook"
    _bars = BarsKit.active()
    _tabs = tabs()
    _tab_keys = _tabs.keys()
    _navigate = navigate if navigate.is_valid() else _switch_page
    if not selected: selected = _origin()
    if _bars and title == L10n.text(SETTINGS.get(selected,[""])[0]): title = L10n.text(_tabs[selected][0])
    mouse_filter = MOUSE_FILTER_IGNORE
    # Under the bar HUD this window shares the Menu's frame, so it also shares its backdrop:
    # without it the island shows bright behind and the same frame reads as another tint.
    app.ui.dim(-1. if _bars else 0.)
    app.ui.overlay.add_child(self)
    if _bars:
        # Dropdown lists open as their own popups, outside this window's scale.
        get_tree().node_added.connect(_shrink_list)
        tree_exiting.connect(get_tree().node_added.disconnect.bind(_shrink_list),CONNECT_ONE_SHOT)
    app.ui.set_window_panel(self)
    _build_rail()
    sheet = U.sheet(self,U.PAPER,U.R_DIALOG,0,0)
    _stock_plate = sheet.get_theme_stylebox("panel")
    sheet.name = "OptionsPage"
    U.fill(sheet)
    _menu_pad = U.pad(sheet,U.SELECT,U.XXL)
    _spread = U.row(_menu_pad,0)
    _column = U.col(_spread,U.SM)
    U.stretch(_column)
    _trail_pad = U.pad(_column,0,0)
    _build_trail(_trail_pad)
    _heading_pad = U.pad(_column,0,0)
    _build_header(_heading_pad)
    _content = U.row(_column,U.MD)
    U.stretch(_content,true)
    # Keep the page under the same parent through live composition changes.
    # Some pages add a preview beside the scroll as well as controls inside it.
    var page := U.col(_content,U.SM)
    U.stretch(page,true)
    scroll = U.scroll(page)
    scroll.name = "SettingsScroll"
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
    scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
    scroll.follow_focus = false
    get_viewport().gui_focus_changed.connect(reveal_control)
    _body_pad = U.pad(scroll,0,U.SM)
    U.stretch(_body_pad,true)
    body = U.col(_body_pad,U.LG)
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


func footer() -> HBoxContainer:
    if _footer: return _footer
    _footer_pad = U.pad(_column,0,0)
    _set_side_insets(_footer_pad)
    _footer_pad.minimum_size_changed.connect(_queue_navigation_fit)
    if _layout.has("slots"): _arrange_slots()
    _footer = U.row(_footer_pad,U.MD,BoxContainer.ALIGNMENT_END)
    return _footer


func show_footer(shown: bool) -> void:
    if _footer_pad:
        _footer_pad.visible = shown
        _queue_navigation_fit()


# A preview or inspector shares the book's top and bottom edges. Count
# navigation only once and keep a gutter on both sides of the companion.
func companion_width() -> float:
    var available := get_parent_control().size.x - position.x - size.x*scale.x - 2. * U.px(U.SECTION)
    return clampf(available,0.,U.px(U.BOOK_WIDTH))


func expand_width(width: StringName) -> void:
    _expanded_width = width
    var tween := U.motion(self,func(value: float):
        _expansion = value
        _fit(),_expansion,1.,_width_duration())
    width_expansion_started.emit(tween)


func _width_duration() -> float:
    return 0. if Motion.preferences(_app.db.settings.get("hud_animation")).style == "instant" else .24


func turn_page(previous_width := 0.) -> Tween:
    # The incoming editor owns its expansion. Coming back from it should
    # also move just the far edge, without shrinking the whole window.
    if not _expanded_width and previous_width > size.x:
        _return_width = previous_width - size.x
        _fit()
        U.motion(self,func(value: float):
            _return_width = value
            _fit(),_return_width,0.,_width_duration())
    return Motion.reveal(scroll,_app.db.settings.get("hud_animation"))


func _set_side_insets(container: MarginContainer, trailing_gutter := 0) -> void:
    container.add_theme_constant_override("margin_left",_side_inset)
    container.add_theme_constant_override("margin_right",maxi(_side_inset-trailing_gutter,0))


func reveal_control(control: Control) -> void:
    if not control or not is_visible_in_tree(): return
    if _side_view and _side_view.is_ancestor_of(control):
        _reveal_row(_side_view,_side_pad,control)
        return
    if not scroll.is_ancestor_of(control): return
    # An inner scroller reveals its own focused row. Asking the outer one
    # to reveal that same row can fail while the inner list is still moving.
    var target := control
    var ancestor := control.get_parent()
    while ancestor != scroll:
        if ancestor is ScrollContainer: target = ancestor
        ancestor = ancestor.get_parent()
    _reveal_row(scroll,_body_pad,target)


func _reveal_row(view: ScrollContainer, content: Control, target: Control) -> void:
    # Measure in content coordinates. The scroll offset can change before
    # the next layout moves the controls, especially during key repeat.
    var rect := content.get_global_transform().affine_inverse() * target.get_global_rect()
    var height := floori(view.get_v_scroll_bar().page)
    var offset := view.scroll_vertical
    var margin := U.px(U.XS)
    # Keep the native horizontal scroll and oversized-row behavior.
    if view.get_h_scroll_bar().visible or rect.size.y + 2 * margin > height:
        view.ensure_control_visible(target)
    if rect.size.y + 2 * margin <= height:
        view.scroll_vertical = clampi(offset,ceili(rect.end.y)+margin-height,floori(rect.position.y)-margin)


func _reveal_category() -> void:
    if not _side_view or not _side_view.is_visible_in_tree(): return
    # A wrapping footer can temporarily expand the sidebar and reset its
    # scroll range. Reveal the keyboard target once the list has settled.
    var target := get_viewport().gui_get_focus_owner()
    if not target or not _side_view.is_ancestor_of(target): target = navigation.get(_current)
    if target and _side_view.is_ancestor_of(target): _reveal_row(_side_view,_side_pad,target)


func _settings_index() -> int:
    for i in range(_app.trail.size()-1,-1,-1):
        if _app.trail[i][0] == "settings": return i
    return -1


# Back recreates the destination. Keep only stable host names and offsets,
# never controls, generated node paths, or a second live copy of the menu.
func location() -> Dictionary:
    var focus := get_viewport().gui_get_focus_owner()
    var origin := &""
    if focus and _column.is_ancestor_of(focus) and not focus.name.begins_with("@"):
        origin = focus.name
    var offsets := {}
    for list: ScrollContainer in _column.find_children("*","ScrollContainer",true,false):
        if list.scroll_vertical and list.is_visible_in_tree() and not list.name.begins_with("@"):
            offsets[list.name] = list.scroll_vertical
    return {"focus":origin,"offsets":offsets}


func restore_location(state: Dictionary, keyboard: bool) -> void:
    if not is_inside_tree(): return
    if keyboard:
        var id: StringName = state.get("focus",&"")
        var origin := _column.find_child(id,true,false) as Control if id else null
        if not origin or not origin.is_visible_in_tree() or origin.focus_mode != Control.FOCUS_ALL or \
                (origin is BaseButton and origin.disabled):
            origin = navigation[_current] if _page_title.visible else picker
        origin.grab_focus()
    # Nested directories get their scroll range after the outer book has
    # sorted its children. Focus immediately so a second Enter still works.
    var offsets: Dictionary = state.get("offsets",{})
    if offsets.is_empty(): return
    await get_tree().process_frame
    if not is_inside_tree(): return
    for list_name: StringName in offsets:
        var list := _column.find_child(list_name,true,false) as ScrollContainer
        if list: list.scroll_vertical = offsets[list_name]


# A hosted desktop reuses the stock editor for several distinct tasks.
# Keep direct links in the same category as the equivalent Settings link.
static func category_for(page: String, params: Dictionary) -> String:
    if page == "stock_settings":
        var sections: Array = params.get("sections",[])
        if sections == ["input.shortcuts"]: return "controls"
        if sections and sections.all(func(key): return key in ["desktop.dock","desktop.layout","desktop.windows"]):
            return "desktop"
    return OWNERS.get(page,"environment")


func _origin() -> String:
    var i := _settings_index()
    if i >= 0 and _app.mode != "settings": return _app.trail[i][1].get("category","environment")
    return _app.args.get("category",category_for(_app.mode,_app.args))


func _switch_page(key: String) -> void:
    var from_keyboard: bool = navigation.has(key) and navigation[key].has_focus(true)
    var index := _settings_index()
    if index >= 0:
        # Return to the original Settings entry and preserve its own caller.
        _app.trail.resize(index+1)
        if _app.trail[index][1].get("category") != key:
            _app.trail[index].resize(2)
        _app.trail[index][1].category = key
        _app.back()
    elif OWNERS.has(_app.mode) and _app.trail.is_empty() and not _has_desktop_return():
        # A deep link has no previous category. Selecting one replaces it.
        _app.open("settings",{"category":key},false)
    else:
        _app.open("settings",{"category":key})
    # Nested pages replace the book. Keep keyboard navigation on the new
    # category button, falling back to the picker if the sidebar no longer fits.
    if from_keyboard and _app.mode == "settings":
        var book = _app.ui.menu_book()
        if book: book._restore_navigation_focus(key,true)


func _build_rail() -> void:
    rail = Control.new()
    rail.mouse_filter = MOUSE_FILTER_IGNORE
    rail.name = "MenuRail"
    add_child(rail)


func _build_navigation(parent: Control) -> void:
    _navigation_parent = parent
    var icon_only := parent == rail
    for key: String in _tab_keys:
        var data: Array = _tabs[key]
        var label := L10n.text(data[0])
        var button := U.category(parent,label,data[1],_navigate.bind(key),icon_only)
        button.name = "Settings" + key.capitalize()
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
                button.gui_input.connect(_navigate_list.bind(key))
                button.resized.connect(_update_tab_hint.bind(button))
        U.set_category(button,not _searching and key == _current)


func _update_tab_hint(button: Button) -> void:
    var width := button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,
        -1,button.get_theme_font_size("font_size")).x
    var insets := button.get_theme_stylebox("normal").get_minimum_size().x
    button.tooltip_text = button.text if width + insets + U.px(U.ICON_MD) + U.px(U.SM) > button.size.x else ""


func _navigate_list(event: InputEvent, key: String) -> void:
    if not event is InputEventKey or not event.pressed or event.get_modifiers_mask(): return
    var index := _tab_keys.find(key)
    match event.keycode:
        KEY_UP: index = posmod(index - 1,_tab_keys.size())
        KEY_DOWN: index = posmod(index + 1,_tab_keys.size())
        KEY_HOME: index = 0
        KEY_END: index = _tab_keys.size()-1
        _: return
    navigation[_tab_keys[index]].grab_focus()
    get_viewport().set_input_as_handled()


func _build_trail(parent: Control) -> void:
    _trail = U.row(parent,U.LG)
    _trail.name = "MenuTrail"
    _trail.visibility_changed.connect(func():
        _trail_pad.visible = _trail.visible
        _queue_navigation_fit())
    _back_button = U.button(_trail,L10n.text("Back"),_back,U.FACE,U.INK,"back",U.TOOL)
    _back_button.name = "MenuBack"
    _parent = U.trim(U.txt(_trail,"",U.SMALL,U.INK,U.HEAVY))
    _parent.name = "MenuParent"
    if _app.trail:
        var last: Array = _app.trail.back()
        var id: String = last[0]
        if id == "settings":
            _base_parent = L10n.text(_tabs.get(last[1].get("category","environment"),_tabs.environment)[0])
        else:
            _base_parent = last[1].get("title", L10n.text(TITLES.get(id,id.capitalize())))
    elif OWNERS.has(_app.mode) and not _has_desktop_return():
        _base_parent = L10n.text(_tabs[category_for(_app.mode,_app.args)][0])
    local_parent()


func local_parent(title := "", back := Callable()) -> void:
    _local_back = back
    _parent.text = title if title else _base_parent
    # A local decision can return to the editor named in the heading.
    # Keep Back in place without pointing at the category one level beyond it.
    _parent.visible = not back.is_valid() or not title.is_empty()
    _trail.visible = not _parent.text.is_empty()


func _back() -> void:
    if _local_back.is_valid(): _local_back.call()
    elif _back_button.has_focus(true): _app.back(true)
    else: _app.back()


func _has_desktop_return() -> bool:
    return _app.args.has("return_window") or _app.args.has("return_picker") or _app.args.has("return_launcher")


func _build_header(parent: Control) -> void:
    header = U.row(parent,U.SM)
    header.name = "MenuHeader"
    _page_title = U.txt(header,"",U.DISPLAY,U.HEADING_INK,U.HEAVY)
    _page_title.name = "MenuPageTitle"
    _page_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    _page_title.hide()
    picker = U.dropdown(header,L10n.text("Settings category"),true)
    picker.name = "SettingsCategory"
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
    header_space = U.gap(header)
    var returning := false
    if _app.mode == "dock_settings":
        # Done and Back return to Desktop. Close exits the whole Settings stack.
        returning = _has_desktop_return() or (not _app.trail.is_empty() and _settings_index() < 0)
    elif _app.mode == "window_settings":
        returning = _app.args.has("return_window")
    close_button = U.round_btn(header,"close",L10n.text("Close settings"),
        _app.back if returning else _app.close_all,U.ACTION,U.FACE,U.INK)
    close_button.name = "CloseOptions"
    header.resized.connect(size_title)
    header.child_order_changed.connect(size_title)


func _fill_picker() -> void:
    var title := picker.text
    picker.clear()
    for key: String in _tab_keys: picker.add_item(L10n.text(_tabs[key][0]))
    if _current:
        picker.select(_tab_keys.find(_current))
        picker.text = title


func _pick_page(key: String) -> void:
    var restore_focus: bool = _app.mode != "settings" and picker.has_focus(true)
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
    U.glyph(ribbon_row,"settings",U.ICON,U.KEYCAP)
    U.txt(ribbon_row,L10n.text("Settings"),U.TITLE,U.KEYCAP,U.HEAVY)
    _ribbon.rotation_degrees = -2.
    _ribbon.minimum_size_changed.connect(_size_perch)


func _size_perch() -> void:
    if size.x <= 0.: return
    var badge := _ribbon.get_combined_minimum_size().max(Vector2(0,U.px(U.HERO)))
    var left := float(U.px(U.SECTION))
    var ratio := clampf((size.x-left*2.) / badge.x,.1,1.)
    _ribbon.size = badge
    _ribbon.scale = Vector2.ONE * ratio
    _ribbon.pivot_offset = badge * .5
    _ribbon.position = Vector2(left,badge.y * -.22) - badge * .5
    _ribbon.position.x += badge.x * ratio * .5


static func place_mark(mark: TextureRect, left: float, side: float) -> void:
    # Anchor the lower platform of the Nooken mark on the sheet rim.
    mark.size = Vector2.ONE * side
    mark.position = Vector2(left, U.px(U.SELECT)*.5 - side*.8)


func select(key: String, title := "") -> void:
    if not SETTINGS.has(key): key = "environment"
    if _current and (_current != key or (title and picker.text != title)):
        turn_page()
    _current = key
    _tip.hide()
    picker.select(_tab_keys.find(key))
    picker.text = title if title else L10n.text(_tabs[key][0])
    set_searching(false)
    if _side_view: _reveal_category.call_deferred()
    size_title()


func set_searching(active: bool) -> void:
    _searching = active
    if not active: scroll.accessibility_name = picker.text
    for id: String in navigation:
        U.set_category(navigation[id],not _searching and id == _current)
        if _navigation_mode == "rail": _slide(id)


func size_title() -> void:
    if not is_instance_valid(close_button) or not is_inside_tree(): return
    # A detail title names the editor. When its parent category is already
    # visible in the index, a dropdown here would suggest a list of editors.
    var detail: bool = (_app.mode != "settings" or _local_back.is_valid()) and _sidebar_width > 0
    if _page_title.visible != detail:
        var had_focus := picker.has_focus()
        var keyboard := picker.has_focus(true)
        if detail and picker.get_popup().visible: picker.get_popup().hide()
        _page_title.visible = detail
        picker.visible = not detail
        if had_focus and detail: _restore_navigation_focus(_current,keyboard)
    elif detail:
        picker.hide()
    # Use the frame's available width, even while an old, longer caption is
    # still setting the minimum width of the header during a window resize.
    var width := size.x - _sidebar_width - (_side_inset + U.px(U.SELECT))*2
    for action: Control in header.get_children():
        if action != picker and action != _page_title and action.visible:
            width -= action.get_combined_minimum_size().x + header.get_theme_constant("separation")
    var font_size := U.px(U.HEADING if _plain or size.x - _sidebar_width < U.px(U.LIMIT)*2 else U.DISPLAY)
    var text_size := U.heading_font().get_string_size(picker.text,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size)
    if detail:
        _page_title.text = picker.text
        _page_title.add_theme_font_size_override("font_size",font_size)
        _page_title.custom_minimum_size.x = minf(text_size.x,maxf(width,0.))
    picker.add_theme_font_size_override("font_size",font_size)
    picker.custom_minimum_size.x = clampf(text_size.x + U.px(U.ICON) + U.px(U.LG),U.px(U.ACTION),maxf(width,U.px(U.ACTION)))


func _refresh_layout() -> void:
    var layout := U.Interface.layout("menu",_app.mode)
    var order := U.Interface.ordered("settings", _tabs.keys())
    if _navigation_mode and layout == _layout and order == _tab_keys:
        _fit()
        return
    var focus := get_viewport().gui_get_focus_owner()
    var focused_key: Variant = navigation.find_key(focus)
    var keyboard_focus := is_instance_valid(focus) and focus.has_focus(true)
    _layout = layout
    if order != _tab_keys:
        _tab_keys = order
        _fill_picker()
        if _navigation_parent:
            for index in _tab_keys.size():
                _navigation_parent.move_child(navigation[_tab_keys[index]],index)
    _set_chrome(_layout.get("chrome", "stock") == "plain")
    _arrange_navigation(_layout.get("navigation", "sidebar"))
    _arrange_slots()
    _fit()
    _restore_navigation_focus(focused_key,keyboard_focus)


func _set_chrome(plain: bool) -> void:
    if plain == _plain: return
    _plain = plain
    if plain and not _plain_plate:
        _plain_plate = U.plate(U.PAPER,U.R_GROUP,0,0,0,U.CARD_OUTLINE,U.RULE,true,"dialog")
    sheet.add_theme_stylebox_override("panel",_plain_plate if plain else _stock_plate)
    _ribbon.visible = not plain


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
        "sidebar", "leading", "trailing":
            # The stock list spans the full page height. A plugin's leading
            # or trailing list participates in its own body slot ordering.
            var row := _spread if mode == "sidebar" else _content
            if not _side:
                _side = U.pad(row,0,0)
                _side.name = "MenuSidebar"
                _side_view = U.scroll(_side)
                U.min_width(_side_view,U.BOOK_NAV_WIDTH)
                _side_view.accessibility_name = picker.accessibility_name
                _side_view.follow_focus = false
                _side_view.get_v_scroll_bar().changed.connect(_reveal_category,CONNECT_DEFERRED)
                _side_pad = U.pad(_side_view,U.XXS,U.SM)
                U.stretch(_side_pad)
                _side_buttons = U.col(_side_pad,U.XXS)
                if _bars:
                    # A flat tinted sidebar, as the bar Settings and Menu windows have.
                    var flat := StyleBoxFlat.new()
                    U.watch_palette(_side_view,func(): flat.bg_color = BarsKit.c("surface_alt"))
                    flat.bg_color = BarsKit.c("surface_alt")
                    flat.set_corner_radius_all(U.px(U.R_SMALL))
                    flat.corner_detail = 12
                    _side_view.add_theme_stylebox_override("panel",flat)
            elif _side.get_parent() != row:
                _side.reparent(row,false)
            U.separation(_side_buttons,U.SM if mode == "sidebar" else U.XXS)
            _side_view.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if mode == "sidebar" else ScrollContainer.SCROLL_MODE_RESERVE
            for edge in ["left","right"]:
                U.bind_appearance(_side_pad,NodePath("theme_override_constants/margin_" + edge),
                    U.px.bind(U.SM if mode == "sidebar" else U.XXS))
            row.move_child(_side,1 if mode == "trailing" else 0)
            parent = _side_buttons
        "top":
            if not _top:
                _top = U.pad(_column,0,0)
                _top.name = "MenuTopNavigation"
                _top_buttons = MenuLayout.flow(_top,U.SM)
            parent = _top_buttons
    if parent == _navigation_parent: return
    for button: Button in navigation.values():
        _navigation_parent.remove_child(button)
        button.queue_free()
    navigation.clear()
    _build_navigation(parent)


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
        if not node or node in placed: continue
        if node.get_index() != placed.size(): _column.move_child(node,placed.size())
        placed.append(node)


func _restore_navigation_focus(key: Variant, keyboard_focus: bool) -> void:
    if key == null: return
    var target: Button = navigation.get(key)
    if not target or not target.is_visible_in_tree(): target = picker
    if target.is_visible_in_tree() and not target.has_focus(): target.grab_focus(not keyboard_focus)


func _queue_navigation_fit() -> void:
    if _navigation_mode in ["leading","trailing","top"]: _fit.call_deferred()


func _fit() -> void:
    if _positioning or not is_inside_tree(): return
    _positioning = true
    var focus := get_viewport().gui_get_focus_owner()
    var focused_key: Variant = navigation.find_key(focus)
    var keyboard_focus := is_instance_valid(focus) and focus.has_focus(true)
    # Under the bar HUD the window keeps its size on screen but draws its contents
    # at the bars' type scale, so it lays out in a larger logical area.
    var zoom := _zoom()
    scale = Vector2.ONE * zoom
    var area: Vector2 = _app.ui.overlay.size / zoom
    var width_token: StringName = _layout.get("width",U.BOOK_WIDTH)
    var target := Vector2(U.px(width_token),U.px(U.BOOK_HEIGHT))
    var gutter := float(U.px(U.LG))
    var top := float(U.px(U.LG if _plain else U.GUTTER))
    var side := clampf(area.x * .055,U.px(U.GUTTER) + U.px(U.XL),U.px(U.TILE_MD))
    var bottom := gutter
    if _app.mode == "dock_settings":
        # Keep the live dock clear of the Settings ribbon and footer at either edge.
        # Use the same bounds for both choices so the editor never jumps.
        top += U.px(U.HERO)
        bottom += U.px(U.GUTTER)
    var max_height := maxf(area.y - top - bottom,0.)
    var count := navigation.size()
    var minimum_tab_height := U.px(U.TOOL)
    for button: Button in navigation.values():
        minimum_tab_height = maxi(minimum_tab_height,ceili(button.get_combined_minimum_size().y))
    rail.visible = _navigation_mode == "rail" and area.x >= target.x + side + gutter and \
        minf(max_height,target.y) >= (minimum_tab_height + U.px(U.SELECT))*count+gutter*2
    _sidebar_width = 0
    if _navigation_mode == "sidebar" and area.x >= target.x + U.px(U.BOOK_NAV_WIDTH) + gutter*3.:
        _sidebar_width = U.px(U.BOOK_NAV_WIDTH) + U.px(U.LG)
        side = minf(side,maxf(gutter,area.x-target.x-_sidebar_width-gutter))
    elif not rail.visible: side = gutter
    var anchor: String = _layout.get("anchor", "left")
    var max_width := maxf(area.x - side - (side if anchor == "center" else gutter),0.)
    var width := minf(target.x+_sidebar_width,max_width)
    if _expanded_width:
        var wider := maxf(target.x,U.px(_expanded_width))
        width = minf(roundf(lerpf(width,minf(wider+_sidebar_width,max_width),_expansion)),max_width)
    elif _return_width > 0.:
        # Snap the moving edge to the canvas grid. Fractional tail samples
        # can otherwise leave Control just short of the final resting width.
        width = minf(roundf(width + _return_width),max_width)
    size = Vector2(width,minf(target.y,max_height))
    var x := side
    match anchor:
        "center": x = (area.x-size.x)*.5
        "right": x = maxf(area.x-size.x-gutter,0.)
    var y := maxf(top,(area.y-size.y)*.5-(0 if _plain else U.px(U.GAP)))
    match String(_layout.get("align", "")):
        "top": y = top
        "center": y = maxf(top,(area.y-size.y)*.5)
        "bottom": y = maxf(top,area.y-size.y-bottom)
    position = Vector2(x,y)
    if _bars:
        # The Menu window's rect, so moving between the Menu and Settings keeps the frame
        # still. The open animation scales about the centre; keep the drawn frame in place.
        var frame := shell_rect(get_viewport())
        size = frame.size / zoom
        pivot_offset_ratio = Vector2(.5,.5)
        position = frame.position - (pivot_offset + size * pivot_offset_ratio) * (1. - zoom)
        _size_navigation_icons(zoom)
    var compact := size.x - _sidebar_width < U.px(U.LIMIT)*2. or size.y < U.px(U.TILE_XL)*3.
    _side_inset = U.px(U.LG) if _plain else U.px(U.LG if compact else U.SECTION) + U.px(U.SNUG) - U.px(U.SELECT)
    _set_side_insets(_trail_pad)
    _set_side_insets(_heading_pad)
    _set_side_insets(_body_pad,U.scroll_thickness())
    if _footer_pad: _set_side_insets(_footer_pad)
    _menu_pad.add_theme_constant_override("margin_top",U.px(U.LG if _plain else U.XXL))
    _menu_pad.add_theme_constant_override("margin_bottom",U.px(U.LG if compact or _plain else U.XXL))
    if _navigation_mode == "rail": _fit_rail(gutter)
    if not rail.visible: _tip.hide()
    if not _plain: _size_perch()
    _fit_labeled_navigation()
    size_title()
    _positioning = false
    _restore_navigation_focus(focused_key,keyboard_focus)


## The Settings categories, by the names the current HUD uses.
static func tabs() -> Dictionary:
    return BARS_SETTINGS if BarsKit.active() else SETTINGS


## The bar Menu window's frame, in overlay units (see BarsKit.window_rect).
static func shell_rect(viewport: Viewport) -> Rect2:
    BarsKit.measure(viewport)
    var px := BarsKit.window_rect(Vector2(1280, 800))
    return Rect2(px.position / BarsKit.density, px.size / BarsKit.density)


## How much smaller than the canvas this window draws: 1 except under the bar
## HUD, where body text matches the bars' (14 px at the reference size, never
## under 13) and the window keeps the same size on screen.
func _zoom() -> float:
    if not _bars or not is_inside_tree(): return 1.
    var density := maxf(.01,get_viewport().get_final_transform().get_scale().y)
    var body_px := U.px(U.BODY) * density
    var target := maxf(13.,BARS_BODY_PX * BarsKit.scale)
    # Captions are the smallest common text: keep them at the bars' 12 px floor too.
    var caption := U.scaled(U.CAPTION, "font") * density
    return clampf(maxf(target / maxf(1.,body_px), float(BarsKit.TYPE_FLOOR) / maxf(1.,caption)),.5,1.5)


## Draw an option list from this window at the bars' type size.
func _shrink_list(node: Node) -> void:
    if not node is OptionButton or not is_ancestor_of(node): return
    var density := maxf(.01,get_viewport().get_final_transform().get_scale().y)
    var popup: PopupMenu = node.get_popup()
    popup.add_theme_font_size_override(&"font_size",roundi(maxf(13.,BARS_BODY_PX * BarsKit.scale) / density))
    popup.add_theme_constant_override(&"v_separation",roundi(BarsKit.of(10) / density))
    popup.add_theme_constant_override(&"item_start_padding",roundi(BarsKit.of(10) / density))
    popup.add_theme_constant_override(&"item_end_padding",roundi(BarsKit.of(10) / density))


func _size_navigation_icons(zoom: float) -> void:
    var density := maxf(.01,get_viewport().get_final_transform().get_scale().y)
    var side := roundi(maxf(12.,BARS_NAV_ICON_PX * BarsKit.scale) / (density * zoom))
    for button: Button in navigation.values():
        if button.has_meta(&"tab_title"): continue
        button.add_theme_constant_override(&"icon_max_width",side)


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
    if _navigation_mode == "sidebar":
        _side.visible = _sidebar_width > 0
        # The scroll viewport needs breathing room for the focus ring. Put
        # it in the book's margin so the first row lines up with the title.
        _side.add_theme_constant_override("margin_top",-U.px(U.SM))
        _side.add_theme_constant_override("margin_left",U.px(U.LG))
        _side.add_theme_constant_override("margin_right",0)
    elif _side:
        var leading := _navigation_mode == "leading"
        _side.add_theme_constant_override("margin_top",0)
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
    var x := -float(U.px(U.SM)) if (not _searching and _current == key) or _hover == key or button.has_focus() else 0.
    if _motion.get(key) and _motion[key].is_valid(): _motion[key].kill()
    if animate and button.visible and not is_equal_approx(x,button.position.x):
        _motion[key] = U.motion(button,func(value: float): button.position.x = value,button.position.x,x,.12)
    else:
        button.position.x = x
