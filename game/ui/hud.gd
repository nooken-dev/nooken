extends CanvasLayer
const U=preload("res://ui/paint.gd")
const Config=U.Config
const Art=U.Art
const Ink=U.Ink
const Apps=preload("res://desktop/linux_apps.gd")
const ShortcutCatalog := preload("res://ui/hud_shortcut_catalog.gd")
# Use the same illustrations as the desk in the offline guide. Locally
# supplied artwork takes precedence and other installed apps keep their icons.
const APP_BADGES := {
    "chrome":"browser", "firefox":"browser", "nautilus":"drawer", "editor":"mousepad",
    "terminal":"terminal", "t3":"t3", "codex":"codex", "opencode":"opencode",
    "claude":"claude", "claude_chat":"claude", "calculator":"calculator"
}
const Tutorial := preload("res://ui/tutorial.gd")
const Book := preload("res://ui/menu_book.gd")
# A sheet keeps its dimensions when drilling into an island or Settings page.
# Project and file browsers have dedicated side-by-side work areas.
const MENU_PAGES := ["app_shortcuts","corner_settings","corner_desks","corner_preset",
    "corner_sites","islands","region_form","route","my_layouts","meeting_sources","meetings","chats",
    "claude_profile","models","codex_tasks","pip_activity"]
const WIDE_PAGES := ["projects","machine","archive","organize"]
const Motion := preload("res://ui/hud_motion.gd")
const PLAY_TRANSITION_LAYER := 17 # Above desktop windows and below the launcher.
const LAUNCHER_LAYER := 100 # Above desktop panels and below the app cursor.
var EDGE_MARGIN: float:
    get: return minf(Config.integer("ui.hud","bottom_shortcut_margin_px",38,0,64),roundf(play.size.x * .02))
const CORNER_SURFACE := &"hud.corner_background"
const PREFERENCES := "preferences.hud"
const EDGE_POSITIONS := ["auto", "top", "bottom"]
var app
var db
var screen:Control
var play:Control
var play_world: Control
var play_top: Control
var play_bottom: Control
var play_motion: Motion
var _play_hints: Control
var _play_canvas: CanvasLayer
var _play_tween: Tween
var _play_target := true
var _left: HBoxContainer
var _dock_bounds := Rect2()
var _dock_top := true
var _dock_docked := false
var _pockets_top := false
var _instruction_top := 0.
var action:Control
var overlay:Control
var _menu_overlay: Control
var _launcher_overlay: Control
var _window_panel: Control
var _window_entry: Tween
var _leaving: Control
var floating:Control
var notices:Control
var shade:ColorRect
var clock:Button
var settings_btn: Button
var _settings_label: Label
var _held: Button
var _held_title: Label
var _control_pockets := false
var _layout_queued := false
var stamp:Label
var date:Label
var clock_source: Callable
var corner:Label
var quickbar:HBoxContainer
var status_text:Label
var task_bar:Button
## Asks the player to sign in on hotel, café and office Wi-Fi.
var wifi_signin := preload("res://ui/wifi_signin.gd").new()
var removable_drives := preload("res://desktop/removable_drives.gd").new()
var info:PanelContainer
var info_text:Label
var instruction:PanelContainer
var instruction_text:Label
var prompt_label:Label
var caller:Button
var pocket_btn:Button
var phone_btn:Button
signal clock_changed
signal agent_status_changed(summary: String, count: int)
signal notice_posted(message: String, icon: String)
signal pockets_moved
var corner_btn:Button
var tutorial: Tutorial
var shortcuts := preload("res://ui/hud_shortcuts.gd").new()
var widgets := preload("res://ui/hud_widgets.gd").new()
var _keycaps := {}
var clipboard:Control
var _ticks:=0.
var quick:Array=[]
var current:=""
var highlight:=""
var toast_node:Control
var fade:ColorRect
var age:=0.
var has_job:=false
var _clock_stamp:=""
var _hovered:=""
var current_hint:Label
var badge_clock:Control

func setup(controller):
    app=controller
    db=app.db
    # The expanded canvas often lands between pixel sizes (e.g. 1.125 at
    # 1080p). Give text a full second sample per axis before filtering.
    # Keep native HiDPI sampling when it already exceeds that density.
    get_viewport().size_changed.connect(_sample_interface)
    _sample_interface()
    layer=10
    screen=U.layer(self)
    screen.theme=U.theme()
    U.watch_appearance(self)
    _play_canvas=CanvasLayer.new()
    _play_canvas.layer=layer-1
    screen.add_child(_play_canvas)
    visibility_changed.connect(func(): _play_canvas.visible=visible)
    play=U.layer(_play_canvas)
    play.theme=screen.theme
    play_world=U.layer(play)
    play_top=U.layer(play)
    play_bottom=U.layer(play)
    _play_hints=U.layer(play)
    play_motion=Motion.new(play,play_top,play_bottom,[play_world,_play_hints])
    action=U.layer(screen)
    _menu_overlay=U.layer(screen)
    overlay=_menu_overlay
    var launcher_canvas := CanvasLayer.new()
    launcher_canvas.layer=LAUNCHER_LAYER
    screen.add_child(launcher_canvas)
    visibility_changed.connect(func(): launcher_canvas.visible=visible)
    _launcher_overlay=U.layer(launcher_canvas)
    _launcher_overlay.theme=screen.theme
    floating=U.layer(screen)
    if app.feeds.nested:
        # Keep notifications in the visible workspace. They never take input.
        var updates=CanvasLayer.new()
        updates.layer=29
        add_child(updates)
        notices=U.layer(updates)
        notices.theme=screen.theme
        notices.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_DISABLED
    else:
        notices=U.layer(screen)
    _hud()
    var drive_overlay := U.layer(notices.get_parent())
    drive_overlay.theme = screen.theme
    add_child(removable_drives)
    removable_drives.setup(app,drive_overlay)
    fade=ColorRect.new()
    U.bind_color(fade,^"color",&"hud.transition_cover")
    fade.mouse_filter=Control.MOUSE_FILTER_IGNORE
    fade.modulate.a=0.
    screen.add_child(fade)
    U.fill(fade)
    db.changed.connect(_on_items)
    app.service.notice.connect(toast)
    app.service.agent_changed.connect(agent_status)
    Config.watch(self,["ui.hud","ui.sizing",U.METRICS],_refresh_hud_layout)
    Config.watch(self,[PREFERENCES,"profile"],_queue_hud_layout)
    U.watch_palette(self,_restyle_pocket_shapes)
    _restyle_pocket_shapes()
    play.resized.connect(_queue_hud_layout)
    agent_status(db.active)
    refresh_bar()

func _sample_interface() -> void:
    var viewport := get_viewport()
    var scale := viewport.get_final_transform().get_scale().y
    viewport.oversampling_override = 2.0 if scale < 2.0 else 0.0

func badge(id: String, glyph_paint: Variant = U.PINE) -> Texture2D:
    if id.begins_with("agent_apps/"): return load("res://assets/badges/" + id)
    if Apps.uses_native_icon(id):
        var custom := Apps.custom_icon(id)
        if custom: return custom
        var kind := id.trim_prefix("app_")
        if not APP_BADGES.has(kind):
            var texture := Apps.native_icon(id)
            return texture if texture else U.glyph_texture(Apps.icon_fallback(id),glyph_paint)
        id = APP_BADGES[kind]
    var path="res://assets/badges/"+id+".svg"
    return U.badge_texture(path) if ResourceLoader.exists(path) else U.glyph_texture(id,glyph_paint)


func shortcut_texture(icon: String) -> Texture2D:
    var symbol: String = ShortcutCatalog.CONTROL_SYMBOLS.get(icon, "")
    return U.glyph_texture(symbol,U.INK) if symbol else badge(icon,U.INK)


func _style_shortcut(c: Button, bg: Variant, radius: Variant, hover: Variant = &"hud.shortcut_hover") -> void:
    var face: Variant = U.FACE if bg == U.PAPER else bg
    if c.text.is_empty():
        U.style_shortcut(c,false,radius,face)
    else:
        U.style_button(c,face,U.INK,U.R_SMALL,U.MD,&"hud.shortcut_border",true,U.BUTTON_TILE_OUTLINE,U.XS)
    var hovered: StyleBoxFlat = c.get_theme_stylebox("hover")
    U.bind_color(hovered,^"bg_color",hover)
    U.bind_color(hovered,^"border_color",&"hud.shortcut_hover_border","border")


func shortcut_side(top := true, compact := false) -> int:
    var base: int
    if not top: base = Config.integer("ui.hud","bottom_shortcut_size_px",66,34,88)
    elif compact: base = Config.integer("ui.hud","compact_shortcut_size_px",53,34,70)
    else: base = Config.integer("ui.hud","large_shortcut_size_px",66,36,88)
    # The stock 66 px face follows the reference viewport, with a floor on small screens.
    var scale := clampf(play.size.x / 1920.,.8,1.)
    return roundi(base * scale * shortcuts.icon_scale())


func _shortcut(row:Control,app_id:String,key_text:String,action:Callable,tip:String,top:=true,compact:=false,selected:=false)->Button:
    var has_custom_art := Apps.uses_native_icon(app_id) and Apps.custom_icon(app_id) != null
    var bare: bool = has_custom_art and not shortcuts.appearance.custom_icon_circles
    var radius: Variant = U.R_CARD if not has_custom_art else roundi(U.control_size(shortcut_side(top,compact)) * .5)
    var b=U.button(row,"",action,U.FACE,U.INK,"",0,0,radius)
    b.tooltip_text=tip
    b.accessibility_name=tip
    if bare:
        var clear := U.plate(U.CLEAR,0)
        for state in ["normal","hover","pressed","hover_pressed","disabled"]:
            b.add_theme_stylebox_override(state,clear)
        b.add_theme_stylebox_override("focus",U.focus_ring(U.R_TRACK))
    elif selected:
        U.style_shortcut(b,true,radius)
    else:
        _style_shortcut(b,U.FACE,radius)
    var pic=U.texture(b,null,0)
    U.bind_icon(pic,shortcut_texture.bind(app_id))
    pic.name="ShortcutIcon"
    _size_shortcut(b,top,compact,bare)
    if key_text and not bare:
        _hotkey(b,key_text)
    return b

func _hotkey(button: Button, words: String, host: Control = null) -> PanelContainer:
    var cap := U.key(host if host else button,words,U.FRAME_RIM,U.KEYCAP,&"hud.keycap_border")
    cap.name = "Hotkey"
    if host is Container: return cap
    var place := func():
        var overhang := Vector2(U.px(U.SNUG),U.px(U.SM))
        if host:
            overhang = Vector2.ZERO
        elif is_instance_valid(quickbar) and quickbar.is_ancestor_of(button):
            # Top pockets hang their keycaps toward the island, away from the screen edge.
            if not _pockets_top: overhang.y = minf(overhang.y,hud_margin("quickbar_margin_bottom_px",true))
        elif play_bottom.is_ancestor_of(button):
            overhang = overhang.min(shortcut_margin(false))
        elif not _left.is_ancestor_of(button):
            overhang.x = minf(overhang.x,shortcut_margin(true).x)
        U.anchor(cap,Control.PRESET_BOTTOM_RIGHT,Vector2.ZERO,overhang)
    cap.minimum_size_changed.connect(place)
    place.call()
    return cap


func _size_shortcut(button: Button, top := true, compact := false, bare := false) -> void:
    if not is_instance_valid(button): return
    var side := roundi(U.control_size(shortcut_side(top,compact)))
    var picture: TextureRect = button.get_node("ShortcutIcon")
    var ink_symbol := picture.texture != null and picture.texture.has_meta(Ink.LINE_GLYPH)
    var artwork: int
    if not top: artwork = Config.integer("ui.hud","bottom_shortcut_icon_size_px",50,20,80)
    elif compact: artwork = Config.integer("ui.hud","compact_shortcut_icon_size_px",40,20,62)
    else: artwork = Config.integer("ui.hud","large_shortcut_icon_size_px",50,24,80)
    var scale := clampf(play.size.x / 1920.,.8,1.)
    var icon_width: float = U.px(U.ICON_LG) if ink_symbol else artwork * U.scale_for("icon")
    var icon_size := side if bare else mini(side - U.px(U.SM),roundi(icon_width * scale * shortcuts.icon_scale()))
    button.custom_minimum_size = Vector2.ONE * side
    picture.custom_minimum_size = Vector2.ONE * icon_size
    U.anchor(picture,Control.PRESET_CENTER,picture.custom_minimum_size)


func _queue_hud_layout() -> void:
    if _layout_queued: return
    _layout_queued = true
    _refresh_hud_layout.call_deferred()


func _refresh_hud_layout() -> void:
    _layout_queued = false
    _size_shortcut(phone_btn)
    U.separation(_left,hud_gap("phone_gap_px",U.LG))
    _place_left()
    refresh_bar()
    if not shortcuts.pins.is_empty(): shortcuts.rebuild()

# Docked reports a dock with items at that edge, including an auto-hidden dock
# between reveals. Auto pockets therefore stay put while the dock slides.
func reserve_dock(bounds: Rect2, top: bool, docked := bounds.has_area()) -> void:
    if _dock_bounds == bounds and _dock_top == top and _dock_docked == docked: return
    _dock_bounds = bounds
    _dock_top = top
    _dock_docked = docked
    if pockets_on_top() != _pockets_top: refresh_bar()
    else: _position_quickbar()
    widgets.reflow()
    shortcuts.relayout.call_deferred()
    arrange_hud()

func dock_clearance() -> float:
    if not _dock_bounds.has_area(): return 0.
    return _dock_bounds.end.y if _dock_top else play.size.y - _dock_bounds.position.y

func bottom_dock_visible() -> bool:
    return not _dock_top and _dock_bounds.has_area()


func pockets_position() -> String:
    var saved: Variant = db.settings.get("pockets_position")
    return Config.preferred({"pockets_position": saved if saved in EDGE_POSITIONS else null},
        PREFERENCES,"pockets_position","auto",EDGE_POSITIONS)


func pockets_on_top() -> bool:
    match pockets_position():
        "top": return true
        "bottom": return false
    return not _dock_top and _dock_docked


func set_pockets_position(edge: String) -> void:
    if edge not in EDGE_POSITIONS or Config.prefers_file(PREFERENCES,"pockets_position"): return
    db.settings.pockets_position = edge
    db.remember()
    refresh_bar()


func sharing_position() -> String:
    var saved: Variant = db.settings.get("sharing_position")
    return Config.preferred({"sharing_position": saved if saved in EDGE_POSITIONS else null},
        PREFERENCES,"sharing_position","auto",EDGE_POSITIONS)


func set_sharing_position(edge: String) -> void:
    if edge not in EDGE_POSITIONS or Config.prefers_file(PREFERENCES,"sharing_position"): return
    db.settings.sharing_position = edge
    db.remember()


func sharing_indicator_position(extent: Vector2) -> Vector2:
    var preference := sharing_position()
    return _edge_indicator_position(extent,preference == "top" or (preference == "auto" and not _dock_top),.5)


func drive_indicator_position(extent: Vector2) -> Vector2:
    return _edge_indicator_position(extent,true,1.)


func _edge_indicator_position(extent: Vector2, top: bool, alignment: float) -> Vector2:
    var gap := U.px(U.SM)
    var bounds := notices.get_global_rect().grow(-gap)
    var last := (bounds.end - extent).max(bounds.position)
    var origin := Vector2(lerpf(bounds.position.x,last.x,alignment),bounds.position.y if top else last.y)
    # Reserve the dock's resting footprint even while it is auto-hidden.
    var dock := _dock_bounds
    if not dock.has_area() and _dock_docked:
        dock = app.monitors.workspace.dock.resting_rect()
    var occupied: Array[Rect2] = []
    if dock.has_area(): occupied.append(dock)
    for band in [play_top,play_bottom]:
        for control: Control in band.get_children():
            if not control.is_visible_in_tree(): continue
            var box := control.get_global_rect()
            if box.has_area(): occupied.append(box)
    if is_instance_valid(_window_panel) and _window_panel.is_visible_in_tree():
        occupied.append(_window_panel.get_global_rect())
    var spot := _clear_overlay_position(origin,bounds.position,last,extent,occupied,gap)
    if spot.is_finite(): return spot
    # Keep Stop sharing reachable even when the HUD fills the available space.
    if dock.has_area():
        spot = _clear_overlay_position(origin,bounds.position,last,extent,[dock],gap)
    return spot if spot.is_finite() else origin


# The pocket row and held-item chip in play coordinates at rest.
func pockets_rect() -> Rect2:
    if not is_instance_valid(quickbar) or not quickbar.visible: return Rect2()
    var bounds := quickbar.get_rect()
    if _held.visible: bounds = bounds.merge(_held.get_rect())
    if _pockets_top: bounds.position.y += play_motion.edge_insets().x
    return bounds


# Centre-top lines in the top band, such as plugin statuses, start at y or below top pockets.
func below_top_pockets(y: float) -> float:
    if not _pockets_top or not quickbar.visible: return y
    var bounds := quickbar.get_rect()
    if _held.visible: bounds = bounds.merge(_held.get_rect())
    return maxf(y,bounds.end.y + U.px(U.MD))


# Top pockets that reach the corner below Settings push that column down.
func _pockets_reach_right(edge: float) -> bool:
    return _pockets_top and is_instance_valid(quickbar) and quickbar.visible and (
        quickbar.get_rect().end.x > edge - U.px(U.PICKER) - U.px(U.MD))


func hud_gap(key: String, automatic: StringName) -> Variant:
    var value := Config.integer("ui.hud",key,-1,-1,32)
    return automatic if value < 0 else value


func hud_margin(key: String, _bottom := false) -> float:
    var value := Config.integer("ui.hud",key,-1,-1,128)
    if value >= 0: return U.scaled(value,"spacing")
    return EDGE_MARGIN


func shortcut_margin(top: bool) -> Vector2:
    if top:
        return Vector2(hud_margin("top_shortcut_margin_right_px"),hud_margin("top_shortcut_margin_top_px"))
    return Vector2(hud_margin("bottom_shortcut_margin_right_px"),hud_margin("bottom_shortcut_margin_bottom_px",true))


# The visible pocket row owns its exact width. Both corners can therefore size
# against the same rectangle, independent of widget content or shortcut order.
func _stack_above_pockets(edge: float) -> bool:
    return is_instance_valid(quickbar) and quickbar.visible and (
        quickbar.position.x < edge + U.px(U.PICKER) + U.px(U.MD))


func widget_space() -> Rect2:
    var edge := hud_margin("widget_margin_left_px")
    var gap := U.px(U.MD)
    var x_limit := play.size.x * .5 - gap
    var y_limit := play.size.y - hud_margin("widget_margin_bottom_px",true)
    var y := _left.get_rect().end.y + U.px(U.XL)
    if is_instance_valid(task_bar) and task_bar.visible: y = maxf(y,task_bar.get_rect().end.y + U.px(U.XL))
    y += dock_clearance()
    if is_instance_valid(quickbar) and quickbar.visible:
        if _pockets_top:
            # The column starts below top pockets that reach it, or stops short of their left edge.
            var pockets := pockets_rect()
            if _stack_above_pockets(edge): y = maxf(y,pockets.end.y + gap)
            elif y < pockets.end.y + gap: x_limit = quickbar.position.x - gap
        elif _stack_above_pockets(edge):
            y_limit = minf(y_limit,quickbar.position.y - gap)
            if is_instance_valid(_held) and _held.visible: y_limit = minf(y_limit,_held.position.y - gap)
        else:
            x_limit = quickbar.position.x - gap
    return Rect2(Vector2(edge,y),Vector2(maxf(1.,x_limit-edge),maxf(1.,y_limit-y)))


# The second band reaches the corner beyond Settings or the numbered pockets.
func shortcut_space(top: bool, second_band := false) -> Rect2:
    var margin := shortcut_margin(top)
    var left := EDGE_MARGIN
    var edge := margin.y
    var right := play.size.x - margin.x
    var gap := U.px(U.MD)
    var safe_height := play.size.y * .5
    if top:
        var pockets := pockets_rect() if _pockets_top else Rect2()
        if second_band:
            if settings_btn.visible: edge = maxf(edge,settings_btn.get_rect().end.y + shortcuts.top_gap())
            # The column below Settings passes beside top pockets, or below them when they reach the corner.
            if pockets.has_area():
                if _pockets_reach_right(right): edge = maxf(edge,pockets.end.y + gap)
                else: left = maxf(left,pockets.end.x + gap)
        else:
            if _left.visible: left = maxf(left,_left.get_rect().end.x + gap)
            if settings_btn.visible: right = settings_btn.position.x - shortcuts.top_gap()
            if pockets.has_area(): left = maxf(left,pockets.end.x + gap)
        if _dock_top: safe_height -= dock_clearance()
        safe_height -= U.px(U.DENSE)
    else:
        if quickbar.visible and not _pockets_top:
            if second_band or (_stack_above_pockets(margin.x) and not bottom_dock_visible()):
                edge = maxf(edge,play.size.y - quickbar.position.y + gap)
                if _held.visible: left = maxf(left,_held.get_rect().end.x + gap)
            elif not bottom_dock_visible(): left = maxf(left,quickbar.get_rect().end.x + gap)
        if widgets.visible: left = maxf(left,widgets.get_rect().end.x + gap)
        if bottom_dock_visible():
            if second_band:
                edge = maxf(edge,dock_clearance()+gap)
            else:
                left = maxf(left,_dock_bounds.end.x+gap)
    var extent := Vector2(maxf(1.,right - left),maxf(1.,safe_height - edge))
    var y := edge if top else play.size.y - edge - extent.y
    return Rect2(Vector2(left,y),extent)


func composed_shortcut_space(top: bool) -> Rect2:
    var margin := shortcut_margin(top)
    var gap := U.px(U.MD)
    var left := margin.x
    var right := play.size.x - margin.x
    var half := play.size.y * .5
    var first: float
    var last: float
    if top:
        first = margin.y
        for control: Control in [_left,task_bar,settings_btn]:
            if control.visible: first = maxf(first,control.get_rect().end.y + gap)
        if _pockets_top and quickbar.visible: first = maxf(first,pockets_rect().end.y + gap)
        last = half - U.px(U.DENSE) - (dock_clearance() if _dock_top else 0.)
        # A crowded top band can still use the space between the phone and Settings.
        if last - first < U.px(U.ROW_SM): return shortcut_space(true)
    else:
        first = half + (0. if _dock_top else dock_clearance())
        last = play.size.y - margin.y
        if not _pockets_top:
            for control: Control in [quickbar,_held]:
                if control.visible: last = minf(last,control.get_rect().position.y - gap)
        if widgets.visible: left = maxf(left,widgets.get_rect().end.x + gap)
        # Leave one row reachable with a large dock and pocket selection.
        first = minf(first,last - U.px(U.ROW_SM))
    return Rect2(Vector2(left,first),Vector2(maxf(1.,right-left),maxf(1.,last-first)))


func arrange_hud() -> void:
    var top := 0.
    if _dock_bounds.has_area():
        if _dock_top:
            var gap := U.px(U.SNUG)
            for child: Control in play_top.get_children():
                # Top pockets move below the dock by themselves instead of shifting the whole band.
                if child in [quickbar,_held]: continue
                if not child.visible or not child.get_rect().grow(gap).intersects(_dock_bounds): continue
                top = maxf(top, _dock_bounds.end.y + gap - child.position.y)
    # A centred dock can share the edge with corner controls when their bounds allow it.
    play_motion.reserve_edges(Vector2(top,0.))
    if _pockets_top: _position_quickbar()
    wifi_signin.place()
    removable_drives.place()

func key_hint(id:String,fallback:String)->String:
    if app.monitors.workspace: return app.monitors.workspace.keys.hint(id,fallback)
    return fallback

func refresh_keys():
    if not app.monitors.workspace or not app.monitors.workspace.keys.bindings:return
    var cap: Control = _keycaps.interact
    var words := key_hint("interact","")
    cap.visible = not words.is_empty() and words.length() <= 12
    cap.get_child(0).text = words
    app.plugins.call_hook(&"hud_keys_changed")
    refresh_bar()

func pocket_rect(margin:=6.) -> Rect2:
    if not is_instance_valid(pocket_btn) or not pocket_btn.is_visible_in_tree():return Rect2()
    return pocket_btn.get_global_rect().grow(margin)

func quick_slot(index: int) -> Button:
    return quickbar.get_child(index).get_child(0)


func _restyle_pocket_shapes() -> void:
    var control: bool = U.Interface.layout("hud").get("pocket_shape", "round") == "control"
    if _control_pockets == control: return
    _control_pockets = control
    for index in quick.size():
        var button := quick_slot(index)
        _style_pocket(button,_pocket_radius(int(button.custom_minimum_size.x)),quick[index] != "" and quick[index] == db.hand)


func _pocket_radius(side: int) -> Variant:
    return U.R_SMALL if _control_pockets else side / 2


func _hud():
    _left=U.row(play_top,hud_gap("phone_gap_px",U.LG))
    corner_btn=U.button(play_motion.slot(_left),"",app.open.bind("projects"),CORNER_SURFACE,U.INK,"",U.HERO,0)
    corner_btn.name = "HudProject"
    _style_shortcut(corner_btn,CORNER_SURFACE,U.R_CONTROL)
    var body=U.row(corner_btn,U.GAP)
    U.fill(body)
    U.inset_x(body,U.LG)
    U.glyph(body,"work",U.ICON_MD,U.PINE)
    corner=U.trim(U.txt(body,"",U.HEADING,U.INK,U.HEAVY))
    U.glyph(body,"down",U.ICON_MD,U.INK)
    settings_btn = U.button(play_top,"",app.open.bind("settings"),U.FACE,U.INK,"",0,0)
    settings_btn.name = "HudSettings"
    settings_btn.accessibility_name = "Settings    Esc"
    settings_btn.tooltip_text = settings_btn.accessibility_name
    _style_shortcut(settings_btn,U.FACE,U.R_CARD)
    var settings_row := U.row(settings_btn,U.GAP,BoxContainer.ALIGNMENT_CENTER)
    U.fill(settings_row)
    U.glyph(settings_row,"settings",U.ICON,U.INK)
    _settings_label = U.txt(settings_row,"Settings",U.BODY,U.INK,U.HEAVY)
    _keycaps.settings = U.key(settings_row,"Esc",U.FRAME_RIM,U.KEYCAP,&"hud.keycap_border")
    _left.minimum_size_changed.connect(_place_left)
    _place_left()
    shortcuts.setup(app)
    task_bar=U.button(play_top,"",_follow_tasks,U.DARK,U.WHITE,"",U.LARGE,0,U.R_GROUP)
    _style_shortcut(task_bar,U.DARK,U.R_GROUP,&"hud.shortcut_task_hover")
    var task_row=U.row(task_bar,U.GAP)
    U.fill(task_row,U.SM)
    U.texture(task_row,Art.icon("otter"),U.ICON_XL)
    status_text=U.trim(U.txt(task_row,"Codex",U.BODY,U.PAPER))
    U.glyph(task_row,"right",U.ICON_SM,U.MINT)
    add_child(wifi_signin)
    wifi_signin.setup(app,play_top)
    quickbar=U.row(play_bottom,U.MD,BoxContainer.ALIGNMENT_CENTER)
    quickbar.name = "HudPockets"
    _held = U.button(play_bottom,"",_open_held,U.RIBBON,U.KEYCAP,"",U.ACTION,0,U.R_CONTROL)
    _held.name = "HudHeldItem"
    _held.hide()
    _style_shortcut(_held,U.RIBBON,U.R_CONTROL,U.RIBBON_EDGE)
    var held_row := U.row(_held,U.SM)
    U.fill(held_row)
    U.inset_x(held_row,U.MD)
    U.glyph(held_row,"pointer",U.ICON_MD,U.KEYCAP)
    _held_title = U.trim(U.txt(held_row,"",U.SMALL,U.KEYCAP,U.HEAVY))
    _keycaps.held = U.key(held_row,"",U.FRAME_RIM,U.KEYCAP,&"hud.keycap_border")
    play_bottom.add_child(widgets)
    widgets.setup(self)
    widgets.show_card("clock", true)
    quickbar.resized.connect(_bar_moved,CONNECT_DEFERRED)
    info=U.sheet(_play_hints,&"hud.hint_background",U.R_SMALL,U.MD,U.SM)
    info.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var panel=U.row(info,U.SM)
    _keycaps.interact=U.key(panel,"E",U.PAPER,U.INK)
    info_text=U.txt(panel,"Use",U.SMALL,U.KEYCAP,U.HEAVY)
    info.visible=false
    caller=U.button(_play_hints,"",app.use_hover,U.PAPER,U.INK,"",U.LARGE,0,U.R_GROUP)
    _style_shortcut(caller,U.PAPER,U.R_GROUP)
    var line=U.row(caller,U.SM)
    U.fill(line,U.SM)
    U.glyph(line,"right",U.ICON_MD,U.PINE)
    prompt_label=U.trim(U.txt(line,"",U.BODY,U.INK,U.HEAVY))
    caller.visible=false
    instruction=U.sheet(notices,U.DARK,U.R_CONTROL,U.MD,U.SM)
    U.anchor(instruction,Control.PRESET_CENTER_TOP,Vector2(0,42),Vector2(0,111))
    _instruction_top = instruction.position.y
    instruction_text=U.txt(instruction,"",U.SMALL,U.WHITE)
    instruction.visible=false
    _clock()

func _place_left() -> void:
    var margin := Vector2(hud_margin("phone_margin_left_px"),hud_margin("phone_margin_top_px"))
    U.anchor(_left,Control.PRESET_TOP_LEFT,Vector2.ZERO,margin)
    if is_instance_valid(task_bar):
        U.anchor(task_bar,Control.PRESET_TOP_LEFT,Vector2(U.px(U.LIMIT),U.px(U.LARGE)),
            Vector2(margin.x,_left.get_rect().end.y + U.px(U.LG)))
        widgets.reflow()
    shortcuts.relayout.call_deferred()
    arrange_hud()


func place_settings(pinned: bool) -> void:
    settings_btn.visible = tutorial.step == Tutorial.Step.SETTINGS if teaching() else not pinned
    if not settings_btn.visible: return
    var line: HBoxContainer = _settings_label.get_parent()
    var side := roundi(U.control_size(shortcut_side()))
    var margin := shortcut_margin(true)
    var room := play.size.x - margin.x - _left.get_rect().end.x - U.px(U.MD)
    var expanded := room > U.px(U.PICKER) + (side + shortcuts.top_gap()) * 4
    _settings_label.visible = expanded
    _keycaps.settings.visible = expanded
    var width: float = maxf(side, line.get_combined_minimum_size().x + 2 * U.px(U.LG)) if expanded else side
    U.anchor(settings_btn,Control.PRESET_TOP_RIGHT,Vector2(width,side),Vector2(-margin.x,margin.y))


func _position_quickbar() -> void:
    if _pockets_top:
        var inset := play_motion.edge_insets().x
        var y := hud_margin("quickbar_margin_top_px")
        var snug := U.px(U.SNUG)
        if _dock_top and _dock_bounds.has_area() and Rect2(Vector2(quickbar.position.x,y),quickbar.size).grow(snug).intersects(_dock_bounds):
            y = maxf(y,_dock_bounds.end.y + snug)
        # On narrow windows the row moves below the phone, work corner, task bar or Settings it would touch.
        for control: Control in [_left,task_bar,settings_btn]:
            if not is_instance_valid(control) or not control.visible: continue
            var bounds := control.get_rect()
            bounds.position.y += inset
            if Rect2(Vector2(quickbar.position.x,y),quickbar.size).grow(U.px(U.MD)).intersects(bounds):
                y = bounds.end.y + U.px(U.MD)
        quickbar.position.y = y - inset
        if _held.visible: _held.position.y = quickbar.get_rect().end.y + U.px(U.XXL)
    else:
        quickbar.position.y = play.size.y - hud_margin("quickbar_margin_bottom_px",true) - quickbar.size.y
        if bottom_dock_visible() and quickbar.get_rect().grow(U.px(U.SNUG)).intersects(_dock_bounds):
            quickbar.position.y = minf(quickbar.position.y,_dock_bounds.position.y-U.px(U.SNUG)-quickbar.size.y)
        if _held.visible: _held.position.y = quickbar.position.y - U.px(U.XXL) - _held.size.y
    pockets_moved.emit()


# The row and held item travel with the band at their edge during HUD transitions.
func _place_pockets_band() -> void:
    _pockets_top = pockets_on_top()
    var band := play_top if _pockets_top else play_bottom
    for control: Control in [quickbar,_held]:
        if control.get_parent() != band: control.reparent(band,false)


func _bar_moved() -> void:
    widgets.reflow()
    shortcuts.relayout()


func _open_held() -> void:
    if db.hand and db.objects.has(db.hand): app.open("item",{"id":db.hand})

func set_play_visible(on: bool, animate := false) -> void:
    if not on: shortcuts.close_overflow(false)
    if animate and _play_target == on: return
    _play_target = on
    var reversing := _play_tween != null
    if _play_tween: _play_tween.kill()
    var target := 0. if on else 1.
    var values := Motion.preferences(db.settings.get("hud_animation"))
    if not animate or U.reduced_motion or U.seconds(1.) <= 0. or values.style == "instant" or is_equal_approx(play_motion.phase, target):
        _finish_play_transition()
        return

    # Let the window take input as soon as it opens, including under the moving HUD.
    play.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    play.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    if not on: _play_canvas.layer = PLAY_TRANSITION_LAYER
    # Keep the existing stagger distribution when reversing a partial transition.
    if not reversing: play_motion.begin(values, on)
    play.show()
    play_motion.pose(play_motion.phase)
    var duration := U.seconds(Motion.seconds(values, on)) * absf(target - play_motion.phase)
    _play_tween = create_tween().set_ignore_time_scale(true)
    _play_tween.tween_method(play_motion.pose, play_motion.phase, target, duration)
    _play_tween.tween_callback(_finish_play_transition)

func _finish_play_transition() -> void:
    _play_tween = null
    _play_canvas.layer = layer - 1
    play.visible = _play_target
    play_motion.settle(0. if _play_target else 1.)
    play.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
    play.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED

func teaching() -> bool:
    return is_instance_valid(tutorial) and tutorial.active()

func start_tutorial() -> void:
    var step := int(db.settings.get("tutorial_step", Tutorial.Step.DONE))
    if step not in Tutorial.LESSONS and step not in Tutorial.LEGACY_STEPS and step != Tutorial.Step.AGENT_BUILD: return
    if is_instance_valid(tutorial):
        tutorial.get_parent().remove_child(tutorial)
        tutorial.queue_free()
    tutorial = Tutorial.new()
    # Stay above the launcher when the tour opens it on a portable desktop.
    _launcher_overlay.get_parent().add_child(tutorial)
    tutorial.theme = screen.theme
    tutorial.setup(app, step)
    reveal_hud()

func replay_tutorial() -> void:
    app.close_all()
    db.settings.erase("tutorial_destination")
    db.settings.erase("tutorial_keyboard")
    db.settings.tutorial_step = Tutorial.Step.WALK
    db.remember()
    start_tutorial()
    shortcuts.rebuild()
    if app.feeds.nested: app.monitors.workspace.refresh_dock()

func reveal_hud() -> void:
    var step: int = tutorial.step if teaching() else Tutorial.Step.DONE
    _reveal(quickbar, step == Tutorial.Step.DONE)
    if is_instance_valid(phone_btn): _reveal(phone_btn, step == Tutorial.Step.DONE)
    _reveal(corner_btn, app.work_corners() != null and step == Tutorial.Step.DONE)
    var show_widgets := widgets_unlocked()
    widgets.show_card("clock", show_widgets)
    app.plugins.call_hook(&"hud_widget_visibility", [show_widgets])
    widgets.reflow()
    agent_status(db.active)
    arrange_hud()

func widgets_unlocked() -> bool:
    return not teaching()

func _reveal(control: Control, on: bool) -> void:
    if control.get_parent() is Motion.Slot: control.get_parent().visible = on
    if control.visible == on: return
    control.visible = on
    if on:
        control.modulate.a = 0.
        U.motion(control,func(alpha: float): control.modulate.a = alpha,0.,1.,.17,U.EXPO)

func local_datetime() -> Dictionary:
    return clock_source.call() if clock_source.is_valid() else Time.get_datetime_dict_from_system()


func _clock():
    var now=local_datetime()
    var key="%02d:%02d"%[now.hour,now.minute]
    if key==_clock_stamp:return
    _clock_stamp=key
    stamp.text=key
    var weekdays=["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
    var months=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
    date.text="%s  ·  %s %d"%[weekdays[now.weekday],months[now.month-1],now.day]
    clock_changed.emit()

func _on_items(ids, _keys):
    if quick.size() != db.pocket_slots or ids.any(func(id):
        return id in quick or db.objects.get(id, {}).get("holder") == "bag"):
        refresh_bar()
    else:
        # An edit inside a pocket container or packed group can still
        # change whether that slot is available in this location.
        refresh_location_pockets()

func refresh_location_pockets() -> void:
    # A flight changes only the reservation state. Keep existing controls
    # and their focus when every pocket can travel with the player.
    for i in quick.size():
        var id: String = quick[i]
        if id and quick_slot(i).disabled == db.item_available(id):
            refresh_bar()
            return

func refresh_bar():
    corner.text=db.project().name
    var body: HBoxContainer=corner.get_parent()
    var label_width := corner.get_theme_font("font").get_string_size(corner.text,HORIZONTAL_ALIGNMENT_LEFT,-1,
        corner.get_theme_font_size("font_size")).x
    var max_title := clampf(play.size.x * .11,U.px(U.SHORT),U.px(U.PICKER))
    corner_btn.custom_minimum_size.x=ceilf(clampf(label_width,U.px(U.MINI),max_title) + body.get_combined_minimum_size().x + 2 * U.px(U.LG))
    corner_btn.accessibility_name="Switch work corners    ·    "+corner.text
    corner_btn.tooltip_text=corner_btn.accessibility_name+"   M\nResume this corner   Ctrl + Space"
    _place_pockets_band()
    U.clear(quickbar)
    quick=db.pocket_bar()
    var dense := quick.size() > 8
    var spacing := Config.integer("ui.hud","quickbar_dense_gap_px" if dense else "quickbar_gap_px",-1,-1,20 if dense else 24)
    if spacing < 0: spacing = mini(9 if dense else 13,roundi(play.size.x * .007))
    U.separation(quickbar,spacing)
    var gap := quickbar.get_theme_constant("separation")
    var limit := Config.integer("ui.hud","quickbar_width_px",720,560,840)
    var budget := mini(limit,floori(play.size.x * .44))
    var slots := maxi(1,quick.size())
    if budget < slots * (U.px(U.TOOL) + gap): budget = mini(limit,floori(play.size.x * .85))
    var max_side := Config.integer("ui.hud","quickbar_slot_size_px",80,42,88)
    var side := mini(max_side,maxi(U.px(U.HERO),roundi(play.size.x * .0415)))
    var dim := mini(side,floori(float(budget+gap)/slots)-gap)
    var extent := slots * dim + (slots - 1) * gap
    var radius: Variant = _pocket_radius(dim)
    U.anchor(quickbar,Control.PRESET_CENTER_TOP if _pockets_top else Control.PRESET_CENTER_BOTTOM,Vector2(extent,dim))
    for i in quick.size():
        var id:String=quick[i]
        # A reserved slot keeps its number and occupancy across travel.
        var reserved:bool=id!="" and not db.item_available(id)
        var picked:bool=not reserved and id!="" and id==db.hand
        var slot := play_motion.slot(quickbar)
        # A held pocket rises toward the island from either edge.
        slot.lift = (U.px(U.MD) if picked else 0) * (-1 if _pockets_top else 1)
        var dot=U.button(slot,"",app.hotkey.bind(i),U.FACE,U.INK,"",0,0,radius)
        dot.name="PocketSlot%d"%(i+1)
        dot.custom_minimum_size = Vector2.ONE * dim
        if id and not reserved:dot.set_meta("carry_id",id)
        var hint:=key_hint("slot%d" % (i+1),str((i+1)%10))
        if reserved:
            dot.disabled=true
            dot.tooltip_text="Reserved in another location"
            dot.accessibility_name="Pocket %d   ·   "%(i+1)+dot.tooltip_text
        else:
            dot.tooltip_text=(db.title(id)+"    ·    "+hint+("\nDrag to place or store" if app.carry.portable(id) else "")) if id else "Import a file into pocket %d"%(i+1)
            dot.accessibility_name="Pocket %d   ·   "%(i+1)+(db.title(id) if id else "Empty")
        _style_pocket(dot,radius,picked)
        var drawing:=U.texture(dot,Art.item(db,db.objects[id]) if id and not reserved else null,0)
        if not id or reserved: U.glyph_icon(drawing,"lock" if reserved else "plus",&"hud.quickbar_icon")
        var inset := minf(dim * .2,Config.number("ui.hud","quickbar_icon_padding_px",9.,0.,18.)) if id and not reserved else dim*.33
        U.fill(drawing,inset)
        if hint.length() in [1,2,3]: _hotkey(dot,hint)
    _held.visible = db.hand != "" and db.objects.has(db.hand) and quickbar.visible
    if _held.visible:
        _held_title.text = db.title(db.hand)
        _held.accessibility_name = "Open " + _held_title.text
        var index := quick.find(db.hand) + 1
        var key := key_hint("slot%d" % index,str(index % 10)) if index else key_hint("use","Space")
        _held.tooltip_text = _held.accessibility_name + "    " + key
        var place := key_hint("place","X")
        if place: _held.tooltip_text += "\nPlace item    " + place
        _keycaps.held.visible = not key.is_empty() and key.length() <= 4
        _keycaps.held.get_child(0).text = key
        var text_width := _held_title.get_theme_font("font").get_string_size(_held_title.text,HORIZONTAL_ALIGNMENT_LEFT,-1,
            _held_title.get_theme_font_size("font_size")).x
        var width := minf(U.px(U.LIMIT),ceilf(text_width) + _held_title.get_parent().get_combined_minimum_size().x + 2 * U.px(U.MD))
        U.anchor(_held,Control.PRESET_CENTER_TOP if _pockets_top else Control.PRESET_CENTER_BOTTOM,Vector2(width,U.px(U.ACTION)))
    _position_quickbar()
    _bar_moved.call_deferred()
    U.glyph_icon(badge_clock,"moon" if app.stage.night>.63 else "sun",U.SUN)

func _style_pocket(button: Button, radius: Variant, selected: bool) -> void:
    var fill := &"hud.quickbar_selected_background" if selected else &"hud.quickbar_empty_background"
    var edge := &"hud.quickbar_selected_border" if selected else &"hud.quickbar_empty_border"
    U.style_shortcut(button,selected,radius)
    for state in ["normal","hover","pressed","hover_pressed","disabled"]:
        var style: StyleBoxFlat = button.get_theme_stylebox(state)
        var resting: bool = state in ["normal","disabled"]
        var face := fill if resting else (&"hud.quickbar_hover_background" if state=="hover" else &"hud.quickbar_pressed_background")
        U.bind_color(style,^"bg_color",face)
        U.bind_color(style,^"border_color",edge if resting or selected else &"hud.quickbar_hover_border","border")
    button.add_theme_stylebox_override("focus",U.focus_ring(radius,&"button_focus",U.SELECT))

func _follow_tasks():
    var jobs=app.service
    var key:String=jobs.primary_task()
    if key and jobs.question_count()==1: app.modules.prompt.monitor.view_chat(key)
    elif not key or jobs.turns.size()+jobs.update_count()>1:app.open("codex_tasks")
    else:app.modules.prompt.monitor.view_chat(key)

func agent_status(_project:String):
    var jobs=app.service
    var active:int=jobs.turns.size()
    var unread:int=jobs.update_count()
    has_job=active>0
    app.stage.actor_busy=has_job
    var key:String=jobs.primary_task()
    var was_visible := task_bar.visible
    task_bar.visible=active+unread>0 and not teaching()
    if task_bar.visible != was_visible:
        widgets.reflow()
        shortcuts.relayout.call_deferred()
    var line:=""
    var questions:int=jobs.question_count()
    if questions:
        line="Pip   ·   "+("Needs input   ·   "+db.projects[key].name if questions==1 else "%d questions waiting"%questions)
    elif active+unread>1:
        var items:=[]
        if active:items.append("%d active"%active)
        if unread:items.append("%d new"%unread)
        line="Codex   ·   "+"   ·   ".join(items)
    elif key and db.projects.has(key):
        line="Codex   ·   "+jobs.summary(key)+"   ·   "+db.projects[key].name
    if questions:
        status_text.text="Pip needs your input" if questions==1 else "%d questions for you"%questions
    elif key and active+unread==1:
        status_text.text="Pip   ·   "+jobs.summary(key)
    else:status_text.text=line
    U.font_color(status_text,U.SUN if questions else U.PAPER)
    task_bar.tooltip_text=line
    agent_status_changed.emit(line, active + unread)

func hover(id:String,near:String,mouse:Vector2):
    if not play.visible:return
    var focus="" if teaching() else (id if id else near)
    if focus.begins_with("@") and app.modules.crew.by_visitor.has(focus.substr(1)):
        var worker=app.modules.crew.by_visitor[focus.substr(1)]
        if is_instance_valid(worker.badge) and worker.badge.visible: focus=""
    if not focus:
        current=""
        info.visible=false
        caller.visible=false
        return
    # The same object can change action under a still pointer, e.g. when
    # the player equips or puts away a drive above a computer.
    var short:String=app.label_for(focus)
    if short.length()>38:short=short.left(35)+"…"
    if focus!=current or info_text.text!=short:
        current=focus
        info_text.text=short
        info.reset_size()
        caller.size=Vector2(clampf(info_text.get_minimum_size().x+58.,158.,428.),48)
        prompt_label.text=short
    var p:Vector2=app.stage.screen_anchor(focus)
    info.visible=p.y>52. and p.x>0 and p.x<screen.size.x
    caller.visible=false
    if info.visible:
        info.position=Vector2(clampf(p.x-info.size.x*.5,16.,screen.size.x-info.size.x-16.),p.y-info.size.y-12.).round()
        if Rect2(info.position,info.size).has_point(mouse):info.position.y-=30.
        # Passive prop hints yield to the worker. A deliberate hover still wins.
        if not id and app.modules.crew.covers_worker(info.get_rect()):info.hide()
        if info.visible and app.monitors.wearing_visor() and app.monitors.ray_at(info.get_rect().get_center()):
            info.hide()

func tick(dt:float):
    age+=dt
    _ticks-=dt
    if _ticks>0.:return
    _ticks=.25
    _clock()
    if has_job and not U.reduced_motion and not app.service.question_count():
        status_text.modulate.a=.92+.08*cos(age*4.)
    else:status_text.modulate.a=1.
    var transfer:String=app.service.active_transfer
    if transfer:
        instruction_text.text=transfer.left(62)
        instruction.reset_size()
        instruction.position.x=(screen.size.x-instruction.size.x)*.5
        instruction.position.y=_instruction_top
        var pockets := pockets_rect()
        if _pockets_top and pockets.has_area():
            # Keep the transfer notice below top pockets and the held item.
            var below := play.get_global_rect().position.y + pockets.end.y + U.px(U.MD) - notices.get_global_rect().position.y
            instruction.position.y = maxf(_instruction_top,below)
    instruction.visible=not transfer.is_empty()

func toast(words:String,icon:="check"):
    notice_posted.emit(words, icon)
    if is_instance_valid(toast_node):
        toast_node.free()
    toast_node=U.sheet(notices,&"hud.toast_background",U.R_GROUP,U.LG,U.MD)
    toast_node.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_DISABLED
    var content=U.row(toast_node,U.GAP)
    var glyph := U.glyph(content,icon,U.ICON,U.SUN)
    var text=U.txt(content,words,U.BODY,U.WHITE)
    var chrome := glyph.get_combined_minimum_size().x + U.px(U.GAP) + 2. * U.px(U.LG)
    var line_width := minf(2. * U.px(U.LIMIT),notices.size.x - chrome - 2. * U.px(U.XL))
    if text.get_minimum_size().x > line_width:
        text.custom_minimum_size.x = maxf(0.,floorf(line_width))
        U.wrap(text)
        text.reset_size()
    toast_node.reset_size()
    # Use rendered bounds after containers, dock transitions and prop hints move.
    RenderingServer.frame_pre_draw.connect(_place_toast)
    toast_node.tree_exiting.connect(RenderingServer.frame_pre_draw.disconnect.bind(_place_toast),CONNECT_ONE_SHOT)
    _place_toast()
    if not U.reduced_motion and U.seconds(.17) > 0.:
        toast_node.modulate.a = 0.
        U.motion(toast_node,func(alpha: float): toast_node.modulate.a = alpha,0.,1.,.17,U.EXPO)
    var tween=toast_node.create_tween()
    var dwell := Config.number("ui.motion","long_toast_seconds",4.5,.2,30.) if words.length()>55 else Config.number("ui.motion","toast_seconds",2.76,.2,30.)
    var fade_time := U.seconds(Config.number("ui.motion","toast_fade_seconds",.24,0.,2.))
    tween.tween_interval(dwell)
    if fade_time > 0. and not U.reduced_motion:
        tween.tween_property(toast_node,"modulate:a",0.,fade_time).set_custom_interpolator(U.ease.bind(U.QUART))
    tween.tween_callback(toast_node.queue_free)


func _place_toast() -> void:
    if toast_node.is_queued_for_deletion(): return
    var gap := U.px(U.XL)
    var bounds := notices.get_global_rect().grow(-gap)
    var extent := toast_node.size.max(toast_node.get_combined_minimum_size())
    var last := bounds.end - extent
    if last.x < bounds.position.x or last.y < bounds.position.y:
        toast_node.hide()
        return
    var origin := Vector2(bounds.get_center().x - extent.x * .5,last.y)
    if not _pockets_top:
        if quickbar.is_visible_in_tree(): origin.y = quickbar.get_global_rect().position.y - extent.y - gap
        if _held.is_visible_in_tree(): origin.y = _held.get_global_rect().position.y - extent.y - gap
    origin = origin.clamp(bounds.position,last)

    var occupied: Array[Rect2] = app.monitors.island_window_rects()
    if _dock_bounds.has_area(): occupied.append(_dock_bounds)
    _toast_occupied(screen,occupied)
    if app.feeds.nested: _toast_occupied(notices,occupied)
    var drive_bounds := removable_drives.bounds()
    if drive_bounds.has_area(): occupied.append(drive_bounds)
    var workspace = app.monitors.workspace
    if workspace:
        _toast_occupied(workspace.dock,occupied)
        _toast_occupied(workspace.palette,occupied)
    for layer in [app.monitors.controls,app.monitors.spatial,app.feeds.stats,app.file_picker,app.share_picker]:
        if is_instance_valid(layer): _toast_occupied(layer,occupied)

    var spot := _clear_overlay_position(origin,bounds.position,last,extent,occupied,gap)
    if spot.is_finite(): toast_node.global_position = spot
    toast_node.visible = spot.is_finite()


func _toast_occupied(node: Node, occupied: Array[Rect2], covered := Rect2()) -> void:
    if node == toast_node or node == fade: return
    if node is CanvasLayer and not node.visible: return
    if node is CanvasItem and not node.is_visible_in_tree(): return
    if node is Window:
        if node.visible and node.is_embedded(): occupied.append(Rect2(node.position,node.size))
        return
    if node is Control:
        var box: Rect2 = node.get_global_rect()
        # Full-screen backdrops leave room for a message around the controls they frame.
        var surface := node is PanelContainer or node is BaseButton or node is ScrollContainer \
            or node is Label or node is RichTextLabel or node is TextureRect or node is LineEdit or node is TextEdit or node is Range \
            or ((node is Panel or node is ColorRect) and not box.encloses(notices.get_global_rect()))
        if surface and box.has_area() and not covered.encloses(box):
            occupied.append(box)
            covered = box
        if node.clip_contents: return
    for child in node.get_children(true):
        _toast_occupied(child,occupied,covered)


func _clear_overlay_position(origin: Vector2, first: Vector2, last: Vector2, extent: Vector2,
        occupied: Array[Rect2], gap: float) -> Vector2:
    var preferred := Rect2(origin,extent)
    var edges_x: Array[float] = [origin.x]
    var edges_y: Array[float] = [origin.y]
    var obstacles: Array[Rect2] = []
    var bounds := Rect2(first,last - first + extent)
    for frame in occupied:
        var box := frame.grow(gap)
        if not box.intersects(bounds): continue
        if box.encloses(bounds): return Vector2.INF
        obstacles.append(box)
        # Any nearest clear position lands on a control edge or the preferred axis.
        for x in [box.position.x - extent.x,box.end.x]:
            if x >= first.x and x <= last.x: edges_x.append(x)
        for y in [box.position.y - extent.y,box.end.y]:
            if y >= first.y and y <= last.y: edges_y.append(y)
    if not obstacles.any(func(box: Rect2): return box.intersects(preferred)): return origin
    var best := Vector2.INF
    var distance := INF
    for y in edges_y:
        for x in edges_x:
            var candidate := Vector2(x,y)
            var score := candidate.distance_squared_to(origin)
            if score >= distance: continue
            var area := Rect2(candidate,extent)
            if obstacles.any(func(box: Rect2): return box.intersects(area)): continue
            best = candidate
            distance = score
    return best


func dismiss_toast() -> void:
    if is_instance_valid(toast_node):
        toast_node.hide()
        toast_node.queue_free()


func wipe():
    if _window_entry: _window_entry.kill()
    _window_entry = null
    if is_instance_valid(_leaving):
        _leaving.get_parent().remove_child(_leaving)
        _leaving.queue_free()
        _leaving = null
    if app.mode.is_empty() and is_instance_valid(_window_panel) and overlay.is_ancestor_of(_window_panel):
        var canvas := _launcher_overlay.get_parent() as CanvasLayer if overlay == _launcher_overlay else self
        _leaving = Motion.close_window(canvas,overlay,_window_panel,db.settings.get("hud_animation"))
    _window_panel = null
    dismiss_toast()
    U.clear(overlay)
    overlay = _launcher_overlay if app.mode == "quick_find" else _menu_overlay
    overlay.modulate.a = 1.
    U.clear(action)
    current=""
    info.visible=false
    caller.visible=false
    set_play_visible(app.mode.is_empty() and not app.work_focus.active and not app.monitors.is_focused())
    agent_status(db.active)

func set_window_panel(panel: Control) -> void:
    _window_panel = panel

func animate_page(from_island: bool) -> void:
    if overlay.get_child_count() > 0:
        var surface := _window_panel if _window_panel and not from_island else overlay
        _window_entry = open_popup(surface,_window_panel)

func open_popup(surface: Control, panel: Control = null) -> Tween:
    return Motion.open_window(surface,db.settings.get("hud_animation"),panel)

func dim(amount:=-1.):
    shade=ColorRect.new()
    set_backdrop_opacity(amount)
    overlay.add_child(shade)
    U.fill(shade)
    shade.gui_input.connect(func(e):
        if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed:app.back()
    )

func set_backdrop_opacity(amount: float) -> void:
    if not is_instance_valid(shade): return
    var backdrop = U.config_color("ui.hud","backdrop_color",&"hud.backdrop")
    U.bind_appearance(shade,^"color",func() -> Color:
        var opacity := amount if amount >= 0. else Config.number("ui.hud","dialog_backdrop_opacity",.31,0.,1.)
        return U.color(U.alpha(backdrop,opacity)))


func window(title:String,w:=628,h:=668,subtitle:="",side:=false,group:="",picture_aspect:=0.)->VBoxContainer:
    if not group and (app.mode in MENU_PAGES or app.mode in WIDE_PAGES or app.mode in Book.OWNERS):
        var book := Book.new()
        if app.mode in WIDE_PAGES:
            book.preferred_size = Vector2(w,h).max(Vector2(U.px(U.BOOK_WIDTH),U.px(U.BOOK_HEIGHT)))
        return book.setup(app,title,subtitle)
    # Keep compact confirmations, specialized work surfaces and plugin
    # palettes in their own window, including their existing header slot.
    dim()
    var shell=U.sheet(overlay,U.scoped(group,U.PAPER),U.R_FRAME,U.XXL,U.XL)
    var fit := func():
        var margin := Vector2.ONE * U.px(U.XXL)
        var size := Vector2(w,h).min(overlay.size - 2. * margin)
        if picture_aspect > 0.: size.y = minf(size.y, h - (w - size.x) / picture_aspect)
        if side: U.anchor(shell,Control.PRESET_CENTER_LEFT,size,Vector2(margin.x,0.))
        else: U.anchor(shell,Control.PRESET_CENTER,size)
    overlay.resized.connect(fit)
    shell.tree_exiting.connect(overlay.resized.disconnect.bind(fit),CONNECT_ONE_SHOT)
    fit.call()
    var content=U.col(shell,U.MD)
    var header=U.row(content)
    if app.trail.size()>0:U.round_btn(header,"back","Back",app.back,U.ACTION,U.scoped(group,U.FOG),U.scoped(group,U.INK))
    var copy=U.col(header,0)
    U.stretch(copy)
    U.trim(U.txt(copy,title,U.DISPLAY,U.scoped(group,U.INK),U.HEAVY))
    if subtitle:U.trim(U.txt(copy,subtitle,U.SMALL,U.scoped(group,U.SOFT),U.REGULAR))
    U.round_btn(header,"close","Close    Esc",app.close_all,U.ACTION,U.scoped(group,U.FOG),U.scoped(group,U.INK)).name="WindowClose"
    set_window_panel(shell)
    return content
