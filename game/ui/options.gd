extends Node
## Preferences and personalisation. Each page owns its view.
## Keep the current island and native jobs alive while switching between pages.
const U = preload("res://ui/paint.gd")
const SettingsView := preload("res://ui/settings/settings_view.gd")
const Guide = preload("res://ui/settings/guide.gd")
const Book := preload("res://ui/menu_book.gd")
const MenuLayout := preload("res://ui/menu_layout.gd")
const StockSettings := preload("res://ui/settings/stock_settings.gd")
const SettingsBackup := preload("res://config/settings_backup.gd")
const SKY_ART := [
    preload("res://assets/art/settings/day.svg"), preload("res://assets/art/settings/sunset.svg"),
    preload("res://assets/art/settings/night.svg"), preload("res://assets/art/settings/local.svg")
]
const WEATHER_ART := [
    preload("res://assets/art/settings/clear.svg"), preload("res://assets/art/settings/rain.svg"),
    preload("res://assets/art/settings/snow.svg")
]
const CHOICE_SYMBOLS := {
    "lighting": ["time_day", "time_sunset", "time_night", "time_local"],
    "weather": ["weather_clear", "weather_rain", "weather_snow"],
}
const DOCK_LABELS := {
    "dock_position": ["Top", "Bottom"],
    "dock_density": ["Standard", "Compact"],
    "dock_width": ["Fit contents", "Full width"],
    "dock_visibility": ["Reserve space", "Overlay", "Auto-hide"],
    "dock_app_titles": ["Always show", "Always hide", "Auto"],
}
const WindowPreview = preload("res://ui/settings/window_preview.gd")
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
    "Higher GPU load. Soft shadows and anti-aliasing matched to the render resolution.",
    "Highest GPU load. Finer shadows, close-ups and skylight."
]
const VOLUMES := {"master": 1., "effects": .73, "ambience": .57, "footsteps": 1.}
const CHOICE_KEYS := {"lighting":[WORLD,"lighting"],"weather":[WORLD,"weather"],"quality":[DISPLAY,"quality"],
    "cursor":[DISPLAY,"glove_cursor"],"app_theme":[DISPLAY,"app_theme"],"accent_color":[DISPLAY,"accent_color"],
    "dock_position":["desktop.dock","position"],"dock_visibility":["desktop.dock","visibility"],
    "dock_density":["desktop.dock","density"],"dock_width":["desktop.dock","width"],
    "dock_app_titles":["desktop.dock","app_titles"],"pockets_position":["preferences.hud","pockets_position"],
    "sharing_position":["preferences.hud","sharing_position"]}
const DANGER := &"settings.destructive_text"

var app
var db
var ui
var character_preview := preload("res://ui/settings/character_preview.gd").new()
var glove := preload("res://ui/glove_cursor.gd").new()
var connections := preload("res://ui/settings/connections.gd").new()
var system := preload("res://ui/settings/system_panel.gd").new()
var player_update := preload("res://ui/settings/player_update.gd").new()
var shortcut_editor := preload("res://ui/settings/shortcut_editor.gd").new()
var plugin_settings := preload("res://ui/settings/plugin_settings.gd").new()
var hud_animation := preload("res://ui/settings/hud_animation.gd").new()
var _preview: WindowPreview
var dock_editor := preload("res://ui/settings/dock_editor.gd").new()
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
        "settings": settings, "help": help, "player_characters": player_characters, "stock_settings": stock_settings,
        "backup": backup, "confirm_quit": confirm_quit, "sound_detail": sound_detail,
        "connections": connections.draw, "hud_shortcuts": shortcut_editor.draw,
        "hud_animation": hud_animation.draw, "plugins": plugin_settings.draw, "displays": displays,
    })
    if app.feeds.nested:
        app.pages["window_settings"] = window_settings
        app.pages["dock_settings"] = dock_editor.draw
    connections.setup(app)
    system.setup(app)
    if preload("res://desktop/platform.gd").computer_settings():
        app.pages["system_panel"] = system.draw
    shortcut_editor.setup(self)
    plugin_settings.setup(self)
    hud_animation.setup(self)
    dock_editor.setup(self)
    app.screen_change.connect(_changing_page)
    app.plugins.changed.connect(character_preview.refresh_characters, CONNECT_DEFERRED)
    app.tick.connect(_tick)
    app.applied_settings.connect(_refresh_preferences)
    DisplayServer.set_system_theme_change_callback(_refresh_system_theme)
    Config.watch(self,["preferences.hud_animation","profile"],hud_animation.reload)
    Config.watch(self,["desktop.dock","profile"],func(): _refresh_dock_choices.call_deferred())
    Config.watch(self,["preferences.hud","profile"],func(): _refresh_hud_choices.call_deferred())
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
            _reading.text = L10n.text("%d fps") % int(app.world_rendering.frames_per_second())
    if _save_delay > 0.:
        _save_delay -= delta
        if _save_delay <= 0.:
            db.remember()
    if app.mode == "player_characters":
        character_preview.animate(delta)
    if app.mode == "confirm_quit" and not app.busy and _quit_state != _warnings():
        app.redraw()


func _changing_page(previous: String, _next: String) -> void:
    if previous == "system_panel":
        system.leave()
    if previous == "connections":
        connections.leave()
    if previous == "hud_animation": hud_animation.leave()
    if previous in ["plugins","plugin_details"]: plugin_settings.leave()
    if previous in ["settings","sound_detail","hud_shortcuts","hud_animation","dock_settings","window_settings"]:
        clear_preferences()
    if previous == "settings": _settings = null


func _input(event: InputEvent) -> void:
    if not app or not app.initialized or app.busy or not event is InputEventKey:
        return
    if not event.pressed or event.echo or event.ctrl_pressed or event.alt_pressed:
        return
    if app._choosing_file():
        return
    if event.keycode == KEY_ESCAPE and app.mode == "settings" and is_instance_valid(_settings) and _settings.cancel_agent_rule():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode == "hud_shortcuts" and shortcut_editor.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode == "system_panel" and system.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode == "connections" and connections.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_ESCAPE and app.mode in ["plugins","plugin_details"] and plugin_settings.cancel_prompt():
        app.consume()
    elif event.keycode == KEY_F11 and not app.ui.teaching() and not (app.feeds.nested and (
            app.monitors.workspace.keys.bindings or app.monitors.app_has_keyboard() or event.meta_pressed)):
        _toggle("fullscreen")
        app.consume()
    elif app.mode == "help" and event.keycode in [KEY_LEFT, KEY_RIGHT]:
        _chapter(int(app.args.get("chapter", 0)) + (1 if event.keycode == KEY_RIGHT else -1))
        app.consume()


func _page(title: String, subtitle: String, badge: String, _width := 0, _height := 0, scrollable := false) -> VBoxContainer:
    var book := _book(title,subtitle,badge)
    return book.scroll_page() if scrollable else book.body


func _book(title: String, subtitle: String, _badge: String) -> Book:
    var book := Book.new()
    book.setup(app,title,subtitle)
    return book


func theme_index() -> int:
    return APP_MODES.find(U.theme_mode(db.settings))


func accent_index() -> int:
    return U.Palette.ACCENTS.find(U.accent_mode(db.settings))


func set_theme_index(index: int) -> bool:
    if index < 0 or index >= APP_MODES.size() or Config.prefers_file(DISPLAY,"app_theme"): return false
    db.settings.app_theme = APP_MODES[index]
    _apply_theme(db.settings.app_theme)
    return true


func _refresh_system_theme() -> void:
    U.apply_theme(U.theme_mode(db.settings),U.accent_mode(db.settings))


func _apply_theme(mode: String) -> void:
    U.apply_theme(mode,U.accent_mode(db.settings))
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


func displays(_args: Dictionary) -> void:
    var panel := preload("res://ui/settings/displays.gd").new()
    _page(L10n.text("Displays"), "", "desktop", 0, 0, true).add_child(panel)
    panel.setup(app)


func restore_settings_focus() -> void:
    var book = ui.menu_book()
    if book: book.restore_location.call_deferred({},true)


func stock_settings(args: Dictionary) -> void:
    var book := Book.new()
    var body := book.setup(app,args.get("title",L10n.text("Stock settings")))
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
    var book := _book(L10n.text("Window layout"),"","settings")
    var box := book.scroll_page()
    _preview = WindowPreview.new()
    _preview.setup(book)
    _layout_choices(U.col(box,U.LG))
    _dock_choices(box)
    var appearance := L10n.text("Window appearance")
    U.button(box,appearance,app.open.bind("stock_settings",{
        "sections":["desktop.windows","desktop.layout"],"title":appearance
    }),U.FACE,U.INK,"window_restore").name = "OpenWindowAppearance"
    U.button(box,L10n.text("Customize dock"),app.open.bind("dock_settings"),U.FACE,U.INK,"sliders").name = "OpenDockSettings"
    var footer := book.footer()
    U.wrap(U.txt(footer,L10n.text("Use Layout in the dock to change this desk only."),U.CAPTION,U.SOFT,U.REGULAR))
    U.button(footer,L10n.text("Done"),app.back,U.ACTIVE,U.ACTIVE_INK,"check",U.TOOL).name = "DoneWindowSettings"


func _dock_group(box: Control, title: String) -> Control:
    if app.mode=="dock_settings":
        var line := U.row(box,U.MD)
        U.min_width(U.txt(line,title,U.BODY,U.INK,U.HEAVY),U.TILE_LG)
        return line
    var group := U.col(box,U.MD)
    U.txt(group,title,U.LEAD,U.INK,U.HEAVY)
    return group


func _dock_choices(box: Control) -> void:
    _dock_row(box,"position",L10n.text("Dock position"))
    if app.mode == "dock_settings":
        _dock_row(box,"density",L10n.text("Dock size"))
        _dock_row(box,"width",L10n.text("Dock width"))
    _dock_row(box,"visibility",L10n.text("Visibility"))
    _dock_row(box,"app_titles",L10n.text("App titles"))


func _dock_row(box: Control, key: String, title: String) -> void:
    var dock = app.monitors.workspace.dock
    var bank := "dock_"+key
    _choices(_dock_group(box,title),bank,DOCK_LABELS[bank],dock.CHOICES[key].find(dock.preference(key)),
        _pick_dock.bind(key))


func _pick_dock(index: int, key: String) -> void:
    var space = app.monitors.workspace
    space.set_dock_preference(key,space.dock.CHOICES[key][index])
    _refresh_dock_choices(false)


func _dock_hint(bank: String, index: int) -> String:
    match bank:
        "dock_visibility":
            return [L10n.text("Keep the dock visible and make room for it."),
                L10n.text("Keep the dock visible above app windows."),
                L10n.text("Move to the dock’s screen edge to show it over your windows.")][index]
        "dock_density":
            if index == 1: return L10n.text("Use smaller icons and numbered workspaces. Hover to see names.")
        "dock_width":
            if index == 1: return L10n.text("Stretch the dock across the screen.")
        "dock_app_titles":
            if index == 2: return L10n.text("Fit names where space allows. On a full-width dock, show the focused window in the center.")
    return ""


func pockets_index() -> int:
    return maxi(0,ui.EDGE_POSITIONS.find(ui.pockets_position()))


func _pick_pockets_position(index: int) -> void:
    ui.set_pockets_position(ui.EDGE_POSITIONS[index])
    _paint_choices("pockets_position",pockets_index())


func sharing_index() -> int:
    return maxi(0,ui.EDGE_POSITIONS.find(ui.sharing_position()))


func _pick_sharing_position(index: int) -> void:
    ui.set_sharing_position(ui.EDGE_POSITIONS[index])
    _paint_choices("sharing_position",sharing_index())


func _refresh_hud_choices() -> void:
    if app.mode != "settings" or not (_banks.has("pockets_position") or _banks.has("sharing_position")): return
    if _banks.has("pockets_position"):
        _paint_choices("pockets_position",pockets_index())
    if _banks.has("sharing_position"):
        _paint_choices("sharing_position",sharing_index())
    if is_instance_valid(_settings): _settings.refresh()


func _refresh_dock_choices(refresh_items := true) -> void:
    if app.mode not in ["window_settings","dock_settings"] or not _banks.has("dock_position"): return
    var shelf = app.monitors.workspace.dock
    for key: String in shelf.CHOICES:
        if _banks.has("dock_"+key):
            _paint_choices("dock_"+key,shelf.CHOICES[key].find(shelf.preference(key)))
    if app.mode == "dock_settings":
        if refresh_items: dock_editor.refresh()
    elif is_instance_valid(_preview): _preview.layout(_preview.mode,shelf.edge,shelf.visibility_mode)


func _layout_choices(box: Control, show_desk := false) -> void:
    U.clear(box)
    var space = app.monitors.workspace
    var mode: String = space.default_layout()
    var heading := U.row(box,U.GAP)
    U.txt(heading,L10n.text("Default layout"),U.LEAD,U.INK,U.HEAVY)
    _preview.layout(space.layout_name if show_desk else mode,space.dock.edge,space.dock.visibility_mode)
    LayoutPicker.draw(box,mode,_pick_default.bind(box),true)
    if Config.prefers_file("desktop.layout","default_window_layout"):
        U.wrap(U.txt(box,L10n.text("Default layout is managed by the configuration file."),U.SMALL,U.SOFT))
    else:
        U.wrap(U.txt(box,LayoutPicker.description(mode),U.SMALL,U.SOFT,U.REGULAR))
    var desk := U.row(U.sheet(box,U.WHITE,U.R_CONTROL,U.LG,U.MD))
    U.glyph(desk,"laptop" if space.computer else "desktop",U.ICON,U.PINE)
    var title := U.stretch(U.col(desk,0))
    U.trim(U.txt(title,space.title(space.computer),U.BODY,U.INK,U.HEAVY))
    var desk_label := L10n.text("Follows default") if space.follows_default else L10n.text("Desk layout")
    U.txt(title,desk_label + "   ·   " + LayoutPicker.label(space.layout_name),U.CAPTION,U.SOFT,U.REGULAR).name = "DeskLayoutCaption"
    var selector := U.dropdown(desk,L10n.text("Desk layout"))
    selector.name = "DeskLayout"
    selector.add_item(L10n.text("Use default"))
    for option: String in LayoutPicker.CHOICES:selector.add_item(LayoutPicker.label(option))
    selector.select(0 if space.follows_default else 1+LayoutPicker.CHOICES.keys().find(space.layout_name))
    selector.item_selected.connect(func(index: int):
        space.set_layout("default" if index==0 else LayoutPicker.CHOICES.keys()[index-1])
        _layout_choices(box,true)
    )
    if not space.follows_default:
        U.round_btn(desk,"reload",L10n.text("Use default"),_follow_default.bind(box),U.TOOL,U.FACE).name = "UseDefaultLayout"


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


func sound_detail(_args: Dictionary) -> void:
    # Keep existing direct links to the focused mixer working.
    var book := _book(L10n.text("Footsteps"),L10n.text("Footstep volume follows the Sound effects level."),"settings")
    var box := book.scroll_page()
    U.separation(box, U.SM)
    var levels := U.col(U.sheet(box, U.WHITE, U.R_CARD, U.XL, U.MD), U.SNUG)
    _level(levels, "effects", L10n.text("Sound effects"))
    _level(levels, "footsteps", L10n.text("Footsteps"))
    _sound_managed = U.wrap(U.txt(levels,L10n.text("Some levels are managed in the game configuration."),U.SMALL,U.SOFT,U.REGULAR))
    _sound_managed.visible = _levels.values().any(func(level): return not level[0].editable)
    var row := MenuLayout.flow(book.footer())
    U.stretch(row)
    U.txt(row,L10n.text("Check your levels"),U.LEAD,U.INK,U.HEAVY)
    footstep_samples(row)
    U.primary(row,L10n.text("Done"),app.back,"check",U.TOOL).name = "DoneSound"


func footstep_samples(row: Control) -> void:
    for surface in [[L10n.text("Grass"),"grass","StepGrass"], [L10n.text("Boards"),"wood","StepBoards"],
            [L10n.text("Snow"),"snow","StepSnow"]]:
        var trial := U.secondary(row,surface[0],app.sound.step.bind(surface[1]),"play",U.TOOL)
        trial.pressed.disconnect(U._cue)
        trial.name = surface[2]
        trial.accessibility_name = L10n.text("Play footsteps on %s") % surface[0]


func _heading(target: Control, icon: String, words: String) -> void:
    var title := U.row(target, U.GAP)
    U.glyph(title, icon, U.ICON, U.PINE)
    U.txt(title, words, U.LEAD, U.DARK, U.HEAVY)


func _choices(target: Control, key: String, names: Array, selected: int, select := Callable()) -> void:
    var in_settings: bool = app.mode == "settings" or DOCK_LABELS.has(key)
    var strip: Control = U.grid(target,names.size(),U.GAP) if in_settings else U.row(target,U.SM)
    if app.mode=="dock_settings":U.stretch(strip)
    if in_settings:
        var fit := func():
            var cell := maxi(U.px(U.NORMAL),U.px(U.SMALL)*8)
            if key == "weather": cell = maxi(cell,U.px(U.ICON_FEATURE) + U.px(U.SMALL)*6)
            var room := target.size.x - (U.px(U.TILE_LG)+U.px(U.MD) if app.mode=="dock_settings" else 0)
            if key == "accent_color":
                strip.columns = 3 if room >= cell * 3 + U.px(U.GAP) * 2 else 2
                return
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
        var swatch := key == "accent_color"
        var pair := weather or key == "cursor" or swatch
        var height := U.TILE_MD if stamp else U.ROW_SM if weather else U.LARGE if key.begins_with("dock_") else U.HERO if in_settings else U.TOOL
        if swatch: height = U.ACTION
        if app.mode == "dock_settings": height = U.TOOL
        var label := L10n.weather(names[index]) if weather else L10n.text(names[index])
        var button := U.button(strip,"" if stamp or pair else label,action,U.FACE,U.INK,"",height,U.SM,U.R_CONTROL,U.SMALL)
        if stamp:
            _sky_stamp(button,SKY_ART[index],label,CHOICE_SYMBOLS.lighting[index])
        elif pair:
            var copy := U.row(button,U.SM,BoxContainer.ALIGNMENT_CENTER)
            U.fill(copy)
            if swatch:
                var chip := Panel.new()
                chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
                chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
                copy.add_child(chip)
                U.min_width(chip,U.ICON)
                U.min_height(chip,U.ICON)
                chip.add_theme_stylebox_override("panel",U.plate("accent_picker." + U.Palette.ACCENTS[index],
                    U.R_SMALL,0,0,0,U.CONTROL_OUTLINE,U.RULE))
            else:
                var art := U.texture(copy,WEATHER_ART[index] if weather else null,U.ICON_FEATURE if weather else U.ICON_LG)
                art.name = "ChoiceArt"
            U.txt(copy,label,U.SMALL,U.INK,U.HEAVY).name = "ChoiceLabel"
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
            if app.mode == "settings":
                c.tooltip_text = L10n.text("Managed by the game configuration") if c.disabled else ""
        if key == "app_theme":
            c.tooltip_text = L10n.text("Appearance is managed by the game configuration.") if c.disabled else \
                L10n.text("Sets the theme for Nooken and supported apps. System follows the operating system’s appearance.")
        if DOCK_LABELS.has(key):
            c.tooltip_text = L10n.text("Managed by the game configuration") if c.disabled else _dock_hint(key,i)
            c.accessibility_description = c.tooltip_text
        if key == "pockets_position":
            c.tooltip_text = L10n.text("Pockets position is managed by the game configuration.") if c.disabled else \
                L10n.text(SettingsView.POCKETS_POSITION.tips[i])
        if key == "sharing_position":
            c.tooltip_text = L10n.text("Sharing banner position is managed by the game configuration.") if c.disabled else \
                L10n.text(SettingsView.SHARING_POSITION.tips[i])
        if app.mode == "settings": c.accessibility_description = c.tooltip_text
        U.set_choice(c,i == selected)
        var label := c.find_child("ChoiceLabel",true,false) as Label
        if not label: continue
        var ink := U.ACTIVE_INK if i == selected else U.INK
        U.font_color(label,ink)
        c.accessibility_name = label.text + (L10n.text(" pointer") if key == "cursor" else "") + (L10n.text(", selected") if i == selected else "")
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
    if key == "accent_color":
        if index < 0 or index >= U.Palette.ACCENTS.size() or _managed(DISPLAY,key): return
        db.settings.accent_color = U.Palette.ACCENTS[index]
        _refresh_system_theme()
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
    toggle.set_meta(&"setting_explanation", explanation)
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
    _paint_switch("focus")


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


func explain_lock(control: Control, managed: bool, explanation := "") -> void:
    control.tooltip_text = L10n.text("Managed by the game configuration") if managed else explanation
    control.accessibility_description = control.tooltip_text


func _paint_switch(key: String) -> void:
    if not _switches.has(key):
        return
    var on := _flag(key)
    var toggle: Button = _switches[key]
    var unavailable := false
    if key == "focus": unavailable = not app.stage.light.distance_blur_available(db.graphics_quality())
    if key == "cinematic": unavailable = db.graphics_quality() != 3 or not app.stage.light.cinematic_supported
    var managed := switch_managed(key)
    toggle.disabled = unavailable or managed
    explain_lock(toggle,managed,toggle.get_meta(&"setting_explanation"))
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
        mute = U.round_btn(row,"volume",L10n.text("Mute ") + title,_mute.bind(key),U.ACTION,U.FACE,U.INK)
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
    bar.accessibility_name = title + L10n.text(", percent")
    _levels[key] = [bar,label]
    if quick:
        _levels[key].append(mute)
        bar.drag_ended.connect(_preview_audio.bind(key))
    _refresh_mute(key)
    bar.value_changed.connect(_volume.bind(key,label))


func _preview_audio(changed: bool, key: String) -> void:
    if changed and _level_percent(key) > 0:
        if key == "footsteps": app.sound.step("grass")
        else: app.sound.preview_level(key)


func _refresh_mute(key: String) -> void:
    var channel: Array = _levels[key]
    var bar: HSlider = channel[0]
    bar.editable = not _managed(SOUND,key)
    explain_lock(bar,not bar.editable)
    if channel.size() < 3: return
    var muted := bar.value == 0.
    var button: Button = channel[2]
    button.disabled = not bar.editable
    button.accessibility_name = (L10n.text("Unmute ") if muted else L10n.text("Mute ")) + L10n.text(SettingsView.MAIN_CHANNELS[key])
    button.tooltip_text = button.accessibility_name if bar.editable else bar.tooltip_text
    button.accessibility_description = bar.tooltip_text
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
        if _banks.has("accent_color"): _paint_choices("accent_color",accent_index())
    for key: String in _switches: _paint_switch(key)
    for key: String in _levels:
        if not is_instance_valid(_levels[key][0]): continue
        var value := _level_percent(key)
        var bar: HSlider = _levels[key][0]
        bar.set_value_no_signal(value)
        _levels[key][1].text = "%d%%" % value
        _refresh_mute(key)
    if app.mode == "sound_detail" and is_instance_valid(_sound_managed):
        _sound_managed.visible = _levels.values().any(func(level): return not level[0].editable)
    if is_instance_valid(_settings): _settings.refresh()


func _backup_copies(folder: String) -> Array[Dictionary]:
    var copies: Array[Dictionary] = []
    var directory := DirAccess.open(folder)
    if not directory: return copies
    for filename: String in directory.get_files():
        if filename.get_extension().to_lower() != SettingsBackup.EXTENSION or directory.is_link(filename): continue
        var path := folder.path_join(filename)
        var file := FileAccess.open(path, FileAccess.READ)
        if not file: continue
        copies.append({"path": path, "time": FileAccess.get_modified_time(path), "size": file.get_length()})
    copies.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        if a.time != b.time: return a.time > b.time
        return a.path.naturalnocasecmp_to(b.path) < 0)
    return copies


func _open_backup_folder() -> void:
    var folder := SettingsBackup.folder(db.root)
    if DirAccess.make_dir_recursive_absolute(folder) != OK:
        app.toast(L10n.text("Couldn’t open the backup folder."), "folder")
        return
    if app.feeds.nested:
        app.monitors.workspace.open_path(folder)
    elif OS.shell_open(folder) != OK:
        app.toast(L10n.text("Couldn’t open the backup folder."), "folder")


func _create_settings_backup() -> void:
    var result := SettingsBackup.create(db, app.game_config)
    if result.has("error"):
        app.toast(result.error, "help")
        return
    app.redraw()
    var create := ui.overlay.find_child("CreateBackup", true, false) as Button
    if create: create.grab_focus.call_deferred()
    app.toast(L10n.text("Settings backup saved."), "check")


func _import_settings_backup() -> void:
    app.file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Import settings backup", _confirm_settings_restore,
        "", PackedStringArray(["*.baysettings ; Nooken settings"]), SettingsBackup.folder(db.root))


func _confirm_settings_restore(path: String) -> void:
    if app.mode != "backup": return
    var data := SettingsBackup.read(path, app.game_config)
    if data.has("error"):
        app.toast(data.error, "help")
        return
    app.open("confirm_quit", {"settings_restore": data, "backup_name": path.get_file().strip_escapes()})


func backup(_args: Dictionary) -> void:
    var body := _page(L10n.text("Settings backups"), "", "settings", 0, 0, true)
    U.wrap(U.txt(body, L10n.text("Copy your game preferences and Stock settings between devices."), U.BODY, U.SOFT, U.REGULAR))
    var actions := MenuLayout.flow(body)
    U.button(actions, L10n.text("Back up now"), _create_settings_backup, U.ACTIVE, U.ACTIVE_INK, "download").name = "CreateBackup"
    U.button(actions, L10n.text("Open folder"), _open_backup_folder, U.FACE, U.INK, "folder").name = "OpenBackupFolder"
    U.button(actions, L10n.text("Import"), _import_settings_backup, U.FACE, U.INK, "upload").name = "ImportBackup"
    _draw_backup_history(body, _backup_copies(SettingsBackup.folder(db.root)))
    var privacy := U.row(body, U.SM)
    U.glyph(privacy, "help", U.ICON_SM, U.SOFT)
    U.wrap(U.txt(privacy, L10n.text("Keep your backups private."), U.SMALL, U.SOFT, U.REGULAR))


func _draw_backup_history(body: VBoxContainer, copies: Array[Dictionary]) -> void:
    var history := U.col(U.sheet(body, U.WHITE, U.R_CARD, U.LG, U.MD), U.SM)
    history.name = "BackupHistory"
    U.txt(history, L10n.text("Backup history"), U.LEAD, U.HEADING_INK, U.HEAVY)
    if copies.is_empty():
        U.wrap(U.txt(history, L10n.text("No backups in this folder yet."), U.SMALL, U.SOFT, U.REGULAR))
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
        var restore := U.button(row, L10n.text("Restore"), _confirm_settings_restore.bind(path), U.FACE, U.INK, "history", U.TOOL)
        restore.name = "RestoreBackup"
        restore.accessibility_name = L10n.text("Restore ") + path.get_file()
        restore.tooltip_text = path.get_file()


func help(args: Dictionary) -> void:
    var chapter := posmod(int(args.get("chapter", 0)), Guide.CHAPTERS.size())
    var book := _book(L10n.text("Island controls"),"","help")
    Guide.draw(app,book.scroll_page(),book.footer(),chapter,_chapter)


func _chapter(index: int) -> void:
    app.args.chapter = posmod(index, Guide.CHAPTERS.size())
    app.redraw()


func player_characters(_args: Dictionary) -> void:
    var body := _page(L10n.text("Playable characters"), L10n.text("Choose a character to play on this island."), "person")
    var people: Array[Dictionary] = app.plugins.characters()
    if people.size() > 1: _cast(body, people)
    # Kitt can also wear a playable model. Other characters bring their own body.
    if app.stage.player.kind == "player": character_preview.draw(app, body)


## Who walks the island, who else is around, and the outfit of the one you play.
func _cast(body: Control, people: Array[Dictionary]) -> void:
    var playing: String = app.stage.player.kind
    var base := playing
    for person: Dictionary in people:
        if person.key == playing: base = person.base
    var row := _choice_row(body, "Characters")
    for person: Dictionary in people:
        if person.key != person.base: continue
        var icon: Variant = person.icon if person.icon else "person"
        var choice := U.button(row, person.name, _choose_character.bind(person.key), U.FACE, U.INK, icon, U.TOOL)
        choice.name = "Character_" + person.key.validate_node_name()
        U.set_choice(choice, base == person.key, false)
    # Everyone else stays where you left them. Call one over, or drop one in beside you.
    var others := people.filter(func(person: Dictionary): return person.key == person.base and person.key != base)
    if others:
        U.txt(body, L10n.text("Call to where you are"), U.SMALL, U.INK)
        var calls := _choice_row(body, "CallHere")
        for person: Dictionary in others:
            var placed: bool = app.plugins.character_spots().has(person.key)
            var words := (L10n.text("Call %s") if placed else L10n.text("Drop in %s")) % person.name
            U.secondary(calls, words, _call_character.bind(person.key), "location", U.TOOL).name = "Call_" + person.key.validate_node_name()
    var looks := people.filter(func(person: Dictionary): return person.base == base)
    if looks.size() > 1:
        U.txt(body, L10n.text("Outfit"), U.SMALL, U.INK)
        var outfits := _choice_row(body, "Outfits")
        for look: Dictionary in looks:
            var choice := U.secondary(outfits, look.outfit if look.outfit else L10n.text("Everyday"), _choose_character.bind(look.key), "shirt", U.TOOL)
            choice.name = "Outfit_" + look.key.validate_node_name()
            U.set_choice(choice, playing == look.key, false)


func _choice_row(body: Control, title: String) -> HFlowContainer:
    var row := HFlowContainer.new()
    row.name = title
    U.separation(row, U.SM, &"h_separation")
    U.separation(row, U.SM, &"v_separation")
    body.add_child(row)
    U.stretch(row)
    return row


func _call_character(key: String) -> void:
    var problem: String = app.plugins.call_character(key)
    if problem: app.toast(problem, "help")
    else: app.redraw()


func _choose_character(key: String) -> void:
    var problem: String = app.plugins.play_character(key)
    if problem: app.toast(problem, "help")
    else: app.redraw()


func _warnings() -> Array:
    var warnings := []
    if app.modules.has("drawer") and app.modules.drawer.busy():
        warnings.append(["folder", L10n.text("Project files are still being copied.")])
    if app.modules.has("board") and app.modules.board.dirty():
        warnings.append(["pin", L10n.text("A board edit or export is unfinished.")])
    if app.service.delivering or app.service.deliveries or app.service.active_transfer or (app.modules.has("workshop") and app.modules.workshop.jobs):
        warnings.append(["bag", L10n.text("File transfers may be interrupted.")])
    for warning: Array in app.plugins.call_hook(&"quit_warnings"):
        if not warning.is_empty(): warnings.append(warning)
    if app.feeds.has_nested_apps():
        warnings.append(["computer", L10n.text("Save your Linux work. Closing this session disconnects Wayland apps.")])
    return warnings


func has_pending_work() -> bool:
    return not _warnings().is_empty()


const SESSION_PROMPTS := {
    "reset": ["Reset game?", "Reload your current island from its saved state.", "Reset game"],
    "fresh": ["Start fresh?", "Open a new test save with the starter island. You can return to your main save from the console.", "Start fresh"],
    "main": ["Return to main save?", "Your test save stays on disk.", "Return to main save"],
}


func confirm_quit(params: Dictionary) -> void:
    var trial := Platform.portable_trial()
    var session: Array = SESSION_PROMPTS.get(params.get("session_action", ""), []).map(func(words): return L10n.text(words))
    if params.has("settings_restore"):
        session = [L10n.text("Restore settings?"), L10n.text("This replaces your preferences and Stock settings. Nooken keeps a copy of your current settings and reloads the island. Save any work in your open apps first."), L10n.text("Restore and reload")]
    elif params.get("update_restart", false):
        session = [L10n.text("Restart Nooken?"), L10n.text("Nooken will save your island and open %s. Save any work in your open apps first.") % player_update.version(player_update.target), L10n.text("Save and restart")]
    elif params.has("language_choice"):
        session = [L10n.text("Change language?"),
            L10n.text("Nooken will save and reload your island to apply the language. Save any work in your open apps first."),
            L10n.text("Save and reload")]
    elif trial and params.get("session_action") == "main":
        session[1] = L10n.text("Your test save lasts until you quit this trial.")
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
    U.texture(title, Book.MARK, U.EMBLEM)
    var text := U.stretch(U.col(title, U.TIGHT))
    var message := L10n.text("Quitting this trial deletes your island and its saves.") if trial else \
        L10n.text("Your island saves automatically.")
    U.wrap(U.txt(text, session[0] if session else L10n.text("Leave Nooken?"), U.TITLE, U.INK, U.HEAVY))
    U.wrap(U.txt(text, session[1] if session else message, U.BODY, U.SOFT, U.REGULAR)).name = "QuitDescription"
    if params.has("settings_restore"):
        var file := U.trim(U.txt(text, params.backup_name, U.SMALL, U.INK, U.HEAVY))
        U.interface_text(file)
        file.tooltip_text = params.backup_name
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
    var buttons := MenuLayout.flow(box,U.GAP)
    var stay := U.cancel(buttons,L10n.text("Stay here"),app.back,"",U.LARGE)
    U.stretch(stay).name = "CancelQuit"
    var exit_text := L10n.text("Quit trial") if trial else L10n.text("Save and quit")
    if session: exit_text = session[2]
    elif _quit_state: exit_text = L10n.text("Quit anyway")
    var destructive := params.has("settings_restore") or params.has("session_action") or not session
    var exit := U.danger(buttons,exit_text,_quit,"",U.LARGE) if destructive else U.primary(buttons,exit_text,_quit,"",U.LARGE)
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
    if app.args.has("language_choice"):
        _change_language(app.args.language_choice)
        return
    var action: String = app.args.get("session_action", "")
    if action:
        app.reload_session(action)
        return
    if app.args.has("settings_restore"):
        var problem := SettingsBackup.restore(db, app.game_config, app.args.settings_restore)
        if problem: app.toast(problem, "help")
        else: app.reload_session("reset")
        return
    app.quittable = true
    app.request_quit(player_update.RESTART if app.args.get("update_restart", false) else 0)


func _change_language(selected: String) -> void:
    if selected not in L10n.MODES or GameConfig.prefers_file(L10n.SECTION, L10n.KEY):
        app.back()
        return
    var settings: Dictionary = db.settings.duplicate(true)
    settings[L10n.KEY] = selected
    if not db.persist("settings", settings):
        app.back()
        app.toast(L10n.text("Couldn’t save the language preference."), "help")
        return
    db.settings[L10n.KEY] = selected
    app.reload_session("reset", true)

