extends Node
## Preferences, personalisation and the phone camera. Each page owns its view.
## Keep the current island and native jobs alive while switching between pages.
const U = preload("res://ui/paint.gd")
const SettingsView := preload("res://options/settings_view.gd")
const Guide = preload("res://options/guide.gd")
const Book := preload("res://ui/menu_book.gd")
const MenuLayout := preload("res://ui/menu_layout.gd")
const StockSettings := preload("res://options/stock_settings.gd")
const SKY_ART := [
    preload("res://art/settings/day.svg"), preload("res://art/settings/sunset.svg"),
    preload("res://art/settings/night.svg"), preload("res://art/settings/local.svg")
]
const WEATHER_ART := [
    preload("res://art/settings/clear.svg"), preload("res://art/settings/rain.svg"),
    preload("res://art/settings/snow.svg")
]
const CHOICE_SYMBOLS := {
    "lighting": ["time_day", "time_sunset", "time_night", "time_local"],
    "weather": ["weather_clear", "weather_rain", "weather_snow"],
}
const WindowPreview = preload("res://options/window_preview.gd")
const LayoutPicker = preload("res://desktop/layout_picker.gd")
const Config = preload("res://config/game_config.gd")
const Platform = preload("res://desktop/platform.gd")
const DISPLAY := "preferences.display"
const WORLD := "preferences.world"
const SOUND := "preferences.sound"
const WEATHER := ["Clear", "Rain", "Snow"]
const LIGHTS := ["Day", "Sunset", "Night", "Local time"]
const APP_THEMES := ["Dark", "Light", "Default"]
const APP_MODES := U.Palette.MODES
const QUALITY := ["Light", "Balanced", "High", "Ultra"]
const DETAIL := [
    "Lowest GPU load. Simple shadows for longer desktop sessions.",
    "Moderate GPU load. Soft shading, glow and smoother edges.",
    "Higher GPU load. Soft shadows and 4× anti-aliasing.",
    "Highest GPU load. Finer shadows, close-ups and skylight."
]
const VOLUMES := {"master": 1., "effects": .73, "ambience": .57, "music": .42, "footsteps": 1., "key_level": .66}
const CHOICE_KEYS := {"lighting":[WORLD,"lighting"],"weather":[WORLD,"weather"],"quality":[DISPLAY,"quality"],
    "cursor":[DISPLAY,"glove_cursor"],"app_theme":[DISPLAY,"app_theme"],
    "dock_position":["desktop.dock","position"],"dock_visibility":["desktop.dock","visibility"]}
var switch_set = preload("res://options/switches.gd").new()
const DANGER := &"settings.destructive_text"

var app
var db
var ui
var wardrobe := preload("res://options/wardrobe.gd").new()
var glove := preload("res://ui/glove_cursor.gd").new()
var connections := preload("res://options/connections.gd").new()
var system := preload("res://options/system_panel.gd").new()
var player_update := preload("res://options/player_update.gd").new()
var shortcut_editor := preload("res://options/shortcut_editor.gd").new()
var plugin_settings := preload("res://options/plugin_settings.gd").new()
var hud_animation := preload("res://options/hud_animation.gd").new()
var _preview: WindowPreview
var dock_editor := preload("res://options/dock_editor.gd").new()
var photo := preload("res://options/photo.gd").new()
var _fps: PanelContainer
var _reading: Label
var _timer := 0.
var _save_delay := .0
var _switches := {}
var _banks := {}
var _levels := {}
var _active_theme := ""
var _settings: SettingsView
var _before_mute := {}
var _sound_managed: Label
var _quit_state := []


func setup(controller) -> void:
    app = controller
    db = app.db
    ui = app.ui
    U.watch_palette(self,glove.refresh_palette)
    app.pages.merge({
        "settings": settings, "help": help, "style": style, "camera": camera, "stock_settings": stock_settings,
        "backup": backup, "confirm_quit": confirm_quit, "sound_detail": sound_detail,
        "connections": connections.draw, "system_panel": system.draw, "hud_shortcuts": shortcut_editor.draw,
        "hud_animation": hud_animation.draw, "plugins": plugin_settings.draw,
    })
    if app.feeds.nested:
        app.pages["window_settings"] = window_settings
        app.pages["dock_settings"] = dock_editor.draw
    connections.setup(app)
    system.setup(app)
    shortcut_editor.setup(self)
    plugin_settings.setup(self)
    hud_animation.setup(self)
    dock_editor.setup(self)
    add_child(photo)
    photo.setup(app)
    app.screen_change.connect(_changing_page)
    app.tick.connect(_tick)
    app.applied_settings.connect(_refresh_preferences)
    DisplayServer.set_system_theme_change_callback(_refresh_system_theme)
    Config.watch(self,["preferences.hud_animation","profile"],hud_animation.reload)
    Config.watch(self,["desktop.dock","profile"],func(): _refresh_dock_choices.call_deferred())
    app.windows.fullscreen_settled.connect(_fullscreen_settled)
    _fps = U.sheet(ui.play_top, &"hud.fps_background", U.R_CHIP, U.SM, U.XXS)
    _fps.name = "FrameRate"
    _fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _reading = U.txt(_fps, "", U.MICRO, U.WHITE, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
    _fps.visibility_changed.connect(ui.arrange_hud)
    _refresh_preferences()


func _exit_tree() -> void:
    glove.set_enabled(false)


func _tick(delta: float) -> void:
    player_update.poll()
    if app.mode == "system_panel":
        system.tick(delta)
    if _fps.visible:
        _timer -= delta
        if _timer <= 0.:
            _timer = .33
            _reading.text = "%d fps" % int(app.world_rendering.frames_per_second())
    if _save_delay > 0.:
        _save_delay -= delta
        if _save_delay <= 0.:
            db.remember()
    if app.mode == "style":
        wardrobe.animate(delta)
    if app.mode == "confirm_quit" and not app.busy and _quit_state != _warnings():
        app.redraw()


func _changing_page(previous: String, next: String) -> void:
    if previous == "system_panel":
        system.leave()
    if previous == "connections":
        connections.leave()
    if previous == "hud_animation": hud_animation.leave()
    if previous in ["plugins","plugin_details"]: plugin_settings.leave()
    if previous in ["settings","sound_detail","hud_shortcuts","hud_animation","dock_settings","window_settings","phone"]:
        clear_preferences()
    if previous == "settings": _settings = null
    if previous == "camera" and next != "camera":
        photo.leave()


func _input(event: InputEvent) -> void:
    if not app or not app.initialized or app.busy or not event is InputEventKey:
        return
    if not event.pressed or event.echo or event.ctrl_pressed or event.alt_pressed:
        return
    if app._choosing_file():
        return
    if event.keycode == KEY_ESCAPE and app.mode == "settings" and is_instance_valid(_settings) and _settings.cancel_agent_rule():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode == "system_panel" and system.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode == "connections" and connections.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode in ["plugins","plugin_details"] and plugin_settings.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_F11 and app.mode != "browser" and not (app.feeds.nested and (
            app.monitors.workspace.keys.bindings or app.monitors.app_has_keyboard() or event.meta_pressed)):
        _toggle("fullscreen")
        app.consume()
    elif app.mode == "help" and event.keycode in [KEY_LEFT, KEY_RIGHT]:
        _chapter(int(app.args.get("chapter", 0)) + (1 if event.keycode == KEY_RIGHT else -1))
        app.consume()


func _page(title: String, subtitle: String, badge: String, _width := 0, _height := 0, scrollable := false) -> VBoxContainer:
    var book := _book(title,subtitle,badge)
    return book.scroll_page() if scrollable else book.body


func _book(title: String, subtitle: String, badge: String) -> Book:
    # Older callers still pass their preferred window size. One frame now
    # owns sizing, category navigation and Back throughout a nested visit.
    var book := Book.new()
    book.setup(app,title,subtitle)
    book.sheet.name = "OptionsPage"
    book.close_button.name = "CloseOptions"
    return book


func theme_index() -> int:
    return APP_MODES.find(U.theme_mode(db.settings))


func set_theme_index(index: int) -> bool:
    if index < 0 or index >= APP_MODES.size() or Config.prefers_file(DISPLAY,"app_theme"): return false
    db.settings.app_theme = APP_MODES[index]
    _apply_theme(db.settings.app_theme)
    return true


func _refresh_system_theme() -> void:
    U.apply_theme(U.theme_mode(db.settings))


func _apply_theme(mode: String) -> void:
    U.apply_theme(mode)
    if mode == _active_theme: return
    _active_theme = mode
    if not db.native.has_method("set_app_theme"): return
    var result: Variant = JSON.parse_string(db.native.set_app_theme(mode))
    if not result is Dictionary or result.get("theme") != mode:
        push_warning("Couldn’t update the hosted app theme.")


func _edit_keys() -> void:
    app.close_all()
    app.monitors.workspace.palette.open()


func clear_preferences() -> void:
    _banks.clear()
    _switches.clear()
    _levels.clear()
    if _save_delay > 0.:
        _save_delay = 0.
        db.remember()


func settings(args: Dictionary) -> void:
    _settings = SettingsView.new()
    _settings.setup(self,args)


func settings_focus_origin() -> StringName:
    return _settings.focus_origin() if is_instance_valid(_settings) else &""


func restore_settings_focus(origin := &"") -> void:
    if is_instance_valid(_settings): _settings.restore_focus.call_deferred(origin)


func stock_settings(args: Dictionary) -> void:
    var book := Book.new()
    var body := book.setup(app,args.get("title","Stock settings"))
    var editor := StockSettings.new()
    body.add_child(editor)
    U.stretch(editor,true)
    editor.open_characters.connect(func(): app.open("settings",{"category":"agents"}))
    if "desktop.windows" in args.get("sections",[]):
        editor.preview = WindowPreview.new()
        editor.preview.setup(book)
        if args.sections[0]=="desktop.layout":editor.preview_key = "default_window_layout"
    editor.setup(app,args)


func window_settings(_args: Dictionary) -> void:
    var book := _book("Window layout","","settings")
    var box := book.scroll_page()
    _preview = WindowPreview.new()
    _preview.setup(book)
    _layout_choices(U.col(box,U.LG))
    _dock_choices(box)
    U.button(box,"Window appearance",app.open.bind("stock_settings",{
        "sections":["desktop.windows","desktop.layout"],"title":"Window appearance"
    }),U.FACE,U.INK,"window_restore").name = "OpenWindowAppearance"
    U.button(box,"Customize dock",app.open.bind("dock_settings"),U.FACE,U.INK,"sliders").name = "OpenDockSettings"
    var footer := book.footer()
    U.wrap(U.txt(footer,"Use Layout in the dock to change this desk only.",U.CAPTION,U.SOFT,U.REGULAR))
    U.button(footer,"Done",app.back,U.ACTIVE,U.ACTIVE_INK,"check",U.TOOL).name = "DoneWindowSettings"


func _dock_group(box: Control, title: String) -> Control:
    if app.mode=="dock_settings":
        var line := U.row(box,U.MD)
        U.min_width(U.txt(line,title,U.BODY,U.INK,U.HEAVY),U.TILE_LG)
        return line
    var group := U.col(box,U.MD)
    U.txt(group,title,U.LEAD,U.INK,U.HEAVY)
    return group


func _dock_choices(box: Control) -> void:
    var dock := _dock_group(box,"Dock position")
    var shelf = app.monitors.workspace.dock
    _choices(dock,"dock_position",["Top","Bottom"],shelf.EDGES.find(shelf.edge),_pick_dock_position)
    var behavior := _dock_group(box,"Visibility")
    _choices(behavior,"dock_visibility",["Reserve space","Overlay","Auto-hide"],
        shelf.VISIBILITY_MODES.find(shelf.visibility_mode),_pick_dock_visibility)
    _banks.dock_visibility[0].tooltip_text = "Keep the dock visible and make room for it."
    _banks.dock_visibility[1].tooltip_text = "Keep the dock visible above app windows."
    _banks.dock_visibility[2].tooltip_text = "Move to the dock’s screen edge to show it over your windows."


func _pick_dock_position(index: int) -> void:
    var space = app.monitors.workspace
    space.set_dock_position(space.dock.EDGES[index])
    _refresh_dock_choices()


func _pick_dock_visibility(index: int) -> void:
    var space = app.monitors.workspace
    space.set_dock_visibility(space.dock.VISIBILITY_MODES[index])
    _refresh_dock_choices()


func _refresh_dock_choices() -> void:
    if app.mode not in ["window_settings","dock_settings"] or not _banks.has("dock_position"): return
    var shelf = app.monitors.workspace.dock
    _paint_choices("dock_position",shelf.EDGES.find(shelf.edge))
    if _banks.has("dock_visibility"):
        _paint_choices("dock_visibility",shelf.VISIBILITY_MODES.find(shelf.visibility_mode))
    if app.mode == "dock_settings": dock_editor.refresh()
    elif is_instance_valid(_preview): _preview.layout(_preview.mode,shelf.edge,shelf.visibility_mode)


func _layout_choices(box: Control, show_desk := false) -> void:
    U.clear(box)
    var space = app.monitors.workspace
    var mode: String = space.default_layout()
    var heading := U.row(box,U.GAP)
    U.txt(heading,"Default layout",U.LEAD,U.INK,U.HEAVY)
    _preview.layout(space.layout_name if show_desk else mode,space.dock.edge,space.dock.visibility_mode)
    LayoutPicker.draw(box,mode,_pick_default.bind(box),true)
    if Config.prefers_file("desktop.layout","default_window_layout"):
        U.wrap(U.txt(box,"Default layout is managed by the configuration file.",U.SMALL,U.SOFT))
    else:
        U.wrap(U.txt(box,LayoutPicker.CHOICES[mode][1],U.SMALL,U.SOFT,U.REGULAR))
    var desk := U.row(U.sheet(box,U.WHITE,U.R_CONTROL,U.LG,U.MD))
    U.glyph(desk,"laptop" if space.computer else "phone",U.ICON,U.PINE)
    var title := U.stretch(U.col(desk,0))
    U.trim(U.txt(title,space.title(space.computer),U.BODY,U.INK,U.HEAVY))
    U.txt(title,("Follows default" if space.follows_default else "Desk layout") + "   ·   " + space.layout_name.capitalize(),U.CAPTION,U.SOFT,U.REGULAR)
    var selector := U.dropdown(desk,"Desk layout")
    selector.name = "DeskLayout"
    selector.add_item("Use default")
    for option: String in LayoutPicker.CHOICES:selector.add_item(option.capitalize())
    selector.select(0 if space.follows_default else 1+LayoutPicker.CHOICES.keys().find(space.layout_name))
    selector.item_selected.connect(func(index: int):
        space.set_layout("default" if index==0 else LayoutPicker.CHOICES.keys()[index-1])
        _layout_choices(box,true)
    )
    if not space.follows_default:
        U.round_btn(desk,"reload","Use default",_follow_default.bind(box),U.TOOL,U.FACE).name = "UseDefaultLayout"


func _pick_default(mode: String, box: Control) -> void:
    if mode == app.monitors.workspace.default_layout():
        var dock = app.monitors.workspace.dock
        _preview.layout(mode,dock.edge,dock.visibility_mode)
        return
    app.monitors.workspace.set_default_layout(mode)
    _layout_choices(box)


func _follow_default(box: Control) -> void:
    app.monitors.workspace.set_layout("default")
    _layout_choices(box)


func sound_detail(args: Dictionary) -> void:
    var book := _book("Footsteps & desk keys","Both levels follow the Sound effects slider.","settings")
    var box := book.scroll_page()
    U.separation(box, U.SM)
    var card := U.col(U.sheet(box, U.WHITE, U.R_CARD, U.XL, U.MD), U.MD)
    switch_set.render(card, app, args.get("corner", app.db.active))
    var levels := U.col(U.sheet(box, U.WHITE, U.R_CARD, U.XL, U.MD), U.SNUG)
    _level(levels, "effects", "Sound effects")
    _level(levels, "footsteps", "Footsteps")
    _level(levels, "key_level", "Desk keys")
    _sound_managed = U.wrap(U.txt(levels,"Some levels are managed in the game configuration.",U.SMALL,U.SOFT,U.REGULAR))
    _sound_managed.visible = _levels.values().any(func(level): return not level[0].editable)
    var row := MenuLayout.flow(book.footer())
    U.stretch(row)
    U.txt(row,"Check your levels",U.LEAD,U.INK,U.HEAVY)
    for pair in [["Grass","grass"],["Boards","wood"],["Snow","snow"]]:
        var trial := U.button(row,pair[0],app.sound.step.bind(pair[1]),U.FACE,U.INK,"",U.TOOL)
        trial.pressed.disconnect(U._cue)
        trial.name = "Step"+pair[0]
    U.button(row,"Done",app.back,U.ACTIVE,U.ACTIVE_INK,"check",U.TOOL).name = "DoneSound"


func _heading(target: Control, icon: String, words: String) -> void:
    var title := U.row(target, U.GAP)
    U.glyph(title, icon, U.ICON, U.PINE)
    U.txt(title, words, U.LEAD, U.DARK, U.HEAVY)


func _choices(target: Control, key: String, names: Array, selected: int, select := Callable()) -> void:
    var in_settings: bool = app.mode == "settings" or key in ["dock_visibility","dock_position"]
    var strip: Control = U.grid(target,names.size(),U.GAP) if in_settings else U.row(target,U.SM)
    if app.mode=="dock_settings":U.stretch(strip)
    if in_settings:
        var fit := func():
            var cell := maxi(U.px(U.NORMAL),U.px(U.SMALL)*8)
            if key == "weather": cell = maxi(cell,U.px(U.ICON_FEATURE) + U.px(U.SMALL)*6)
            var room := target.size.x - (U.px(U.TILE_LG)+U.px(U.MD) if app.mode=="dock_settings" else 0)
            strip.columns = names.size()
            if names.size() == 4 and room < cell * 4: strip.columns = 2
            elif names.size() == 3 and room < cell * 3: strip.columns = 1
        target.resized.connect(fit)
        U.watch_palette(strip,fit)
        fit.call()
    _banks[key] = []
    for index in names.size():
        var action := select.bind(index) if select.is_valid() else _choose.bind(key, index)
        var stamp := in_settings and key == "lighting"
        var weather := in_settings and key == "weather"
        var pair := weather or key == "cursor"
        var height := U.TILE_MD if stamp else U.ROW_SM if weather else U.LARGE if key.begins_with("dock_") else U.HERO if in_settings else U.TOOL
        var button := U.button(strip,"" if stamp or pair else names[index],action,U.FACE,U.INK,"",height,U.SM,U.R_CONTROL,U.SMALL)
        if stamp:
            _sky_stamp(button,SKY_ART[index],names[index],CHOICE_SYMBOLS.lighting[index])
        elif pair:
            var copy := U.row(button,U.SM,BoxContainer.ALIGNMENT_CENTER)
            U.fill(copy)
            var art := U.texture(copy,WEATHER_ART[index] if weather else null,U.ICON_FEATURE if weather else U.ICON_LG)
            art.name = "ChoiceArt"
            U.txt(copy,names[index],U.SMALL,U.INK,U.HEAVY).name = "ChoiceLabel"
        if in_settings: U.type_size(button,U.SMALL)
        button.name = key + str(index)
        U.stretch(button)
        _banks[key].append(button)
    _paint_choices(key, selected)


func _sky_stamp(button: Button, texture: Texture2D, title: String, symbol: String) -> void:
    var copy := U.col(U.fill(U.pad(button,U.SM,U.SM)),U.XS)
    var art := U.texture(copy,texture,0.)
    art.name = "ChoiceArt"
    U.stretch(art,true)
    var label := U.txt(copy,title,U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    label.name = "ChoiceLabel"
    var aspect := texture.get_size().aspect()
    var fit := func():
        var padding := 2 * U.px(U.SM)
        var art_height := maxf(0.,button.size.x - padding) / aspect
        if U.Interface.icon(symbol): art_height = minf(art_height, U.px(U.ICON_HERO))
        var height := ceilf(art_height + label.get_combined_minimum_size().y + U.px(U.XS) + padding)
        button.custom_minimum_size.y = maxf(U.px(U.TILE_MD),height)
    button.resized.connect(fit)
    label.minimum_size_changed.connect(fit)
    U.watch_palette(button,fit)


func _paint_choices(key: String, selected: int) -> void:
    for i in _banks[key].size():
        var c: Button = _banks[key][i]
        if CHOICE_KEYS.has(key):
            var binding: Array = CHOICE_KEYS[key]
            c.disabled = _managed(binding[0],binding[1])
        if key == "app_theme":
            c.tooltip_text = "Appearance is managed by the game configuration." if c.disabled else \
                "Sets the theme for Puffin Bay and supported apps. System follows the operating system’s appearance."
        U.set_choice(c,i == selected)
        var label := c.find_child("ChoiceLabel",true,false) as Label
        if not label: continue
        var ink := U.ACTIVE_INK if i == selected else U.INK
        U.font_color(label,ink)
        c.accessibility_name = label.text + (" pointer" if key == "cursor" else "") + (", selected" if i == selected else "")
        if CHOICE_SYMBOLS.has(key):
            var art := c.find_child("ChoiceArt",true,false) as TextureRect
            var symbol: String = CHOICE_SYMBOLS[key][i]
            var fallback: Texture2D = SKY_ART[i] if key == "lighting" else WEATHER_ART[i]
            if art:
                U.bind_appearance(art, ^"texture", func() -> Texture2D:
                    return U.glyph_texture(symbol, ink) if U.Interface.icon(symbol) else fallback)
        if key == "cursor":
            var art := c.find_child("ChoiceArt",true,false) as TextureRect
            if i == 0: U.glyph_icon(art,"pointer",ink,true)
            else: art.texture = glove.preview()


func _choose(key: String, index: int) -> void:
    if key == "cursor":
        glove.set_enabled(index == 1)
        db.settings.glove_cursor = glove.enabled
        _paint_choices(key,index)
        db.remember()
        return
    if key == "app_theme":
        if not set_theme_index(index): return
        _paint_choices(key,index)
        db.remember()
        return
    if key == "lighting":
        db.settings.lighting = LIGHTS[index]
    elif key == "weather":
        db.settings.weather = WEATHER[index]
    else:
        db.settings.quality = index
    app.apply_settings()
    ui.refresh_bar()
    db.remember()


func _switch(target: Control, key: String, title: String, explanation: String) -> void:
    var row := U.row(target)
    if app.mode == "settings":
        var labels := U.col(row,U.XXS)
        U.stretch(labels)
        U.wrap(U.txt(labels,title,U.BODY,U.INK,U.HEAVY))
        U.wrap(U.txt(labels,explanation,U.SMALL,U.SOFT,U.REGULAR))
    else:
        U.stretch(U.txt(row,title))
    var toggle := U.toggle(row, title, false, _toggle.bind(key))
    toggle.name = key
    toggle.tooltip_text = explanation
    toggle.accessibility_description = explanation
    _switches[key] = toggle
    _paint_switch(key)


func _fullscreen() -> bool:
    return app.windows.is_fullscreen()


func _fullscreen_settled() -> void:
    # Reconcile the switch if the host refused a request.
    var actual := _fullscreen()
    if db.settings.get("fullscreen", false) != actual:
        db.settings.fullscreen = actual
        _paint_switch("fullscreen")
        db.remember()


func _flag(key: String) -> bool:
    if key == "fullscreen":
        return _fullscreen()
    if key == "vsync": return db.vsync_enabled()
    var section := WORLD if key == "wildlife" else (SOUND if key == "directional" else DISPLAY)
    return Config.preferred(db.settings,section,key,key not in ["fps","reduced_motion"])


func _managed(section: String, key: String) -> bool:
    if section == WORLD and key == "lighting": return not app.configured_lighting().is_empty()
    if key == "vsync":
        if Platform.hosted(): key = "host_vsync"
        if Config.text(DISPLAY,key,"auto",["auto","on","off"]) == "auto": return false
    return Config.prefers_file(section,key)


func switch_managed(key: String) -> bool:
    var section := WORLD if key == "wildlife" else (SOUND if key == "directional" else DISPLAY)
    return _managed(section,key)


func _paint_switch(key: String) -> void:
    if not _switches.has(key):
        return
    var on := _flag(key)
    var toggle: Button = _switches[key]
    var unavailable := false
    if key == "focus": unavailable = db.graphics_quality() < 2
    if key == "cinematic": unavailable = db.graphics_quality() != 3 or not app.stage.light.cinematic_supported
    toggle.disabled = unavailable or switch_managed(key)
    on = on and not unavailable
    U.set_toggle(toggle,on)


func set_frame_rate_visible(value: bool) -> void:
    if _managed(DISPLAY,"fps"): return
    _fps.visible = value
    _timer = 0.
    db.settings.fps = value
    _paint_switch("fps")
    if app.mode == "hud_shortcuts": shortcut_editor.update_clear_button()


func _toggle(key: String) -> void:
    if switch_managed(key): return
    var value := not _flag(key)
    match key:
        "fullscreen":
            app.windows.fullscreen(value)
            value = _fullscreen()
        "vsync":
            app.set_vsync(value)
        "directional":
            app.sound.placement.enabled = value
        "fps":
            set_frame_rate_visible(value)
            db.remember()
            return
    if key == "vsync": db.store_vsync(value)
    else: db.settings[key] = value
    if key in ["focus","cinematic"]: app.stage.apply_graphics()
    if key == "battery_saver": app.configure_battery_saver()
    if key in ["wildlife","reduced_motion"]: app.apply_settings()
    _paint_switch(key)
    db.remember()


func _level(parent: Control, key: String, title: String, quick := false) -> void:
    var row := U.row(parent,U.MD)
    var mute: Button
    if quick:
        mute = U.round_btn(row,"volume","Mute " + title,_mute.bind(key),U.ACTION,U.FACE,U.INK)
        mute.name = "Mute_" + key
        mute.pressed.disconnect(U._cue)
    var group := U.col(row,U.XS)
    U.stretch(group)
    var heading := U.row(group,U.SM)
    U.wrap(U.txt(heading,title,U.BODY,U.INK,U.HEAVY))
    var value := _level_percent(key)
    var label := U.txt(heading,"%d%%" % value,U.BODY,U.HEADING_INK,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT)
    U.interface_text(label)
    var bar := _slider(group,key,Vector2(0.,100.),1.,value)
    bar.accessibility_name = title + ", percent"
    bar.editable = not _managed(SOUND,key)
    _levels[key] = [bar,label]
    if quick:
        _levels[key].append(mute)
        _refresh_mute(key)
        bar.drag_ended.connect(_preview_audio.bind(key))
    bar.value_changed.connect(_volume.bind(key,label))


func _preview_audio(changed: bool, key: String) -> void:
    if changed and _level_percent(key) > 0: app.sound.preview_level(key)


func _refresh_mute(key: String) -> void:
    var channel: Array = _levels[key]
    if channel.size() < 3: return
    var muted: bool = channel[0].value == 0.
    var button: Button = channel[2]
    button.disabled = not channel[0].editable
    button.tooltip_text = ("Unmute " if muted else "Mute ") + SettingsView.MAIN_CHANNELS[key]
    button.accessibility_name = button.tooltip_text
    U.glyph_icon(button,"mute" if muted else "volume",U.INK)


func _mute(key: String) -> void:
    var bar: HSlider = _levels[key][0]
    if not bar.editable: return
    if bar.value > 0.:
        _before_mute[key] = bar.value
        bar.value = 0.
    else:
        bar.value = _before_mute.get(key,maxf(1.,100.*Config.number(SOUND,key,VOLUMES[key],0.,1.)))
        _preview_audio(true,key)


func reset_volumes() -> void:
    for key: String in SettingsView.MAIN_CHANNELS:
        if _managed(SOUND,key): continue
        _before_mute.erase(key)
        db.settings[key] = Config.number(SOUND,key,VOLUMES[key],0.,1.)
    app.apply_sound_settings()
    _refresh_preferences()
    db.remember()


func _slider(parent: Control, key: String, bounds: Vector2, step: float, value: float) -> HSlider:
    var bar := HSlider.new()
    bar.name = key
    bar.min_value = bounds.x
    bar.max_value = bounds.y
    bar.step = step
    bar.value = value
    U.min_height(bar, U.DENSE)
    bar.focus_mode = Control.FOCUS_ALL
    U.style_slider(bar)
    parent.add_child(bar)
    return bar


func _volume(value: float, key: String, label: Label) -> void:
    if _managed(SOUND,key): return
    db.settings[key] = value * .01
    _refresh_mute(key)
    label.text = "%d%%" % roundi(value)
    # Apply each drag sample to the mixer. Coalesce writes to disk.
    app.apply_sound_settings()
    if app.mode == "sound_detail": switch_set.refresh()
    save_soon()


func save_soon() -> void:
    _save_delay = .24


func _level_percent(key: String) -> int:
    return roundi(clampf(Config.preferred(db.settings,SOUND,key,VOLUMES[key]),0.,1.) * 100.)


func _weather() -> String:
    return Config.preferred(db.settings,WORLD,"weather","Clear",WEATHER)


func _refresh_preferences() -> void:
    var pointer: bool = Config.preferred(db.settings,DISPLAY,"glove_cursor",false)
    if pointer != glove.enabled: glove.set_enabled(pointer)
    _fps.visible = _flag("fps")
    _apply_theme(U.theme_mode(db.settings))
    if app.mode == "settings":
        if _banks.has("quality"): _paint_choices("quality",db.graphics_quality())
        if _banks.has("lighting"): _paint_choices("lighting",LIGHTS.find(app.wall_clock_mode))
        if _banks.has("weather"): _paint_choices("weather",WEATHER.find(_weather()))
        if _banks.has("cursor"): _paint_choices("cursor",int(glove.enabled))
        if _banks.has("app_theme"): _paint_choices("app_theme",theme_index())
    for key: String in _switches: _paint_switch(key)
    for key: String in _levels:
        if not is_instance_valid(_levels[key][0]): continue
        var value := _level_percent(key)
        var bar: HSlider = _levels[key][0]
        bar.set_value_no_signal(value)
        bar.editable = not _managed(SOUND,key)
        _levels[key][1].text = "%d%%" % value
        _refresh_mute(key)
    if app.mode == "sound_detail" and is_instance_valid(_sound_managed):
        _sound_managed.visible = _levels.values().any(func(level): return not level[0].editable)
        switch_set.refresh()
    if is_instance_valid(_settings): _settings.refresh()


func _backup_tool() -> String:
    var tool := OS.get_executable_path().get_base_dir().path_join("PuffinBayBackup.exe")
    if OS.has_feature("editor"):
        tool = ProjectSettings.globalize_path("res://../dist/PuffinBayBackup.exe").simplify_path()
    return tool


func _backup_profile_issue() -> String:
    if OS.get_name() != "Windows" or Platform.hosted():
        return "The backup tool is available in the Windows game."
    if app.qa_path or app.session_profile or db.root != OS.get_user_data_dir():
        return "The backup tool works with the standard Windows save."
    return ""


func _backup_folder() -> String:
    return db.root.get_base_dir().path_join("Puffin Bay Backups")


func _backup_copies(folder: String) -> Array[Dictionary]:
    var copies: Array[Dictionary] = []
    var directory := DirAccess.open(folder)
    if not directory: return copies
    for filename: String in directory.get_files():
        if filename.get_extension().nocasecmp_to("baybackup") != 0 or directory.is_link(filename): continue
        var path := folder.path_join(filename)
        var file := FileAccess.open(path, FileAccess.READ)
        if not file: continue
        copies.append({"path": path, "time": FileAccess.get_modified_time(path), "size": file.get_length()})
    copies.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        if a.time != b.time: return a.time > b.time
        return a.path.naturalnocasecmp_to(b.path) < 0)
    return copies


func _open_backup_folder() -> void:
    var folder := _backup_folder()
    if DirAccess.make_dir_recursive_absolute(folder) != OK or OS.shell_open(folder) != OK:
        app.toast("Couldn’t open the backup folder.", "folder")


func _request_backup(action: String, path := "") -> void:
    app.open("confirm_quit", {"backup_action": action, "backup_path": path})


func _start_backup(action: String, path: String) -> bool:
    var issue := _backup_profile_issue()
    if issue:
        app.toast(issue, "help")
        return false
    var tool := _backup_tool()
    if not FileAccess.file_exists(tool):
        app.toast("Run Setup.cmd to install the backup tools beside the game.", "help")
        return false
    var command := PackedStringArray(["--from-game", action])
    if action == "backup":
        if DirAccess.make_dir_recursive_absolute(_backup_folder()) != OK:
            app.toast("Couldn’t create the backup folder.", "folder")
            return false
    elif action == "restore":
        if path:
            if path.get_base_dir() != _backup_folder() or not FileAccess.file_exists(path):
                app.toast("This backup is no longer available in the backup folder.", "help")
                return false
            command.append(path)
    else:
        return false
    if OS.create_process(tool, command, true) <= 0:
        app.toast("Couldn’t open the backup tool.", "help")
        return false
    return true


func backup(_args: Dictionary) -> void:
    var body := _page("Island backups", "", "settings", 0, 0, true)
    var issue := _backup_profile_issue()
    var installed := issue.is_empty() and FileAccess.file_exists(_backup_tool())
    var copies: Array[Dictionary] = []
    if issue.is_empty(): copies = _backup_copies(_backup_folder())
    _draw_backups(body, issue, installed, copies)


func _draw_backups(body: VBoxContainer, issue: String, installed: bool, copies: Array[Dictionary]) -> void:
    if installed:
        var auto_row := U.row(body)
        var automatic := U.stretch(U.col(auto_row, U.XXS))
        U.wrap(U.txt(automatic, "Automatic backups", U.LEAD, U.INK, U.HEAVY))
        var manual_only := "The Windows backup tool makes manual copies while Puffin Bay is closed."
        U.wrap(U.txt(automatic, manual_only, U.SMALL, U.SOFT, U.REGULAR))
        var switch := U.toggle(auto_row, "Automatic backups", false, Callable())
        switch.name = "AutomaticBackups"
        switch.disabled = true
        switch.tooltip_text = manual_only
    else:
        var status := U.col(U.sheet(body, U.WHITE, U.R_CARD, U.LG, U.MD), U.XS)
        status.name = "BackupAvailability"
        U.wrap(U.txt(status, "Backup history is read-only" if issue.is_empty() else "Backups unavailable",
            U.LEAD, U.HEADING_INK, U.HEAVY))
        var reason := issue if issue else "Run Setup.cmd to install the backup tools beside the game."
        U.wrap(U.txt(status, reason, U.SMALL, U.SOFT, U.REGULAR))

    if issue.is_empty(): _draw_backup_history(body, copies, installed)

    var actions := MenuLayout.flow(body)
    var create := U.button(actions, "Back up now", _request_backup.bind("backup"), U.ACTIVE if installed else U.FACE, U.INK, "download", U.ACTION)
    create.name = "CreateBackup"
    create.disabled = not installed
    var open_folder := U.button(actions, "Open folder", _open_backup_folder, U.FACE, U.INK, "folder", U.ACTION)
    open_folder.name = "OpenBackupFolder"
    open_folder.disabled = not issue.is_empty()
    var load_backup := U.button(actions, "Import", _request_backup.bind("restore"), U.FACE, U.INK, "upload", U.ACTION)
    load_backup.name = "ImportBackup"
    load_backup.tooltip_text = "Choose a trusted .baybackup file to restore."
    load_backup.disabled = not installed
    var privacy := U.row(body, U.SM)
    U.glyph(privacy, "help", U.ICON_SM, U.SOFT)
    U.wrap(U.txt(privacy, "Backups are unencrypted. Keep them private and back up linked project folders separately.", U.SMALL, U.SOFT, U.REGULAR))


func _draw_backup_history(body: VBoxContainer, copies: Array[Dictionary], installed: bool) -> void:
    var history := U.col(U.sheet(body, U.WHITE, U.R_CARD, U.LG, U.MD), U.SM)
    history.name = "BackupHistory"
    U.txt(history, "Puffin Bay", U.LEAD, U.HEADING_INK, U.HEAVY)
    if copies.is_empty():
        U.wrap(U.txt(history, "No backups in this folder yet.", U.SMALL, U.SOFT, U.REGULAR))
    for index in copies.size():
        var copy: Dictionary = copies[index]
        var path: String = copy.path
        if index > 0:
            var line := U.panel(history, U.DIVIDER, U.R_TRACK)
            U.min_height(line, U.RULE)
        var row := U.row(history)
        U.min_height(row, U.ROW_SM)
        var labels := U.stretch(U.col(row, U.XXS, BoxContainer.ALIGNMENT_CENTER))
        var stamp := Time.get_datetime_string_from_unix_time(copy.time, true).left(16) + " UTC"
        U.interface_text(U.trim(U.txt(labels, stamp, U.SMALL, U.INK, U.HEAVY)))
        var details := "%s · %s" % [path.get_file(), String.humanize_size(copy.size)]
        U.trim(U.txt(labels, details, U.CAPTION, U.SOFT, U.REGULAR)).tooltip_text = details
        var restore := U.button(row, "Restore", _request_backup.bind("restore", path), U.FACE, U.INK, "history", U.TOOL)
        restore.name = "RestoreBackup"
        restore.accessibility_name = "Restore " + path.get_file()
        restore.tooltip_text = path.get_file()
        restore.disabled = not installed

func help(args: Dictionary) -> void:
    var chapter := posmod(int(args.get("chapter", 0)), Guide.CHAPTERS.size())
    var book := _book("Island controls","","help")
    Guide.draw(app,book.scroll_page(),book.footer(),chapter,_chapter)


func _chapter(index: int) -> void:
    app.args.chapter = posmod(index, Guide.CHAPTERS.size())
    app.redraw()


func style(_args: Dictionary) -> void:
    var body := _page("Kitt’s outfits","Choose a look for the bay’s courier.","style")
    wardrobe.draw(app, body)


func camera(_args: Dictionary) -> void:
    photo.open()


func snapshot() -> void:
    photo.snapshot()


func _warnings() -> Array:
    var warnings := []
    if app.modules.has("pockets") and app.modules.pockets.paper.drafts:
        warnings.append(["edit", "You have unfinished notes in Pockets."])
    if app.modules.has("drawer") and app.modules.drawer.busy():
        warnings.append(["folder", "Project files are still being copied."])
    if app.modules.has("keypad") and app.modules.keypad.dirty():
        warnings.append(["terminal", "Your desk keys have unsaved edits."])
    if app.modules.has("versions") and app.modules.versions.copying:
        warnings.append(["history", "A previous version is still being recovered."])
    if app.modules.has("board") and app.modules.board.dirty():
        warnings.append(["pin", "A board edit or export is unfinished."])
    if app.modules.has("browser") and app.modules.browser.state.get("downloads",[]):
        warnings.append(["download", "Web downloads are still in progress."])
    if app.modules.has("table") and app.modules.table.dirty():
        warnings.append(["edit", "Tables has unsaved changes."])
    if app.service.running_id:
        var count: int = app.service.turns.size()
        warnings.append(["agent", "A Codex task is still running." if count == 1 else "%d Codex tasks are still running." % count])
    if app.service.delivering or app.service.deliveries or app.service.active_transfer or (app.modules.has("workshop") and app.modules.workshop.jobs):
        warnings.append(["bag", "File transfers may be interrupted."])
    if app.modules.has("browser") and app.modules.browser.state.get("printing",0):
        warnings.append(["file", "A PDF is still being created."])
    if photo.saving or (app.modules.has("web_photo") and app.modules.web_photo.saving):
        warnings.append(["camera", "A photo is still being saved."])
    elif app.modules.has("web_photo") and app.modules.web_photo.pending():
        warnings.append(["camera", "You have an unsaved picture."])
    if app.feeds.has_nested_apps():
        warnings.append(["computer", "Save your Linux work. Closing this session disconnects Wayland apps."])
    return warnings


func has_pending_work() -> bool:
    return not _warnings().is_empty()


const SESSION_PROMPTS := {
    "reset": ["Reset game?", "Reload your current island from its saved state.", "Reset game"],
    "fresh": ["Start fresh?", "Open a new test save with the starter island. You can return to your main save from the console.", "Start fresh"],
    "main": ["Return to main save?", "Your test save stays on disk.", "Return to main save"],
}


func confirm_quit(params: Dictionary) -> void:
    var session: Array = SESSION_PROMPTS.get(params.get("session_action", ""), [])
    var backup_action: String = params.get("backup_action", "")
    if backup_action == "backup":
        session = ["Close Puffin Bay to back up?", "Close any editors using island files. Choose a private location in the backup tool after the game closes.", "Save and open backup tool"]
    elif backup_action == "restore":
        session = ["Close Puffin Bay to restore?", "Use a trusted backup from this PC and save location. The tool verifies the archive, asks for confirmation and keeps the current island in a rollback folder.", "Save and open restore tool"]
    elif params.get("update_restart", false):
        session = ["Restart Puffin Bay?", "Puffin Bay will save your island and open %s. Save any work in your open apps first." % player_update.version(player_update.target), "Save and restart"]
    ui.dim(.42)
    var center := U.center(ui.overlay)
    U.fill(center,U.LG)
    var panel := U.sheet(center, U.PAPER, U.R_FRAME, U.XXL, U.XXL)
    panel.name = "CheckQuit"
    ui.set_window_panel(panel)
    var fit := func():
        panel.custom_minimum_size.x = minf(center.size.x,U.px(U.BOOK_WIDTH)-U.px(U.TILE_LG))
    center.resized.connect(fit)
    U.watch_palette(panel,fit)
    fit.call()
    var box := U.col(panel, U.LG)
    var title := U.row(box)
    U.texture(title, U.Art.icon("puffin"), U.EMBLEM)
    var text := U.stretch(U.col(title, U.TIGHT))
    U.wrap(U.txt(text, session[0] if session else "Leave Puffin Bay?", U.TITLE, U.INK, U.HEAVY))
    U.wrap(U.txt(text, session[1] if session else "Your island saves automatically.", U.BODY, U.SOFT, U.REGULAR))
    _quit_state = _warnings()
    if _quit_state:
        var paper := U.sheet(box, &"settings.quit_warning_background", U.R_CONTROL, U.MD, U.MD)
        var holder:Control = paper
        if _quit_state.size()>6:
            holder=U.scroll(paper,U.px(U.TILE_XL)+U.px(U.ACTION))
        var notes := U.col(holder)
        U.stretch(notes)
        for warning in _quit_state:
            var row := U.row(notes, U.SM)
            U.glyph(row, warning[0], U.ICON_MD, DANGER)
            U.wrap(U.txt(row, warning[1], U.SMALL, DANGER))
    var buttons := HFlowContainer.new()
    box.add_child(buttons)
    U.separation(buttons,U.MD,&"h_separation")
    U.separation(buttons,U.SM,&"v_separation")
    var stay := U.button(buttons,"Stay here",app.back,U.CANCEL_FILL,U.ACTIVE_INK,"",U.LARGE)
    U.stretch(stay).name = "CancelQuit"
    var exit_text: String = session[2] if session else ("Quit anyway" if _quit_state else "Save and quit")
    var exit := U.button(buttons,exit_text,_quit,U.DANGER_FILL,U.ACTIVE_INK,"",U.LARGE)
    U.stretch(exit).name = "ApproveQuit"
    stay.grab_focus.call_deferred()


func _ask_quit() -> void:
    if app.mode == "settings":
        app.open("confirm_quit")


func _quit() -> void:
    if app.busy or app.quittable:
        return
    if _quit_state != _warnings():
        app.redraw()
        return
    _leave_session()


func _leave_session() -> void:
    var action: String = app.args.get("session_action", "")
    if action:
        app.reload_session(action)
        return
    var backup_action: String = app.args.get("backup_action", "")
    if backup_action and not _start_backup(backup_action, app.args.get("backup_path", "")):
        return
    app.quittable = true
    app.request_quit(player_update.RESTART if app.args.get("update_restart", false) else 0)

