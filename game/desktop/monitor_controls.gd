extends CanvasLayer
## The picker is made of ordinary island controls. It never owns window
## handles, capture pixels or Windows focus.
const U = preload("res://ui/paint.gd")
const SIDEBAR := 554.
const DOCK := &"desktop.monitor_dock"
const WINDOWS_APPS := [
    ["notepad", "Notepad", "edit"], ["calculator", "Calculator", "grid"],
    ["explorer", "Files", "folder"], ["code", "VS Code", "editor"],
    ["chrome", "Chrome", "desktop_browser"], ["edge", "Edge", "browser"],
    ["t3", "T3 Code", "t3"], ["wechat", "WeChat", "wechat"]
]
const MAC_APPS := [
    ["claude", "Claude Code", "claude"], ["claude_chat", "Claude Desktop", "claude"],
    ["textedit", "TextEdit", "edit"], ["calculator", "Calculator", "grid"],
    ["finder", "Finder", "folder"], ["code", "VS Code", "editor"],
    ["safari", "Safari", "browser"], ["chrome", "Chrome", "desktop_browser"],
    ["terminal", "Terminal", "laptop"], ["notes", "Notes", "edit"]
]
var mac := OS.get_name() == "macOS"
var _native := false
var _display_request := 0
var _preparing := false
var shortcuts: Array = MAC_APPS if mac else WINDOWS_APPS
var _access: Button
const Apps = preload("res://desktop/linux_apps.gd")
const BarsKit = preload("res://ui/bars/kit.gd")
var _shortcut_grid: GridContainer
var desk
var nested := preload("res://desktop/platform.gd").wayland()
var _launch_name := ""
var root: Control
var _waiting := false
var in_place: Button
var show_native: Button
var search: LineEdit
var list: VBoxContainer
var scroll: ScrollContainer
var count: Label
var title: Label
var status: Label
var switcher: Button
var stop: Button
var _arrange: Button
var available: Array = []
var _refresh := 0.
var _launch_ids := {}
var _launched := 0.
var _message := ""
var _message_time := 0.
var _ui_pressed := false
var _cursor := ""
var _markers := {}
var _add_buttons := {}
var _choose_app: Button

func setup(owner_node) -> void:
    desk = owner_node
    layer = 16
    root = U.layer(self)
    root.theme = U.theme()

func clear() -> void:
    if _preparing:
        _display_request += 1
        _preparing = false
        desk.feeds._call("cancel_display")
    _native = false
    if _waiting:
        _waiting = false
        desk.feeds.cancel_launch()
    U.clear(root)
    search = null
    status = null
    switcher = null
    _arrange = null
    title = null
    stop = null
    available.clear()
    _launch_ids.clear()
    _message = ""
    _message_time = 0.
    _ui_pressed = false
    _cursor = ""
    _markers.clear()
    _add_buttons.clear()
    _choose_app = null
    _launched = 0.

func accepts(event: InputEvent) -> bool:
    # The GUI owns gestures that start on a button or scroll bar, even if the
    # cursor leaves the sheet while the user is holding the mouse down.
    if _ui_pressed:
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
            _ui_pressed = false
        elif event is InputEventMouseMotion and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
            _ui_pressed = false
        return true
    for control: Control in root.get_children():
        if control.visible and control.mouse_filter != Control.MOUSE_FILTER_IGNORE and control.get_global_rect().has_point(event.position):
            if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
                _ui_pressed = true
            return true
    return false

func warning(text: String) -> void:
    if desk.flat.visible:
        desk.flat.warn(text)
    _message = text
    _message_time = 4.

func tick(dt: float, info: Dictionary, keyboard: bool) -> void:
    if _waiting:
        var reply: Dictionary = desk.feeds.launch_status()
        if not reply.get("pending", false):
            _waiting = false
            if reply.get("token", ""):
                _bind(reply.token)
                return
            warning(reply.get("error", L10n.text("Choose the window when it appears.")))
    if is_instance_valid(search) and not _waiting:
        _refresh -= dt
        var was_new := _launched > 0.
        _launched -= dt
        if was_new and _launched <= 0.:
            _rows(false)
        if _refresh <= 0. and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
            refresh()
    if _markers:
        _place_markers()
    if not is_instance_valid(status):
        return
    _message_time -= dt
    if _native:
        title.text = L10n.text("Mac desktop")
        status.text = _message if _message_time > 0. else L10n.text("Open real windows above the island.")
        return
    var name_text: String = info.get("title", "")
    if name_text.is_empty():
        name_text = info.get("exe", "Screen %d" % (desk.selected + 1))
    if nested and info.has("kind"):
        name_text = desk.workspace.sessions.window_title(info)
    title.text = name_text
    title.tooltip_text = name_text
    title.mouse_filter = Control.MOUSE_FILTER_PASS
    var state: String = info.get("state", "")
    var words := ""
    match state:
        "live":
            if info.get("offscreen", false) and info.get("age_ms") != null and float(info.age_ms) > 2500.:
                words = L10n.text("Window off-screen. Move it onto a display if it stops updating.")
            elif keyboard or search:
                var kind := "Screen "+str(desk.selected+1) if nested else str(info.get("exe", "Live")).get_file()
                words = "%s   ·   %d × %d" % [kind, info.get("width", 0), info.get("height", 0)]
            else:
                words = L10n.text("Click the screen to give it keyboard focus.")
        "starting": words = L10n.text("Connecting to the window…")
        "minimized": words = L10n.text("Minimized. Restore this window on your desktop.")
        "paused": words = L10n.text("Capture paused. Restore the window on your desktop.")
        "closed": words = L10n.text("Window closed. Choose another.")
        "error": words = info.get("error", L10n.text("Window unavailable."))
        _: words = L10n.text("Choose an open window or launch an app.")
    if nested and info.get("suspended",false): words = L10n.text("Minimized to dock")
    if _waiting:
        words = L10n.text("Opening %s…") % _launch_name
    elif _message_time > 0.:
        words = _message
    status.text = words
    status.tooltip_text = words
    status.mouse_filter = Control.MOUSE_FILTER_PASS
    if switcher:
        switcher.visible = state in ["live", "starting", "paused", "minimized"]
        in_place.visible = switcher.visible and desk.wearing_visor() and desk.screens[desk.selected].area == desk.app.db.area
        show_native.visible = switcher.visible
        stop.visible = not info.is_empty() and not info.get("suspended",false)
        if nested: switcher.text = L10n.text("Restore") if info.get("suspended",false) else L10n.text("Flat")

func picker(ids: Array[int], info: Dictionary) -> void:
    _native = mac and desk.mac_desktop != null and not desk.mac_desktop.projecting
    var body := U.sheet(root, U.PAPER, U.R_FRAME, U.XL, U.XL)
    body.name = "WindowPicker"
    body.anchor_left = 1.
    body.anchor_right = 1.
    body.anchor_bottom = 1.
    body.offset_left = -SIDEBAR + 26.
    body.offset_right = -26.
    body.offset_top = 26.
    body.offset_bottom = -26.
    var page := U.col(body, U.MD)
    var header := U.row(page, U.GAP)
    U.texture(header, U.Art.icon("computer"), U.BADGE)
    var label: String = desk.workspace.title(desk.workspace.computer) if nested else (L10n.text("Mac screens") if mac else L10n.text("Desktop screens"))
    if mac: label = L10n.text("Mac desktop") if _native else L10n.text("In-game apps")
    if BarsKit.active(): _bars_title(header,label)
    else: U.trim(U.txt(header,label,U.LEAD if nested else U.TITLE,U.DARK,U.HEAVY)).tooltip_text = label
    if mac and desk.mac_desktop and desk.layout.pending < 0:
        var toggle := U.button(header,L10n.text("In-game apps") if _native else L10n.text("Mac desktop"),desk.mac_desktop.switch_picker,_soft(), _accent(),"", U.COMPACT)
        toggle.name = "MacPickerMode"
        toggle.tooltip_text = L10n.text("Open apps inside the island") if _native else L10n.text("Return connected windows to the Mac desktop")
    if nested:
        U.round_btn(header,"find",L10n.text("Launcher    ") + desk.workspace.keys.hint("quick_find",L10n.text("Ctrl + Alt + K")),desk.app.open.bind("launcher"),U.ACTION,_soft(), _accent()).name = "AllWork"
    var adding: bool = desk.layout.pending >= 0
    U.round_btn(header, "close", L10n.text("Back to layout    Esc") if adding else L10n.text("Back to the island    Esc"), desk.cancel_picker, U.ACTION, U.FOG)
    var strip := U.scroll(page, 0., true)
    strip.size_flags_vertical = Control.SIZE_FILL
    strip.visible = not _native
    var tabs := U.row(strip, U.SNUG)
    for id in ids:
        var selected: bool = desk.selected == id
        # Under the bar HUD a screen is the dock's desk tile: neutral, selected fill when current.
        var tab: Button = _desk_tile(tabs, str(id + 1), desk.pick_window.bind(id), selected) if BarsKit.active() else \
            U.button(tabs, str(id + 1), desk.pick_window.bind(id), U.PINE if selected else U.FOG, U.WHITE if selected else U.DARK, "", U.TOOL, U.SNUG, U.R_SMALL, U.BODY)
        tab.name = "Screen%d" % (id + 1)
        if not BarsKit.active(): tab.custom_minimum_size.x = 39.
        tab.tooltip_text = L10n.text("Screen %d   ·   %s") % [id + 1, desk.feeds.info(id).get("title", L10n.text("Empty"))]
        if selected: strip.ensure_control_visible.call_deferred(tab)
    if not adding and (desk.can_allocate_screen() or desk.layout.free_slot(desk.selected) >= 0):
        U.round_btn(tabs, "plus", L10n.text("Add a screen"), _add, U.TOOL, _soft(), _accent()).name = "AddScreen"
    var current := U.sheet(page, U.WHITE, U.R_CARD, U.MD, U.GAP)
    var row := U.row(current, U.SM)
    var names := U.stretch(U.col(row, 0))
    title = U.trim(U.txt(names, "", U.LEAD, U.INK, U.HEAVY))
    status = U.trim(U.txt(names, "", U.SMALL, U.SOFT, U.REGULAR))
    names.mouse_filter = Control.MOUSE_FILTER_PASS
    show_native = _platform_action(row, U.COMPACT, U.FOG, _accent())
    in_place = U.round_btn(row, "collapse", L10n.text("Use in the world"), desk.focus_screen.bind(desk.selected, false), U.COMPACT, U.FOG, _accent())
    switcher = U.button(row, L10n.text("Flat"), desk.focus_screen.bind(desk.selected), U.PINE, U.WHITE, "full", U.TOOL)
    stop = U.round_btn(row, "minus" if nested else "stop", L10n.text("Minimize to dock") if nested else (L10n.text("Return the window to the Mac") if mac else L10n.text("Stop capture and keep the app open")), desk.stop, U.TOOL, U.FOG, _accent())
    if _native:
        for button in [show_native,in_place,switcher,stop]: button.hide()
        desk.mac_desktop.layout_buttons(page)
    var heading := U.row(page, U.GAP)
    count = U.stretch(_section_label(heading, L10n.text("Open windows")) if BarsKit.active() else U.txt(heading, L10n.text("Open windows"), U.LEAD, U.INK, U.HEAVY))
    if mac:
        _access = U.button(heading, L10n.text("Allow access"), _mac_access, _soft(), _accent(), "", U.COMPACT)
        _access.name = "MacAccess"
    U.round_btn(heading, "reload", L10n.text("Refresh open windows"), refresh.bind(true), U.COMPACT, U.FOG, _accent()).name = "RefreshWindows"
    search = U.input(page, L10n.text("Find on this computer") if nested else L10n.text("Search by title or app"), "", U.ACTION)
    search.name = "FindWindow"
    if mac: search.placeholder_text = L10n.text("Find an open window or installed Mac app")
    search.tooltip_text = L10n.text("Use ↑ ↓ to select a window, then Enter to show it.")
    search.text_changed.connect(func(_words): _rows(true))
    if BarsKit.active():
        var ring := StyleBoxFlat.new()
        ring.bg_color = BarsKit.c("surface")
        ring.border_color = BarsKit.c("ink")
        ring.set_border_width_all(2)
        ring.set_corner_radius_all(int(BarsKit.n("control_radius_px") / _density()))
        ring.content_margin_left = BarsKit.of(12) / _density()
        ring.content_margin_right = ring.content_margin_left
        search.add_theme_stylebox_override("focus", ring)
    search.text_submitted.connect(_submit)
    scroll = U.scroll(page, 105.)
    list = U.stretch(U.col(scroll, U.XS))
    var launch := U.row(page, U.SM)
    var launch_words: String = L10n.text("New window") if nested else ((L10n.text("Open on Mac") if _native else L10n.text("Open in game")) if mac else L10n.text("Launch on PC"))
    U.stretch(_section_label(launch, launch_words) if BarsKit.active() else U.txt(launch, launch_words, U.LEAD, U.DARK, U.HEAVY))
    if nested:
        var cycle: String = desk.workspace.keys.hint("cycle",L10n.text("Ctrl + F8"))
        if cycle: U.txt(launch,cycle + L10n.text("   ·   Switch apps"),U.CAPTION,U.SOFT,U.REGULAR)
        var all := U.button(launch,L10n.text("All apps"),_library,_soft(), _accent(),"grid",U.COMPACT)
        all.name = "AllApps"
        all.tooltip_text = L10n.text("Search all installed Linux apps    ") + desk.workspace.keys.hint("all_apps",L10n.text("Ctrl + Alt + A"))
    elif mac: U.txt(launch,L10n.text("Search above for more apps"),U.CAPTION,U.SOFT,U.REGULAR)
    else: U.txt(launch,L10n.text("Calculator opens on this screen"),U.CAPTION,U.SOFT,U.REGULAR)
    _shortcut_grid = U.grid(page, 5 if nested or mac else 4, U.SNUG)
    populate_shortcuts()
    if nested: desk.app.modules.app_library.refresh()
    var footer := U.row(page, U.GAP)
    footer.visible = not _native
    if adding:
        U.stretch(U.button(footer, L10n.text("Back to layout"), desk.cancel_picker, U.PINE, U.WHITE, "back", U.LARGE))
    else:
        _arrange = U.button(footer, "", _arrange_screens, U.PINE, U.WHITE, "move", U.LARGE)
        U.stretch(_arrange)
        refresh_spatial()
    var remove := U.button(footer, L10n.text("Detach") if nested and Apps.running(info) else L10n.text("Remove screen"), _remove, U.FOG, U.INK, "minus" if nested else "trash", U.ACTION)
    remove.name = "RemoveScreen"
    remove.visible = not adding
    remove.tooltip_text = L10n.text("Detach this screen. Find the running app in the Launcher.    ") + desk.workspace.keys.hint("quick_find",L10n.text("Ctrl + Alt + K")) if nested else L10n.text("Remove this screen and stop its capture. The app stays open.")
    if nested and not adding: desk.app.plugins.call_hook(&"picker_profiles", [page])
    if BarsKit.active(): _bars_spacing(body, page)
    refresh(true)
    tick(0., info, false)
    search.grab_focus()
    U.pop(body, Vector2(17, 0))

func populate_shortcuts() -> void:
    if not is_instance_valid(_shortcut_grid): return
    if _shortcut_grid.columns==2: return
    var grid := _shortcut_grid
    U.clear(grid)
    var keys: Dictionary = desk.workspace.app_keys.assignments() if nested else {}
    for choice in (Apps.shortcuts() if nested else shortcuts):
        # Keep both rows available for everyday apps. Fishbowl is in All apps.
        if nested and choice[0]=="animation": continue
        var action := _launch.bind(choice[0])
        var tile := U.button(grid, "", action, U.WHITE, U.DARK, "", U.ROW_SM, 0, U.R_CONTROL)
        U.stretch(tile)
        tile.name = "Launch" + str(choice[0]).capitalize().replace(" ", "")
        tile.tooltip_text = (L10n.text("New %s window") if nested else ("Open %s here" if choice[0] == "calculator" else "Launch %s on this PC")) % choice[1]
        if mac:
            tile.tooltip_text = L10n.text("Open %s on this screen") % choice[1]
            if _native: tile.tooltip_text = L10n.text("Open %s on the Mac desktop") % choice[1]
            if choice[0] == "chrome":
                tile.tooltip_text = L10n.text("Open Chrome with the separate Nooken profile. Choose a regular window from the list above.")
        tile.accessibility_name = tile.tooltip_text
        var slot := U.col(tile, 0, BoxContainer.ALIGNMENT_CENTER)
        U.fill(slot)
        var art: TextureRect
        if BarsKit.active(): art = _app_tile(tile, slot, _icon(choice[2]))
        else:
            art = U.texture(slot, _icon(choice[2]), U.ICON_LG)
            art.size_flags_horizontal = U.MID
        if nested: desk.workspace.app_keys.bind_button(art,tile,choice[0],keys.get(choice[0],""))
        U.txt(slot, L10n.text("Claude") if choice[0]=="claude" else choice[1], U.CAPTION, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)

func _library() -> void:
    desk.app.open("app_library",{"owner":desk.workspace.computer,"slot":desk.selected,"new":true,"query":search.text})

func refresh_spatial() -> void:
    if not is_instance_valid(_arrange): return
    var wearing: bool = desk.wearing_visor()
    _arrange.visible = desk.spatial_available()
    _arrange.name = "ArrangeScreens" if wearing else "WearHeadset"
    _arrange.text = L10n.text("Arrange screens") if wearing else L10n.text("Wear VR headset")
    _arrange.tooltip_text = L10n.text("Arrange 3D screens") if wearing else L10n.text("Wear the headset and arrange 3D screens")
    _arrange.accessibility_name = _arrange.tooltip_text
    U.glyph_icon(_arrange, "move" if wearing else "visor", U.WHITE)
    # The button is made without words, which centres and stretches its icon over them.
    _arrange.expand_icon = false
    _arrange.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT

func _soft() -> StringName:
    return U.FOG if BarsKit.active() else U.MINT


## Accent ink for secondary buttons: the bars' ink under the bar HUD, so dark
## mode never turns them amber.
func _accent() -> StringName:
    return U.INK if BarsKit.active() else U.PINE


func _density() -> float:
    return maxf(.01, root.get_viewport().get_final_transform().get_scale().y)


## The picker's title as the bar windows draw one: 20 px semibold, then the
## computer's kind at 13 px in muted ink.
func _bars_title(header: Control, label: String) -> void:
    var parts := label.split(" · ", false, 1)
    var names := U.stretch(U.col(header, 0))
    names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    var first := Label.new()
    first.text = parts[0].strip_edges()
    first.tooltip_text = label
    first.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    first.clip_text = true
    first.add_theme_font_override(&"font", U.font(BarsKit.weight("control")))
    first.add_theme_font_size_override(&"font_size", roundi(BarsKit.type(20) / _density()))
    first.add_theme_color_override(&"font_color", BarsKit.c("ink"))
    names.add_child(first)
    if parts.size() > 1:
        var second := Label.new()
        second.text = parts[1].strip_edges()
        second.add_theme_font_override(&"font", U.font(BarsKit.weight("body")))
        second.add_theme_font_size_override(&"font_size", roundi(BarsKit.type(13) / _density()))
        second.add_theme_color_override(&"font_color", BarsKit.c("soft"))
        names.add_child(second)


## A section label as the Menu sidebar's group labels: 13 px semibold, muted.
## A plain Label, so Paint's appearance binding cannot reset its size.
func _section_label(parent: Control, words: String) -> Label:
    var label := Label.new()
    label.text = words
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(label)
    label.add_theme_font_override(&"font", U.font(BarsKit.weight("control")))
    label.add_theme_font_size_override(&"font_size", roundi(BarsKit.type(13) / _density()))
    label.add_theme_color_override(&"font_color", BarsKit.c("soft"))
    return label


## 16 px around the picker, 12 between its sections, 8 inside a group.
func _bars_spacing(body: Control, page: Control) -> void:
    var d := _density()
    var style := body.get_theme_stylebox("panel")
    if style:
        style = style.duplicate()
        for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: style.set_content_margin(side, BarsKit.of(16) / d)
        body.add_theme_stylebox_override("panel", style)
    page.add_theme_constant_override(&"separation", roundi(BarsKit.of(12) / d))
    for child in page.get_children():
        if child is BoxContainer: child.add_theme_constant_override(&"separation", roundi(BarsKit.of(8) / d))
    if is_instance_valid(_shortcut_grid):
        _shortcut_grid.add_theme_constant_override(&"h_separation", roundi(BarsKit.of(8) / d))
        _shortcut_grid.add_theme_constant_override(&"v_separation", roundi(BarsKit.of(8) / d))


## A screen tab drawn as the bar dock's desk tile.
func _desk_tile(parent: Control, words: String, action: Callable, selected: bool) -> Button:
    var density := maxf(.01, root.get_viewport().get_final_transform().get_scale().y)
    var side := BarsKit.n("cell_tile_px") / density
    var radius := int(BarsKit.tile_radius(BarsKit.n("cell_tile_px")) / density)
    var tab := Button.new()
    tab.text = words
    tab.focus_mode = Control.FOCUS_ALL
    tab.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    tab.pressed.connect(action)
    tab.add_theme_font_override(&"font", U.font(BarsKit.weight("title" if selected else "control")))
    tab.add_theme_font_size_override(&"font_size", roundi(BarsKit.type(14) / density))
    for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
        var face := StyleBoxFlat.new()
        face.set_corner_radius_all(radius)
        face.corner_detail = 12
        face.bg_color = BarsKit.c("selected" if selected or state.contains("pressed") else ("hover" if state == "hover" else "surface"))
        if state == "focus":
            face.bg_color = Color.TRANSPARENT
            face.border_color = BarsKit.c("ink")
            face.set_border_width_all(2)
        elif not selected and state in ["normal", "disabled"]: face.bg_color.a = 0.
        tab.add_theme_stylebox_override(state, face)
    for key: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
        tab.add_theme_color_override(key, BarsKit.c("ink" if selected else "soft"))
    tab.custom_minimum_size = Vector2(side, side)
    parent.add_child(tab)
    return tab


## A launcher button as Menu › Apps draws one: a 48 px neutral tile with the app's
## icon at 32 px, its name below, no outline.
func _app_tile(tile: Button, slot: Control, texture: Texture2D) -> TextureRect:
    var density := maxf(.01, root.get_viewport().get_final_transform().get_scale().y)
    for state in ["normal", "disabled"]: tile.add_theme_stylebox_override(state, StyleBoxEmpty.new())
    for state in ["hover", "pressed", "hover_pressed"]:
        var face := StyleBoxFlat.new()
        face.set_corner_radius_all(int(BarsKit.of(10) / density))
        face.bg_color = BarsKit.c("hover" if state == "hover" else "selected")
        tile.add_theme_stylebox_override(state, face)
    var side := BarsKit.of(48)
    var art_side := BarsKit.of(32)
    var frame := Panel.new()
    var style := StyleBoxFlat.new()
    style.bg_color = BarsKit.c("tile_system")
    style.border_color = BarsKit.c("tile_line")
    style.set_border_width_all(1)
    style.set_corner_radius_all(int(BarsKit.tile_radius(side) / density))
    style.corner_detail = 12
    frame.add_theme_stylebox_override("panel", style)
    frame.custom_minimum_size = Vector2.ONE * side / density
    frame.size_flags_horizontal = U.MID
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    slot.add_child(frame)
    var art := TextureRect.new()
    art.texture = BarsKit.resampled(texture, art_side)
    art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    art.mouse_filter = Control.MOUSE_FILTER_IGNORE
    frame.add_child(art)
    art.position = Vector2.ONE * (side - art_side) * .5 / density
    art.size = Vector2.ONE * art_side / density
    return art


func _arrange_screens() -> void:
    if desk.wearing_visor() or desk.request_spatial_view(true): desk.edit()

func _icon(key: String, glyph_paint: Variant = U.PINE) -> Texture2D:
    if nested and Apps.uses_native_icon(key): return desk.app.ui.badge(key,glyph_paint)
    var resource := "res://assets/badges/" + key + ".svg"
    return U.badge_texture(resource) if ResourceLoader.exists(resource) else U.glyph_texture(key,glyph_paint)

func window_icon(item: Dictionary, glyph_paint: Variant = U.PINE) -> Texture2D:
    var kind := Apps.presentation_kind(item)
    if nested: return _icon(Apps.choice(kind)[2],glyph_paint)
    var exe := str(item.get("exe", "")).get_file().to_lower()
    for choice in shortcuts:
        var calculator: bool = choice[0] == "calculator" and ("calc" in exe or item.get("calculator", false))
        if choice[0] == kind or str(choice[0]) in exe or calculator:
            return _icon(choice[2],glyph_paint)
    return _icon("laptop",glyph_paint)

func _add() -> void:
    var id: int = desk.layout.free_slot(desk.selected)
    if id < 0: id = desk.add_screen()
    if id >= 0:
        desk.pick_window(id)

func _remove() -> void:
    desk.remove_screen(desk.selected)
    var ids: Array = desk._local_ids()
    if nested:
        # Do not jump to a different project's monitor when this was the
        # selected computer's last screen. Reattach from here or Quick find.
        desk.workspace.pick(desk.workspace.computer)
        return
    if ids: desk.pick_window(ids[0])

func _mac_access() -> void:
    if _native:
        desk.feeds._call("permissions",-1,"control")
        warning(L10n.text("Allow Accessibility for window placement."))
        return
    if desk.app.windows.is_fullscreen(): desk.app.windows.fullscreen(false)
    var state: Dictionary = desk.feeds._call("permissions")
    var screen := not bool(state.get("screen", false))
    desk.feeds._call("permissions", -1, "screen" if screen else "control")
    warning(L10n.text("Allow Screen Recording and reopen Nooken.") if screen else L10n.text("Allow Accessibility to use the mouse and keyboard."))
    refresh(true)

func refresh(force := false) -> void:
    _refresh = .6 if _launched > 0. else 1.8
    if mac and not _native and is_instance_valid(_access):
        var access: Dictionary = desk.feeds._call("permissions")
        _access.visible = not (access.get("screen",false) and access.get("control",false))
        _access.text = L10n.text("Allow control") if access.get("screen",false) else L10n.text("Allow viewing")
        _access.tooltip_text = L10n.text("Use Accessibility to send input to the selected Mac window.") if access.get("screen",false) else L10n.text("Screen Recording lets Nooken show windows you select.")
    var choices: Array
    if _native: choices = desk.mac_desktop.windows(_access)
    elif nested: choices = desk.workspace.windows_at(desk.workspace.computer)
    else: choices = desk.feeds.windows()
    if not _native and "last_problem" in desk.feeds and desk.feeds.last_problem:
        warning(desk.feeds.last_problem)
    if choices == available and not force:
        return
    available = choices
    _rows(force)

func _is_new(item: Dictionary) -> bool:
    return _launched > 0. and not _launch_ids.has(str(item.token))

func _filtered() -> Array:
    var result := []
    var query := search.text.strip_edges().to_lower()
    var words := query.split(" ",false)
    for item: Dictionary in available:
        if mac and item.get("launch", false) and query.is_empty(): continue
        var terms := str(item.title) + " " + str(item.exe)
        if _native: terms += " " + str(item.get("appName",""))
        if nested:
            if not Apps.numbers_match(item,words): continue
            var slot: int = desk.workspace.slot_for(item.token)
            if slot >= 0: terms += " screen "+str(slot+1)
            var prefix := words.find("screen")
            if prefix >= 0 and prefix+1 < words.size() and words[prefix+1].is_valid_int() and int(words[prefix+1]) != slot+1: continue
            terms += " running windows " + Apps.keywords(item) + " " + Apps.status(item,slot>=0)
            terms += " " + desk.workspace.sessions.nickname(item)
        var line := terms.to_lower()
        if not Array(words).all(func(word): return word in line): continue
        if _is_new(item):
            result.push_front(item)
        else:
            result.append(item)
    return result

func picker_key(event: InputEventKey) -> bool:
    if not event.pressed or event.keycode not in [KEY_UP, KEY_DOWN]:
        return false
    var options := []
    var index := -1
    for child in list.get_children():
        if child is Button and child.has_meta("window_token") and not child.disabled:
            if child.get_meta("window_token") == _cursor:
                index = options.size()
            options.append(child)
    if not options:
        return true
    var direction := 1 if event.keycode == KEY_DOWN else -1
    if index < 0 and direction < 0:
        index = 0
    var next: Button = options[posmod(index + direction, options.size())]
    _cursor = next.get_meta("window_token")
    search.grab_focus()
    for button: Button in options:
        _mark_row(button)
    scroll.ensure_control_visible(next)
    return true

func _mark_row(button: Button) -> void:
    var current: bool = button.get_meta("window_token") == _cursor and not button.disabled
    if current:
        button.add_theme_stylebox_override("normal", U.plate(U.SEA, U.R_CONTROL, 0, 0, 0, U.TEAL, U.FOCUS))
    else:
        button.add_theme_stylebox_override("normal", button.get_meta("rest_style"))

func _submit(_words: String) -> void:
    for child in list.get_children():
        if child is Button and child.has_meta("window_token") and not child.disabled and (child.get_meta("window_token") == _cursor or list.get_child_count() == 1):
            _bind(child.get_meta("window_token"))
            return
    if nested and search.text.strip_edges() and not _filtered():
        _library()
        return
    warning(L10n.text("Use ↑ ↓ to choose a window, then press Enter."))

func _rows(reset: bool) -> void:
    var old_scroll := scroll.scroll_vertical
    if reset:
        _cursor = ""
    U.clear(list)
    var matches := _filtered()
    count.text = L10n.text("Open windows   ·   %d") % matches.size()
    if _native: count.text = L10n.text("Running   ·   %d") % matches.size()
    if mac and not search.text.is_empty(): count.text = L10n.text("Results   ·   %d") % matches.size()
    if not matches:
        var empty := "No matches. Try a different title or app." if search.text else "Open an app below to use it on this screen."
        if nested and search.text.strip_edges():
            U.button(list,L10n.text("Search all installed apps"),_library,_soft(), _accent(),"find", U.ACTION).name = "SearchLibrary"
        else: U.wrap(U.txt(list, empty, U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    var bindings := {}
    for id in desk.screens:
        var info: Dictionary = desk.feeds.info(id)
        if info.get("token", "") and info.get("state") not in ["closed", "error"]:
            bindings[info.token] = id
    for item: Dictionary in matches:
        var token := str(item.token)
        var owner_id: int = bindings.get(token, -1)
        var active: bool = owner_id == desk.selected
        var button := U.button(list, "", _bind.bind(token), _soft() if active else U.WHITE, U.INK, "", U.ROW_SM, 0, U.R_CONTROL)
        button.set_meta("window_token", token)
        button.set_meta("rest_style", button.get_theme_stylebox("normal"))
        button.tooltip_text = str(item.title)
        button.accessibility_name = str(item.title)
        var row := U.row(button, U.GAP)
        U.fill(row, U.GAP)
        var exe := str(item.exe).get_file()
        U.texture(row, window_icon(item), U.ICON_LG)
        var names := U.stretch(U.col(row, U.TIGHT))
        var caption := str(item.title) if item.title else exe
        if nested:
            caption = desk.workspace.sessions.window_title(item)
            button.tooltip_text = caption
            button.accessibility_name = caption
        U.trim(U.txt(names, caption, U.SMALL, U.INK, U.HEAVY))
        var detail := L10n.text("Open in game") if mac and not _native and item.get("launch",false) else exe
        if item.get("native",false):
            if not item.get("window",false): detail = L10n.text("Switch to app")
        elif not item.get("launch",false):
            detail = "%s   ·   %d × %d" % [exe, item.width, item.height]
        if item.get("minimized", false) or item.get("suspended",false):
            detail = exe + "   ·   Minimized"
        if nested:
            detail = Apps.status(item,owner_id>=0)
            if owner_id<0: detail += L10n.text("   ·   Select to reattach")
            elif item.width and item.height: detail += "   ·   %d × %d" % [item.width,item.height]
        U.trim(U.txt(names, detail, U.CAPTION, U.SOFT, U.REGULAR))
        if owner_id >= 0 and not active:
            button.disabled = (not nested and not mac) or (desk.layout.pending >= 0 and owner_id == desk.layout.anchor)
            button.tooltip_text = (L10n.text("Focus screen %d") if nested else L10n.text("Stop capture on screen %d before moving this window.")) % (owner_id + 1)
            if nested and desk.layout.pending >= 0:
                button.tooltip_text = L10n.text("Already on the original screen") if button.disabled else L10n.text("Move this window here")
            U.badge(row, L10n.text("Screen %d") % (owner_id + 1), U.FOG, U.SOFT, U.CAPTION)
        else:
            if _is_new(item):
                U.badge(row, L10n.text("New"), U.SUN, U.DARK, U.CAPTION)
            U.glyph(row, "check" if active else "right", U.ICON_MD, _accent())
        if _cursor:
            _mark_row(button)
    scroll.set_deferred("scroll_vertical", 0 if reset else old_scroll)

func _launch(kind: String, display_name: String = "", url: String = "") -> void:
    if _native:
        desk.mac_desktop.open(kind,url)
        return
    if mac and desk.mac_desktop and kind in ["claude","claude_resume"]:
        var access: Dictionary = desk.feeds._call("permissions")
        if not access.get("screen",false) or not access.get("control",false):
            desk.app.toast(L10n.text("Opening on your Mac. Allow viewing and control to use it inside the island."),"claude")
            desk.mac_desktop.open(kind,url)
            return
    if nested:
        desk.workspace.launch("claude" if kind=="claude_resume" else kind,desk.workspace.computer,true,desk.selected,{"resume":kind=="claude_resume"})
        return
    if _waiting or _preparing:
        return
    var request: String = desk.mac_desktop.request(kind,url) if mac and desk.mac_desktop else kind
    var result: Dictionary = desk.feeds.launch(request)
    if result.has("error"):
        warning(result.error)
        return
    if result.get("token", ""):
        _bind(result.token)
        return
    if result.get("pending", false):
        _launch_name = display_name if display_name else kind.capitalize()
        _waiting = true
        search.clear()
        return
    _launch_ids.clear()
    for item in available:
        _launch_ids[str(item.token)] = true
    _launched = 12.
    search.clear()
    refresh(true)
    warning(L10n.text("Choose the window when it appears in the list."))

func _bind(token: String) -> void:
    if _preparing: return
    if _native:
        desk.mac_desktop.open(token)
        return
    if nested:
        desk.workspace.attach(token,desk.selected)
        return
    if mac:
        for item: Dictionary in available:
            if item.token == token and item.get("launch",false):
                _launch(token, item.title)
                return
    var current: Dictionary = desk.feeds.info(desk.selected)
    if current.get("token", "") == token and current.get("state", "") not in ["closed", "error"]:
        desk.focus_screen(desk.selected)
        return
    # Keep connected Mac apps on the virtual display when opening another.
    # An existing window always returns to its original in-game slot.
    var slot: int = desk.selected
    if mac and desk.layout.pending < 0:
        for id in desk.screens:
            if desk.assigned(id) and desk.feeds.info(id).get("token") == token:
                desk.focus_screen(id)
                return
        if desk.assigned(slot):
            slot = desk.layout.free_slot()
            if slot < 0: slot = desk.add_screen()
            if slot < 0:
                warning(L10n.text("Return a window to the Mac to free a screen."))
                return
            desk.screens[slot].area = desk.app.db.area
    if mac:
        var access: Dictionary = desk.feeds._call("permissions")
        if not access.get("screen") or not access.get("control"):
            warning(L10n.text("Allow viewing and control before connecting a window."))
            return
        _preparing = true
        var stamp := _display_request
        var end := Time.get_ticks_msec()+5000
        while true:
            var state: Dictionary = desk.feeds._call("prepare_display")
            if state.has("error") or Time.get_ticks_msec() > end:
                _preparing = false
                desk.feeds._call("cancel_display")
                warning(state.get("error",L10n.text("The app display did not become ready. Try Mac desktop.")))
                return
            if not state.get("pending",false): break
            warning(L10n.text("Connecting the app display…"))
            await get_tree().create_timer(.05).timeout
            if stamp != _display_request: return
        _preparing = false
    var result: Dictionary = desk.bind_window(slot, token)
    if mac: desk.feeds._call("cancel_display")
    if result.has("error"):
        warning(result.error)
        refresh()

func _platform_action(row: Control, size: StringName, bg: Variant, fg: Variant) -> Button:
    if nested:
        return U.round_btn(row, "close", L10n.text("Ask this Linux app to quit"), _show, size, bg, fg)
    return U.round_btn(row, "launch", L10n.text("Show on Mac desktop") if mac else L10n.text("Show on Windows desktop"), _show, size, bg, fg)

func _show() -> void:
    if nested:
        var reply: Dictionary = desk.feeds.close_app(desk.selected)
        if reply.has("error"):
            warning(reply.error)
        else:
            desk.focus_screen(desk.selected)
        return
    var reply: Dictionary = desk.feeds.show_on_desktop(desk.selected)
    if reply.has("error"):
        warning(reply.error)
    else:
        desk.leave()

func focus_bar(info: Dictionary) -> void:
    var body := U.sheet(root, DOCK, U.R_GROUP, U.MD, U.GAP)
    body.name = "ScreenControls"
    var row := U.row(body, U.SM)
    U.badge(row, str(desk.selected + 1), U.MINT, U.DARK, U.BODY)
    var names := U.stretch(U.col(row, U.TIGHT))
    title = U.trim(U.txt(names, "", U.BODY, U.WHITE, U.HEAVY))
    status = U.trim(U.txt(names, "", U.CAPTION, U.MINT, U.REGULAR))
    var shortcut: String = desk.workspace.keys.prefix_hint("desktop_screens","F8") if nested else "F8"
    U.button(row, L10n.text("Apps") if nested else L10n.text("Windows"), desk.pick_window.bind(desk.selected), U.GHOST, U.WHITE, "split", U.TOOL).tooltip_text = L10n.text("Select a different window    ") + shortcut
    U.round_btn(row, "full", L10n.text("Open flat window"), desk.focus_screen.bind(desk.selected), U.TOOL, U.GHOST, U.WHITE)
    U.round_btn(row, "move", L10n.text("Arrange screens"), desk.edit, U.TOOL, U.GHOST, U.WHITE)
    _platform_action(row, U.TOOL, U.GHOST, U.WHITE)
    U.round_btn(row, "minus" if nested else "stop",L10n.text("Minimize to dock") if nested else L10n.text("Stop capture and keep the app open"),desk.stop,U.TOOL,U.GHOST,U.WHITE)
    var back := U.button(row, L10n.text("Island"), desk.leave, _soft(), _accent(), "island", U.TOOL)
    back.name = "LeaveScreen"
    back.tooltip_text = desk.workspace.keys.prefix_hint("back","Shift + Esc") if nested else L10n.text("Esc")
    U.anchor(body, Control.PRESET_CENTER_BOTTOM, Vector2(1130, 64), Vector2(0, -13))
    tick(0., info, false)
    U.pop(body, Vector2(0, 10))

func editor() -> void:
    var body := U.sheet(root, U.PAPER, U.R_GROUP, U.MD, U.GAP)
    body.name = "ScreenLayout"
    var bar := U.row(body, U.SM)
    U.round_btn(bar,"minus",L10n.text("Make the selected screen smaller"),desk.layout.resize.bind(-1.),U.TOOL,_soft(), _accent()).name = "ShrinkScreen"
    title = U.txt(bar, "", U.BODY, U.INK, U.HEAVY)
    title.custom_minimum_size.x = 168
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    U.round_btn(bar,"plus",L10n.text("Make the selected screen larger"),desk.layout.resize.bind(1.),U.TOOL,_soft(), _accent()).name = "GrowScreen"
    U.button(bar, L10n.text("Face me"), _face, U.FOG, U.INK, "rotate", U.TOOL)
    var gather := U.button(bar, L10n.text("Gather here"), desk.arrange, U.FOG, U.INK, "group", U.TOOL)
    gather.name = "GatherHere"
    gather.tooltip_text = L10n.text("Curve screens around Kitt and keep their sizes")
    U.round_btn(bar, "undo", L10n.text("Undo layout changes"), desk.reset_edits, U.TOOL, U.FOG, U.INK)
    U.button(bar, L10n.text("Done"), desk.leave, U.PINE, U.WHITE, "check", U.TOOL).name = "DoneLayout"
    for id in desk.screens:
        var marker := U.key(root, str(id + 1), U.PAPER, U.DARK)
        marker.hide()
        _markers[id] = marker
    for direction: Vector2 in [Vector2.LEFT, Vector2.UP, Vector2.RIGHT]:
        var side := "above" if direction == Vector2.UP else ("left" if direction == Vector2.LEFT else "right")
        var hint := L10n.text("Add a matching screen ") + ("above" if side == "above" else "on the " + side)
        var button := U.round_btn(root, "plus", hint, desk.layout.add.bind(direction), U.TOOL, _soft(), _accent())
        button.name = "Add" + side.capitalize()
        button.accessibility_name = hint
        button.add_theme_stylebox_override("normal",U.plate(U.MINT,U.R_CARD,0,0,4,U.PINE,U.FOCUS))
        button.hide()
        _add_buttons[direction] = button
    _choose_app = U.button(root, L10n.text("Choose app"), _choose_pending, _soft(), _accent(), "plus", U.TOOL)
    _choose_app.name = "ChooseScreenApp"
    _choose_app.hide()
    edit_status()
    U.anchor(body, Control.PRESET_CENTER_TOP, Vector2.ZERO, Vector2(0, 28))
    var help := U.sheet(root, DOCK, U.R_GROUP, U.MD, U.MD)
    var row := U.row(help, U.SNUG)
    for pair in [["Drag", "Move"], ["Right drag", "Turn"], ["Shift + right drag", "Tilt"], ["Edge or wheel", "Resize"], ["Shift + wheel", "Depth"], ["Esc", "Cancel"]]:
        if pair[1] in ["Turn","Tilt"]: U.glyph(row,"turn_axis" if pair[1]=="Turn" else "tilt_axis",U.ICON_SM,U.SUN)
        U.key(row, pair[0])
        U.txt(row, pair[1], U.CAPTION, U.WHITE)
        U.gap(row, U.XXS)
    U.anchor(help, Control.PRESET_CENTER_BOTTOM, Vector2.ZERO, Vector2(0, -28))

func _face() -> void:
    desk.layout.face(desk.screens[desk.selected])
    edit_status()

func _choose_pending() -> void:
    if desk.layout.pending >= 0: desk.pick_window(desk.layout.pending)

func _place_markers() -> void:
    var camera: Camera3D = desk.lens
    for id in _markers:
        var marker: PanelContainer = _markers[id]
        var screen: Node3D = desk.screens[id]
        var top := screen.to_global(Vector3.UP * screen.aperture.y * .5)
        if not screen.visible or camera.is_position_behind(top):
            marker.hide()
            continue
        var at: Vector2 = desk.layout.label_position(camera.unproject_position(top), marker.size, root.size.y)
        marker.visible = at.is_finite()
        if marker.visible: marker.position = at
    var selected = desk.screens[desk.selected]
    var adding: bool = desk.layout.pending >= 0
    var ready: bool = not desk.spatial.busy() and desk.lens.ready_for_input()
    if not adding and selected.visible:
        desk.spatial.editor_handles(camera, selected)
    else:
        desk.spatial.hide()
    _choose_app.visible = adding and ready
    if _choose_app.visible:
        var target = desk.screens[desk.layout.pending]
        _choose_app.position = (camera.unproject_position(target.global_position) - _choose_app.size * .5).round()
    var can_add: bool = ready and selected.visible and desk.layout.can_add()
    var edges: Dictionary = desk.layout.open_edges(selected, PackedVector2Array(_add_buttons.keys())) if can_add else {}
    var center := camera.unproject_position(selected.global_position) if not edges.is_empty() else Vector2.ZERO
    for direction: Vector2 in _add_buttons:
        var button: Button = _add_buttons[direction]
        button.visible = edges.has(direction) and _position_add(button, direction, edges[direction], center, camera)

func _position_add(button: Button, direction: Vector2, world: Vector3, center: Vector2, camera: Camera3D) -> bool:
    if camera.is_position_behind(world): return false
    var at: Vector2 = desk.layout.button_position(root.size, center, camera.unproject_position(world), direction, button.size)
    if not at.is_finite(): return false
    button.position = at
    return true

func edit_status() -> void:
    for id in _markers:
        var bg := U.SUN if id == desk.selected else U.PAPER
        _markers[id].add_theme_stylebox_override("panel", U.plate(bg, U.R_SMALL, U.GAP, U.XS, 3, U.DARK, U.FOCUS))
    var turn: String = desk.spatial.turn_label()
    title.text = turn if turn else L10n.text("Screen %d   ·   %s") % [desk.selected + 1, desk.screens[desk.selected].size_label()]
