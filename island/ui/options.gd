extends Node
## Preferences, personalisation and the phone camera. Each page owns its view.
## Keep the current island and native jobs alive while switching between pages.
const U = preload("res://ui/paint.gd")
const Guide = preload("res://options/guide.gd")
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
    "Lighter 3D, full-resolution desktop and HUD",
    "Soft shading, glow and smoother edges",
    "Soft shadows and 4× anti-aliasing",
    "Smoother shadows, finer close-ups and skylight"
]
const VOLUMES := {"effects": .73, "ambience": .57, "music": .42, "footsteps": 1., "key_level": .66}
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
var _knobs := {}
var _banks := {}
var _levels := {}
var _active_theme := ""
var _quality_text: Label
var _quit_state := []
var _keeping := false
var _keep_error := ""


func setup(controller) -> void:
    app = controller
    db = app.db
    ui = app.ui
    U.watch_palette(self,glove.refresh_palette)
    app.pages.merge({
        "settings": settings, "help": help, "style": style, "camera": camera,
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
    _fps = U.sheet(ui.play_top, &"hud.fps_background", 10, 8, 3)
    _fps.name = "FrameRate"
    _fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _reading = U.txt(_fps, "", 13, U.WHITE, 850, HORIZONTAL_ALIGNMENT_CENTER)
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
    if previous == "plugins": plugin_settings.leave()
    if previous in ["settings","sound_detail","hud_shortcuts","hud_animation","dock_settings"]:
        _switches.clear()
        _banks.clear()
        _levels.clear()
        if _save_delay > 0.:
            _save_delay = 0.
            db.remember()
    if previous == "camera" and next != "camera":
        photo.leave()


func _input(event: InputEvent) -> void:
    if not app or not app.initialized or app.busy or not event is InputEventKey:
        return
    if not event.pressed or event.echo or event.ctrl_pressed or event.alt_pressed:
        return
    if app._choosing_file():
        return
    if event.keycode == KEY_ESCAPE and app.mode == "system_panel" and system.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode == "connections" and connections.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode == "plugins" and plugin_settings.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_F11 and app.mode != "browser" and not (app.feeds.nested and (
            app.monitors.workspace.keys.bindings or app.monitors.app_has_keyboard() or event.meta_pressed)):
        _toggle("fullscreen")
        app.consume()
    elif app.mode == "help" and event.keycode in [KEY_LEFT, KEY_RIGHT]:
        _chapter(int(app.args.get("chapter", 0)) + (1 if event.keycode == KEY_RIGHT else -1))
        app.consume()


func _page(title: String, subtitle: String, badge: String, width: int, height: int) -> VBoxContainer:
    ui.dim(.29)
    var center := U.center(ui.overlay)
    U.fill(center, 13)
    var panel := U.sheet(center, U.PAPER, 35, 25, 21, 15)
    panel.name = "OptionsPage"
    panel.custom_minimum_size = Vector2(width, height)
    var content := U.col(panel, 15)
    var header := U.row(content, 13)
    if app.trail:
        U.round_btn(header, "back", "Go back", app.back, 42, U.FOG, U.PINE)
    U.texture(header, ui.badge(badge), 55)
    var text := U.col(header, -4)
    U.stretch(text)
    U.trim(U.txt(text, title, 31, U.INK, 960))
    U.trim(U.txt(text, subtitle, 17, U.SOFT, 730))
    if badge == "style" and app.pages.has("patterns"):
        U.button(header, "Patterns", app.open.bind("patterns"), U.MINT, U.PINE, "paint", 42, 12, 16, 17)
    if app.mode == "settings":
        U.button(header, "Edit HUD", app.open.bind("hud_shortcuts"), U.MINT, U.PINE, "grid", 44, 14, 16, 17).name = "EditHud"
        if system.supported():
            U.button(header, "System", app.open.bind("system_panel"), U.PINE, U.WHITE, "sliders", 44, 14, 16, 17).name = "OpenSystem"
    if app.mode in ["settings", "system_panel"]:
        U.button(header, "Wi-Fi & Bluetooth", app.open.bind("connections"), U.MINT, U.PINE, "wifi", 44, 14, 16, 17).name = "OpenConnections"
    var go_back: bool = app.mode == "dock_settings" or (app.mode == "window_settings" and app.args.has("return_window"))
    var close: Callable = app.back if go_back else app.close_all
    U.badge_button(header, "close", "Close", close, 43).name = "CloseOptions"
    ui.set_window_panel(center)
    return content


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


func settings(_args: Dictionary) -> void:
    _banks.clear()
    _switches.clear()
    _levels.clear()
    var box := _page("Settings", "Changes save automatically.", "settings", 944, 682)
    var body := U.row(box, 14)
    U.stretch(body, true)
    var left := U.sheet(body, U.WHITE, 24, 18, 16, 0)
    left.custom_minimum_size.x = 474
    var display := U.col(left, 9)
    _heading(display, "sun", "Island light")
    _choices(display, "lighting", LIGHTS, LIGHTS.find(app.wall_clock_mode))
    _heading(display, "cloud", "Weather")
    _choices(display, "weather", WEATHER, WEATHER.find(_weather()))
    _heading(display, "spark", "Graphics")
    var quality: int = db.graphics_quality()
    _choices(display, "quality", QUALITY, quality)
    _quality_text = U.txt(display, DETAIL[quality], 16, U.SOFT, 760)
    _switch(display, "cinematic", "Cinematic effects", "Softer lighting and close-up bokeh at Ultra with Forward+.")
    _switch(display, "focus", "Distance blur", "Softens outdoor scenery at High and Ultra quality.")
    if app.battery_saver.supported():
        _switch(display, "battery_saver", "Battery saver", "Limit island frame rate while on battery power.")
    var bindings = app.monitors.workspace.keys.bindings if app.feeds.nested else null
    if app.feeds.nested:
        var tools := U.row(display,7)
        var layouts := U.button(tools,"Window defaults",app.open.bind("window_settings"),U.MINT,U.PINE,app.monitors.workspace.default_layout(),42,12,15,16)
        layouts.name = "OpenWindowSettings"
        U.stretch(layouts)
        var shortcuts := U.button(tools,"Keyboard shortcuts",_edit_keys,U.MINT,U.PINE,"keyboard",42,12,15,16)
        shortcuts.name = "EditKeybindings"
        shortcuts.tooltip_text = app.monitors.workspace.keys.prefix_hint("keys","K","/")
        U.stretch(shortcuts)
    var hud_tools := U.row(display, 7)
    var animation := U.button(hud_tools, "HUD animation", app.open.bind("hud_animation"), U.FOG, U.PINE, "play", 42, 12, 15, 16)
    U.stretch(animation)
    animation.name = "OpenHudAnimation"
    if app.feeds.nested:
        var dock := U.button(hud_tools, "Customize dock", app.open.bind("dock_settings"), U.FOG, U.PINE, "sliders", 42, 12, 15, 16)
        U.stretch(dock)
        dock.name = "OpenDockSettings"
    U.gap(display)
    var pointer := U.row(display, 8)
    U.stretch(U.txt(pointer, "Mouse pointer", 18, U.INK, 820))
    _choices(pointer, "cursor", ["System", "Glove"], int(glove.enabled))
    for button in _banks.cursor:
        button.custom_minimum_size.x = 124
        button.add_theme_constant_override("icon_max_width", 27)
    _switch(display, "vsync", "VSync", "Synchronise with your display to prevent tearing.")
    _switch(display, "fullscreen", "Full screen", "Toggle full screen    " + bindings.hint("fullscreen") if bindings else "F11 toggles full screen.")
    var right := U.sheet(body, U.WHITE, 24, 18, 16, 0)
    U.stretch(right)
    var sound := U.col(right, 9)
    _heading(sound, "moon", "Appearance")
    _choices(sound,"app_theme",APP_THEMES,theme_index())
    U.gap(sound)
    _heading(sound, "volume", "Sound")
    _level(sound, "effects", "Actions and footsteps")
    _level(sound, "ambience", "Sea, birds and weather")
    _level(sound, "music", "Cove Radio")
    var audio_tools := U.row(sound, 7)
    var radio := U.button(audio_tools, "Stations and songs", app.open.bind("tuner"), U.MINT, U.PINE, "note", 40, 11, 15, 16)
    U.stretch(radio)
    radio.name="TuneRadio"
    var details := U.button(audio_tools, "Steps & keys", app.open.bind("sound_detail"), U.FOG, U.PINE, "volume", 40, 11, 15, 16)
    details.name = "OpenSoundDetail"
    details.tooltip_text = "Set footstep volume and try keyboard sounds in this corner."
    _switch(sound, "directional", "Directional sound", "Hear water, printers and garden chimes from their side of the island.")
    _switch(sound, "wildlife", "Wildlife", "Birds, butterflies and fish.")
    _switch(sound, "fps", "Show frame rate", "Display frames per second while exploring.")
    var bottom := U.row(box, 10)
    U.button(bottom, "Controls", app.open.bind("help"), U.FOG, U.INK, "help")
    U.button(bottom, "Outfits", app.open.bind("style"), U.FOG, U.INK, ui.badge("style"))
    U.button(bottom, "Pockets", app.open.bind("pocket_slots"), U.FOG, U.INK, "bag", 46, 12).name = "PocketSettings"
    U.button(bottom, "Backups", app.open.bind("backup"), U.FOG, U.INK, "history").name = "Backups"
    U.button(bottom, "Plugins", app.open.bind("plugins"), U.FOG, U.INK, "group", 46, 12, 17, 16).name = "OpenPlugins"
    if app.pages.has("agent_access"):
        U.button(bottom,"Agent access",app.open.bind("agent_access"),U.MINT,U.PINE,"agent",46,12,17,17).name = "AgentAccess"
    U.gap(bottom)
    U.button(bottom, "Quit game", _ask_quit, U.CLEAR, DANGER).name = "QuitGame"
    U.button(bottom, "Done", app.close_all, U.PINE, U.WHITE, "check", 48, 24, 19).name = "DoneSettings"


func window_settings(_args: Dictionary) -> void:
    var box := _page("Window defaults", "Choose the layout and dock for app windows.", "settings", 694, 532)
    _layout_choices(U.col(box,15))
    var dock := U.row(U.sheet(box,U.WHITE,18,15,12,0),12)
    U.stretch(U.txt(dock,"Dock position",18,U.INK,900))
    var shelf = app.monitors.workspace.dock
    _choices(dock,"dock_position",["Top","Bottom"],shelf.EDGES.find(shelf.edge),_pick_dock_position)
    var behavior := U.row(U.sheet(box,U.WHITE,18,15,12,0),12)
    U.stretch(U.txt(behavior,"Dock visibility",18,U.INK,900))
    _choices(behavior,"dock_visibility",["Reserve space","Overlay","Auto-hide"],
        shelf.VISIBILITY_MODES.find(shelf.visibility_mode),_pick_dock_visibility)
    _banks.dock_visibility[0].tooltip_text = "Keep the dock visible and make room for it."
    _banks.dock_visibility[1].tooltip_text = "Keep the dock visible above app windows."
    _banks.dock_visibility[2].tooltip_text = "Move to the dock’s screen edge to show it over your windows."
    var footer := U.row(box,12)
    U.stretch(U.trim(U.txt(footer,"Use Layout in the dock to change this desk only.",15,U.SOFT,750)))
    U.button(footer,"Done",app.back,U.PINE,U.WHITE,"check",43,21,16,17).name = "DoneWindowSettings"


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
    if app.mode == "dock_settings": dock_editor.refresh()
    else: _paint_choices("dock_visibility",shelf.VISIBILITY_MODES.find(shelf.visibility_mode))


func _layout_choices(box: Control) -> void:
    U.clear(box)
    var space = app.monitors.workspace
    var mode: String = space.default_layout()
    var heading := U.row(box,10)
    U.txt(heading,"Default layout",20,U.INK,910)
    U.trim(U.txt(heading,LayoutPicker.CHOICES[mode][1],15,U.SOFT,740,HORIZONTAL_ALIGNMENT_RIGHT))
    LayoutPicker.draw(box,mode,_pick_default.bind(box),true)
    var desk := U.row(U.sheet(box,U.WHITE,18,15,12,0),12)
    U.glyph(desk,"laptop" if space.computer else "phone",25.,U.PINE)
    var title := U.stretch(U.col(desk,0))
    U.trim(U.txt(title,space.title(space.computer),18,U.INK,900))
    U.txt(title,("Follows default" if space.follows_default else "Desk layout") + "   ·   " + space.layout_name.capitalize(),15,U.SOFT,760)
    if space.follows_default:
        U.glyph(desk,"check",22.,U.PINE)
    else:
        U.button(desk,"Use default",_follow_default.bind(box),U.MINT,U.PINE,"reload",40,13,14,16).name = "UseDefaultLayout"


func _pick_default(mode: String, box: Control) -> void:
    if mode == app.monitors.workspace.default_layout(): return
    app.monitors.workspace.set_default_layout(mode)
    _layout_choices(box)


func _follow_default(box: Control) -> void:
    app.monitors.workspace.set_layout("default")
    _layout_choices(box)


func sound_detail(args: Dictionary) -> void:
    var box := _page("Steps & keys", "Actions sets the overall level for footsteps and typing.", "settings", 808, 616)
    var card := U.col(U.sheet(box, U.WHITE, 22, 21, 15, 0), 12)
    switch_set.render(card, app, args.get("corner", app.db.active))
    var levels := U.col(U.sheet(box, U.WHITE, 22, 21, 13, 0), 6)
    _level(levels, "effects", "Actions")
    _level(levels, "footsteps", "Footsteps")
    _level(levels, "key_level", "Typing")
    var row := U.row(box, 9)
    U.txt(row, "Check your levels", 16, U.SOFT, 730)
    for pair in [["Grass","grass"],["Boards","wood"],["Snow","snow"]]:
        var trial := U.button(row, pair[0], app.sound.step.bind(pair[1]), U.FOG, U.PINE, "", 40, 13, 14, 16)
        trial.pressed.disconnect(U._cue)
        trial.name = "Step"+pair[0]
    U.gap(row)
    U.button(row, "Done", app.back, U.PINE, U.WHITE, "check", 43, 18, 16, 17).name="DoneSound"


func _heading(target: Control, icon: String, words: String) -> void:
    var title := U.row(target, 10)
    U.glyph(title, icon, 25, U.PINE)
    U.txt(title, words, 22, U.DARK, 930)


func _choices(target: Control, key: String, names: Array, selected: int, select := Callable()) -> void:
    var strip := U.row(target, 5)
    _banks[key] = []
    for index in names.size():
        var action := select.bind(index) if select.is_valid() else _choose.bind(key, index)
        var button := U.button(strip, names[index], action, U.FOG, U.INK, "", 43, 11, 15, 17)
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
                "Sets the theme for Puffin Bay and supported apps. Default follows the system in Puffin Bay."
        var active: bool = i == selected
        var bg := U.PINE if active else U.FOG
        var fg := U.WHITE if active else U.INK
        if key == "cursor":
            if i == 0: U.glyph_icon(c,"pointer",fg,true)
            else: c.icon = glove.preview()
            c.accessibility_name = c.text + " pointer" + (", selected" if active else "")
        c.add_theme_stylebox_override("normal", U.plate(bg, 15, 11, 0))
        c.add_theme_stylebox_override("hover", U.plate(&"settings.choice_selected_hover" if active else &"settings.choice_off_hover", 15, 11, 0))
        var pressed := U.plate(&"settings.choice_pressed", 15, 11, 0)
        c.add_theme_stylebox_override("pressed", pressed)
        c.add_theme_stylebox_override("hover_pressed", pressed)
        for state in [&"font_color", &"font_hover_color", &"font_focus_color"]:
            U.font_color(c,fg,state)
        for state in [&"font_pressed_color", &"font_hover_pressed_color"]:
            U.font_color(c,U.WHITE,state)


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
    _paint_choices(key, index)
    app.apply_settings()
    ui.refresh_bar()
    db.remember()


func _switch(target: Control, key: String, title: String, explanation: String) -> void:
    var row := U.row(target)
    var label := U.txt(row, title, 18, U.INK, 820)
    U.stretch(label)
    var toggle := U.button(row, "", _toggle.bind(key), U.FOG, U.PINE, "", 38, 12, 19, 17)
    toggle.name = key
    toggle.tooltip_text = explanation
    toggle.set_meta("setting_title",title)
    toggle.custom_minimum_size.x = 90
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
    return Config.preferred(db.settings,section,key,key != "fps")


func _managed(section: String, key: String) -> bool:
    if section == WORLD and key == "lighting": return not app.configured_lighting().is_empty()
    if key == "vsync":
        if Platform.hosted(): key = "host_vsync"
        if Config.text(DISPLAY,key,"auto",["auto","on","off"]) == "auto": return false
    return Config.prefers_file(section,key)


func _paint_switch(key: String) -> void:
    if not _switches.has(key):
        return
    var on := _flag(key)
    var toggle: Button = _switches[key]
    var unavailable := false
    if key == "focus": unavailable = db.graphics_quality() < 2
    if key == "cinematic": unavailable = db.graphics_quality() != 3 or not app.stage.light.cinematic_supported
    var section := WORLD if key == "wildlife" else (SOUND if key == "directional" else DISPLAY)
    toggle.disabled = unavailable or _managed(section,key)
    on = on and not unavailable
    toggle.text = "On" if on else "Off"
    toggle.accessibility_name = str(toggle.get_meta("setting_title")) + "   ·   " + toggle.text
    U.glyph_icon(toggle,"check" if on else "minus",U.PINE if on else U.SOFT)
    toggle.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
    toggle.add_theme_constant_override("icon_max_width", 19)
    toggle.add_theme_stylebox_override("normal", U.plate(U.MINT if on else U.FOG, 19, 13, 0))
    toggle.add_theme_stylebox_override("hover", U.plate(&"settings.switch_on_hover" if on else &"settings.switch_off_hover", 19, 13, 0))


func set_frame_rate_visible(value: bool) -> void:
    if _managed(DISPLAY,"fps"): return
    _fps.visible = value
    _timer = 0.
    db.settings.fps = value
    _paint_switch("fps")
    if app.mode == "hud_shortcuts": shortcut_editor.update_clear_button()


func _toggle(key: String) -> void:
    var section := WORLD if key == "wildlife" else (SOUND if key == "directional" else DISPLAY)
    if _managed(section,key): return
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
    _paint_switch(key)
    db.remember()


func _level(parent: Control, key: String, title: String) -> void:
    var group := U.col(parent, 4, BoxContainer.ALIGNMENT_CENTER)
    group.size_flags_vertical = U.H
    var row := U.row(group, 8)
    var value := _level_percent(key)
    U.stretch(U.txt(row, title, 18, U.INK, 820))
    var label := U.txt(row, "%d%%" % value, 17, U.PINE, 880)
    var bar := _slider(group, key, Vector2(0., 100.), 1., value)
    bar.editable = not _managed(SOUND,key)
    _levels[key] = [bar,label]
    bar.value_changed.connect(_volume.bind(key, label))


func _slider(parent: Control, key: String, bounds: Vector2, step: float, value: float) -> HSlider:
    var bar := HSlider.new()
    bar.name = key
    bar.min_value = bounds.x
    bar.max_value = bounds.y
    bar.step = step
    bar.value = value
    bar.custom_minimum_size.y = 34
    bar.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    bar.focus_mode = Control.FOCUS_CLICK
    U.bind_appearance(bar,^"theme_override_icons/grabber",_slider_knob.bind(&"settings.slider_outline",&"settings.slider_fill"))
    U.bind_appearance(bar,^"theme_override_icons/grabber_highlight",_slider_knob.bind(&"settings.slider_highlight_outline",&"settings.slider_highlight_fill"))
    U.bind_appearance(bar,^"theme_override_icons/grabber_disabled",_slider_knob.bind(&"settings.slider_disabled_outline",&"settings.slider_disabled_fill"))
    parent.add_child(bar)
    return bar


func _slider_knob(outline: StringName, fill: StringName) -> Texture2D:
    var colors := [U.svg_color(outline), U.svg_color(fill)]
    var cached: Array = _knobs.get(outline,[])
    if not cached.is_empty() and cached[0] == colors: return cached[1]
    var thumb := Image.new()
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="26" height="26"><circle cx="13" cy="13" r="10" stroke="%s" stroke-width="4" fill="%s"/></svg>' % colors
    thumb.load_svg_from_string(svg)
    thumb.fix_alpha_edges()
    var texture := ImageTexture.create_from_image(thumb)
    _knobs[outline] = [colors,texture]
    return texture


func _volume(value: float, key: String, label: Label) -> void:
    db.settings[key] = value * .01
    label.text = "%d%%" % roundi(value)
    # Apply each drag sample to the mixer. Coalesce writes to disk.
    app.apply_sound_settings()
    if app.mode == "sound_detail": switch_set.refresh()
    if key in ["key_level","effects"]: app.modules.editor.refresh_typing()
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
    if app.mode == "settings" and _banks.has("quality"):
        var quality: int = db.graphics_quality()
        _paint_choices("quality",quality)
        _quality_text.text = DETAIL[quality]
        _paint_choices("lighting",LIGHTS.find(app.wall_clock_mode))
        _paint_choices("weather",WEATHER.find(_weather()))
        _paint_choices("cursor",int(glove.enabled))
        if _banks.has("app_theme"): _paint_choices("app_theme",theme_index())
    for key: String in _switches: _paint_switch(key)
    for key: String in _levels:
        var value := _level_percent(key)
        var bar: HSlider = _levels[key][0]
        bar.set_value_no_signal(value)
        bar.editable = not _managed(SOUND,key)
        _levels[key][1].text = "%d%%" % value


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
    var body := _page("Island backups", "Restore on this PC with the same Windows account and save location.", "settings", 823, 536)
    var steps := U.col(U.sheet(body, U.WHITE, 22, 18, 15, 0), 8)
    _heading(steps, "folder", "Before you close the game")
    U.wrap(U.txt(steps, "Finish any imports, save your work and use Show tools below. Quit the game and close any editors using island files.", 18, U.INK, 720))
    _heading(steps, "history", "When the island is closed")
    U.wrap(U.txt(steps, "Run Backup.cmd to make a new .baybackup file. Run Restore.cmd to check and restore a trusted copy. Your previous island stays in a rollback folder.", 18, U.INK, 720))
    var privacy := U.col(U.sheet(body, &"settings.privacy_background", 22, 18, 15, 0), 6)
    U.txt(privacy, "Keep your backup private", 20, DANGER, 930)
    U.wrap(U.txt(privacy, "Island files, local code, chats and browsing history are unencrypted. Back up linked project folders separately. Cookies, website logins and Windows credentials stay outside the archive.", 17, U.INK, 720))
    U.gap(body)
    var actions := U.row(body, 12)
    var show := U.button(actions, "Show tools", _show_tool, U.PINE, U.WHITE, "folder")
    show.name = "ShowTools"
    show.tooltip_text = _backup_tool()
    U.gap(actions)
    U.button(actions, "Back", app.back, U.FOG, U.INK, "back").name = "BackToOptions"


func help(args: Dictionary) -> void:
    var chapter := posmod(int(args.get("chapter", 0)), Guide.CHAPTERS.size())
    var body := _page("Island guide", "Skipper’s shortcuts for getting around Puffin Bay.", "help", 922, 576)
    Guide.draw(app, body, chapter, _chapter)


func _chapter(index: int) -> void:
    app.args.chapter = posmod(index, Guide.CHAPTERS.size())
    app.redraw()


func style(_args: Dictionary) -> void:
    var body := _page("Kitt’s outfits", "Choose a look for the bay’s courier.", "style", 958, 619)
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
    if app.modules.has("postcards") and app.modules.postcards.pending():
        warnings.append(["camera", "A postcard is unfinished."])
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
    var panel := U.sheet(U.center(ui.overlay), U.PAPER, 31, 27, 25, 15)
    U.fill(panel.get_parent())
    panel.name = "CheckQuit"
    panel.custom_minimum_size.x = 565
    var box := U.col(panel, 17)
    var title := U.row(box, 12)
    U.texture(title, U.Art.icon("puffin"), 64)
    var text := U.col(title, -1)
    U.txt(text, session[0] if session else "Leave Puffin Bay?", 29, U.INK, 950)
    var explanation := U.txt(text, session[1] if session else "Your island saves automatically.", 18, U.SOFT, 760)
    if session:
        U.stretch(text)
        U.wrap(explanation).custom_minimum_size.x = 420
    _quit_state = _warnings()
    if _quit_state:
        var paper := U.sheet(box, &"settings.quit_warning_background", 18, 13, 13, 0)
        var holder:Control = paper
        if _quit_state.size()>6:
            holder=U.scroll(paper,236)
        var notes := U.col(holder, 10)
        U.stretch(notes)
        for warning in _quit_state:
            var row := U.row(notes, 9)
            U.glyph(row, warning[0], 21, DANGER)
            U.txt(row, warning[1], 17, DANGER, 820)
    var editor = app.modules.get("editor")
    var dirty: bool = editor != null and editor.dirty()
    if dirty or _keeping:
        var drafts := U.sheet(box, U.MINT, 18, 14, 14, 0)
        var actions := U.col(drafts, 9)
        var message := "Restore unsaved code on this PC next time. Project files stay untouched."
        if _quit_state.size() > 1:
            message += " Other unfinished work can still be lost."
        U.wrap(U.txt(actions, message, 17, U.PINE, 760))
        var keep_label := "Keep drafts and continue" if session else "Keep drafts and quit"
        var keep := U.button(actions, "Keeping drafts…" if _keeping else keep_label, _keep_and_quit, U.PINE, U.WHITE, "edit", 48, 14, 17, 18)
        keep.name = "KeepDrafts"
        keep.disabled = _keeping or not editor.launched
    if _keep_error:
        U.wrap(U.txt(box, _keep_error, 17, DANGER, 810))
    var buttons := U.row(box, 12)
    var stay := U.button(buttons, "Stay here", app.back, U.MINT if dirty else U.PINE, U.PINE if dirty else U.WHITE, "back", 49, 13, 18, 18)
    U.stretch(stay).name = "CancelQuit"
    var exit_text := "Discard and quit" if dirty else ("Quit anyway" if _quit_state else "Save and quit")
    if session: exit_text = "Discard drafts and continue" if dirty else session[2]
    var exit := U.button(buttons, exit_text, _quit, U.FOG, DANGER, "", 49, 13, 18, 18)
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

