extends Node
## Preferences, personalisation and the phone camera. Each page owns its view.
## Keep the current island and native jobs alive while switching between pages.
const U = preload("res://ui/paint.gd")
const SettingsView := preload("res://options/settings_view.gd")
const Guide = preload("res://options/guide.gd")
const Book := preload("res://ui/menu_book.gd")
const StockSettings := preload("res://options/stock_settings.gd")
const SKY_ART := [
    preload("res://art/settings/day.svg"), preload("res://art/settings/sunset.svg"),
    preload("res://art/settings/night.svg"), preload("res://art/settings/local.svg")
]
const WEATHER_ART := [
    preload("res://art/settings/clear.svg"), preload("res://art/settings/rain.svg"),
    preload("res://art/settings/snow.svg")
]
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
var shortcut_editor := preload("res://options/shortcut_editor.gd").new()
var plugin_settings := preload("res://options/plugin_settings.gd").new()
var hud_animation := preload("res://options/hud_animation.gd").new()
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
var _quit_state := []
var _keeping := false
var _keep_error := ""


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
    if app.mode == "system_panel":
        system.tick(delta)
    if _fps.visible:
        _timer -= delta
        if _timer <= 0.:
            _timer = .33
            _reading.text = "%d fps" % Engine.get_frames_per_second()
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
    if previous == "confirm_quit" and next != "confirm_quit":
        _keep_error = ""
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
    if badge == "style" and app.pages.has("patterns"):
        var patterns := U.button(book.header,"Patterns",app.open.bind("patterns"),U.FACE,U.INK,"paint",U.TOOL)
        book.header.move_child(patterns,book.close_button.get_index())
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
    app.monitors.workspace.palette.open("keys")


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


func stock_settings(args: Dictionary) -> void:
    var book := Book.new()
    var body := book.setup(app,args.get("title","Stock settings"))
    var editor := StockSettings.new()
    body.add_child(editor)
    U.stretch(editor,true)
    editor.open_characters.connect(func(): app.open("settings",{"category":"agents"}))
    editor.setup(app,args)


func window_settings(_args: Dictionary) -> void:
    var box := _page("Window layout","Choose the layout and dock for app windows.","settings",0,0,true)
    _layout_choices(U.col(box,U.LG))
    _dock_choices(box)
    U.button(box,"Window appearance",app.open.bind("stock_settings",{
        "sections":["desktop.windows","desktop.layout"],"title":"Window appearance"
    }),U.FACE,U.INK,"window_restore").name = "OpenWindowAppearance"
    var footer := U.row(box)
    U.wrap(U.txt(footer,"Use Layout in the dock to change this desk only.",U.CAPTION,U.SOFT,U.REGULAR))
    U.button(footer,"Done",app.back,U.ACTIVE,U.ACTIVE_INK,"check",U.TOOL).name = "DoneWindowSettings"


func _dock_choices(box: Control) -> void:
    var dock := U.row(U.sheet(box,U.WHITE,U.R_CONTROL,U.LG,U.MD))
    U.wrap(U.txt(dock,"Dock position",U.BODY,U.INK,U.HEAVY))
    var shelf = app.monitors.workspace.dock
    _choices(dock,"dock_position",["Top","Bottom"],shelf.EDGES.find(shelf.edge),_pick_dock_position)
    var behavior := U.row(U.sheet(box,U.WHITE,U.R_CONTROL,U.LG,U.MD))
    U.wrap(U.txt(behavior,"Dock visibility",U.BODY,U.INK,U.HEAVY))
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


func _layout_choices(box: Control) -> void:
    U.clear(box)
    var space = app.monitors.workspace
    var mode: String = space.default_layout()
    var heading := U.row(box,U.GAP)
    U.txt(heading,"Default layout",U.LEAD,U.INK,U.HEAVY)
    U.trim(U.txt(heading,LayoutPicker.CHOICES[mode][1],U.CAPTION,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_RIGHT))
    LayoutPicker.draw(box,mode,_pick_default.bind(box),true)
    var desk := U.row(U.sheet(box,U.WHITE,U.R_CONTROL,U.LG,U.MD))
    U.glyph(desk,"laptop" if space.computer else "phone",U.ICON,U.PINE)
    var title := U.stretch(U.col(desk,0))
    U.trim(U.txt(title,space.title(space.computer),U.BODY,U.INK,U.HEAVY))
    U.txt(title,("Follows default" if space.follows_default else "Desk layout") + "   ·   " + space.layout_name.capitalize(),U.CAPTION,U.SOFT,U.REGULAR)
    if space.follows_default:
        U.glyph(desk,"check",U.ICON_MD,U.PINE)
    else:
        U.button(desk,"Use default",_follow_default.bind(box),U.MINT,U.PINE,"reload",U.TOOL).name = "UseDefaultLayout"


func _pick_default(mode: String, box: Control) -> void:
    if mode == app.monitors.workspace.default_layout(): return
    app.monitors.workspace.set_default_layout(mode)
    _layout_choices(box)


func _follow_default(box: Control) -> void:
    app.monitors.workspace.set_layout("default")
    _layout_choices(box)


func sound_detail(args: Dictionary) -> void:
    var box := _page("Footsteps & typing","Both levels follow the Sound effects slider.","settings")
    var card := U.col(U.sheet(box, U.WHITE, U.R_CARD, U.XL, U.LG), U.MD)
    switch_set.render(card, app, args.get("corner", app.db.active))
    var levels := U.col(U.sheet(box, U.WHITE, U.R_CARD, U.XL, U.MD), U.SNUG)
    _level(levels, "effects", "Sound effects")
    _level(levels, "footsteps", "Footsteps")
    _level(levels, "key_level", "Typing")
    U.txt(box,"Check your levels",U.LEAD,U.INK,U.HEAVY)
    var row := HFlowContainer.new()
    box.add_child(row)
    U.separation(row,U.SM,&"h_separation")
    U.separation(row,U.SM,&"v_separation")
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
    var in_settings: bool = app.mode == "settings"
    var strip: Control = U.grid(target,names.size(),U.GAP) if in_settings else U.row(target,U.SM)
    if in_settings:
        var fit := func():
            var cell := maxi(U.px(U.NORMAL),U.px(U.SMALL)*8)
            if key == "weather": cell = maxi(cell,U.px(U.ICON_FEATURE) + U.px(U.SMALL)*6)
            var room := target.size.x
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
        var height := U.TILE_MD if stamp else U.ROW_SM if weather else U.HERO if in_settings else U.TOOL
        var button := U.button(strip,"" if stamp or pair else names[index],action,U.FACE,U.INK,"",height,U.SM,U.R_CONTROL,U.SMALL)
        if stamp:
            var copy := U.col(U.fill(U.pad(button,U.SM,U.SM)),U.XS)
            var art := U.texture(copy,SKY_ART[index],0.)
            U.stretch(art,true)
            U.txt(copy,names[index],U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER).name = "ChoiceLabel"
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
    app.modules.editor.refresh_typing()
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
    if key in ["key_level","effects"]: app.modules.editor.refresh_typing()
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
    if is_instance_valid(_settings): _settings.refresh()


func _backup_tool() -> String:
    var tool := OS.get_executable_path().get_base_dir().path_join("PuffinBayBackup.exe")
    if OS.has_feature("editor"):
        tool = ProjectSettings.globalize_path("res://../dist/PuffinBayBackup.exe").simplify_path()
    return tool


func _show_tool() -> void:
    var tool := _backup_tool()
    if not FileAccess.file_exists(tool) or OS.shell_show_in_file_manager(tool) != OK:
        app.toast("Run Setup.cmd to install the backup tools beside the game.")


func backup(_args: Dictionary) -> void:
    var body := _page("Island backups","Restore on this PC with the same Windows account and save location.","settings")
    var steps := U.col(U.sheet(body, U.WHITE, U.R_CARD, U.LG, U.LG), U.SM)
    _heading(steps, "folder", "Before you close the game")
    U.wrap(U.txt(steps, "Finish any imports, save your work and use Show tools below. Quit the game and close any editors using island files.", U.BODY, U.INK, U.REGULAR))
    _heading(steps, "history", "When the island is closed")
    U.wrap(U.txt(steps, "Run Backup.cmd to make a new .baybackup file. Run Restore.cmd to check and restore a trusted copy. Your previous island stays in a rollback folder.", U.BODY, U.INK, U.REGULAR))
    var privacy := U.col(U.sheet(body, &"settings.privacy_background", U.R_CARD, U.LG, U.LG), U.SNUG)
    U.txt(privacy, "Keep your backup private", U.LEAD, DANGER, U.HEAVY)
    U.wrap(U.txt(privacy, "Island files, local code, chats and browsing history are unencrypted. Back up linked project folders separately. Cookies, website logins and Windows credentials stay outside the archive.", U.SMALL, U.INK, U.REGULAR))
    U.gap(body)
    var actions := U.row(body)
    var show := U.button(actions, "Show tools", _show_tool, U.PINE, U.WHITE, "folder")
    show.name = "ShowTools"
    show.tooltip_text = _backup_tool()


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
    var editor = app.modules.get("editor")
    if editor and editor.dirty():
        warnings.append(["edit", "You have unsaved Workbench tabs."])
    if app.modules.has("pockets") and app.modules.pockets.paper.drafts:
        warnings.append(["edit", "You have unfinished notes in Pockets."])
    if app.modules.has("drawer") and app.modules.drawer.busy():
        warnings.append(["folder", "Project files are still being copied."])
    if app.modules.has("keypad") and app.modules.keypad.dirty():
        warnings.append(["terminal", "Your desk keys have unsaved edits."])
    if app.modules.has("patterns") and app.modules.patterns.dirty():
        warnings.append(["paint", "Your latest pattern draft hasn’t been saved."])
    if app.modules.has("versions") and app.modules.versions.copying:
        warnings.append(["history", "A previous version is still being recovered."])
    if app.modules.has("board") and app.modules.board.dirty():
        warnings.append(["pin", "A board edit or export is unfinished."])
    if app.modules.has("browser") and app.modules.browser.state.get("downloads",[]):
        warnings.append(["download", "Web downloads are still in progress."])
    if app.modules.has("table") and app.modules.table.dirty():
        warnings.append(["edit", "Tables has unsaved changes."])
    if editor and editor.has_shell():
        warnings.append(["terminal", "Closing the terminal can stop running commands."])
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
    ui.dim(.42)
    var panel := U.sheet(U.center(ui.overlay), U.PAPER, U.R_FRAME, U.XXL, U.XXL)
    U.fill(panel.get_parent())
    panel.name = "CheckQuit"
    ui.set_window_panel(panel)
    panel.custom_minimum_size.x = 565
    var box := U.col(panel, U.LG)
    var title := U.row(box)
    U.texture(title, U.Art.icon("puffin"), U.EMBLEM)
    var text := U.col(title, U.TIGHT)
    U.txt(text, session[0] if session else "Leave Puffin Bay?", U.TITLE, U.INK, U.HEAVY)
    var explanation := U.txt(text, session[1] if session else "Your island saves automatically.", U.BODY, U.SOFT, U.REGULAR)
    if session:
        U.stretch(text)
        U.wrap(explanation).custom_minimum_size.x = 420
    _quit_state = _warnings()
    if _quit_state:
        var paper := U.sheet(box, &"settings.quit_warning_background", U.R_CONTROL, U.MD, U.MD)
        var holder:Control = paper
        if _quit_state.size()>6:
            holder=U.scroll(paper,236)
        var notes := U.col(holder)
        U.stretch(notes)
        for warning in _quit_state:
            var row := U.row(notes, U.SM)
            U.glyph(row, warning[0], U.ICON_MD, DANGER)
            U.txt(row, warning[1], U.SMALL, DANGER)
    var editor = app.modules.get("editor")
    var dirty: bool = editor != null and editor.dirty()
    if dirty or _keeping:
        var drafts := U.sheet(box, U.MINT, U.R_CONTROL, U.MD, U.MD)
        var actions := U.col(drafts, U.SM)
        var message := "Restore unsaved code on this PC next time. Project files stay untouched."
        if _quit_state.size() > 1:
            message += " Other unfinished work can still be lost."
        U.wrap(U.txt(actions, message, U.SMALL, U.PINE, U.REGULAR))
        var keep_label := "Keep drafts and continue" if session else "Keep drafts and quit"
        var keep := U.button(actions, "Keeping drafts…" if _keeping else keep_label, _keep_and_quit, U.PINE, U.WHITE, "edit", U.LARGE)
        keep.name = "KeepDrafts"
        keep.disabled = _keeping or not editor.launched
    if _keep_error:
        U.wrap(U.txt(box, _keep_error, U.SMALL, DANGER))
    var buttons := U.row(box)
    var stay := U.button(buttons,"Stay here",app.back,U.CANCEL_FILL,U.ACTIVE_INK,"",U.LARGE)
    U.stretch(stay).name = "CancelQuit"
    var exit_text := "Discard and quit" if dirty else ("Quit anyway" if _quit_state else "Save and quit")
    if session: exit_text = "Discard drafts and continue" if dirty else session[2]
    var exit := U.button(buttons,exit_text,_quit,U.DANGER_FILL,U.ACTIVE_INK,"",U.LARGE)
    U.stretch(exit).name = "ApproveQuit"
    stay.disabled = _keeping
    exit.disabled = _keeping


func _ask_quit() -> void:
    if app.modules.has("editor"):
        await app.modules.editor.prepare_quit()
    if app.mode == "settings":
        app.open("confirm_quit")


func _keep_and_quit() -> void:
    if app.busy or app.quittable or _keeping:
        return
    if _quit_state != _warnings():
        app.redraw()
        return
    app.busy = true
    _keeping = true
    _keep_error = ""
    app.redraw()
    _keep_error = await app.modules.editor.keep_drafts()
    _keeping = false
    app.busy = false
    if app.mode != "confirm_quit":
        return
    if _keep_error or _quit_state != _warnings():
        app.redraw()
        return
    _leave_session()


func _quit() -> void:
    if app.busy or app.quittable:
        return
    if _quit_state != _warnings():
        app.redraw()
        return
    var editor = app.modules.get("editor")
    if editor and editor.launched and editor.dirty():
        var result: Dictionary = editor.command("discard-drafts")
        if result.has("error"):
            _keep_error = result.error
            app.redraw()
            return
    _leave_session()


func _leave_session() -> void:
    var action: String = app.args.get("session_action", "")
    if action:
        app.reload_session(action)
        return
    app.quittable = true
    app.request_quit()

