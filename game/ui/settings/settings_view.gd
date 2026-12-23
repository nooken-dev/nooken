extends Node
## The settings window owns navigation and layout. Preferences and side
## effects stay in Options so pages, shortcuts and agents use the same paths.
const U := preload("res://ui/paint.gd")
const AgentCharacters := preload("res://ui/settings/agent_characters.gd")
const Book := preload("res://ui/menu_book.gd")
const MenuLayout := preload("res://ui/menu_layout.gd")
const SettingsSearch := preload("res://ui/settings/settings_search.gd")
const Platform := preload("res://desktop/platform.gd")
const CATEGORIES := Book.SETTINGS
const MAIN_CHANNELS := {
    "master": "Master volume", "ambience": "Ambience",
    "effects": "Sound effects", "footsteps": "Footsteps"
}
const COLOR_THEME := {
    "label": "Color theme",
    "choices": ["Dark", "Light", "System"],
}
const ACCENT_COLOR := {
    "label": "Accent color",
    "choices": ["Yellow", "Orange", "Coral", "Blue", "Teal", "Green", "Pink", "Violet", "Slate"],
}
const GRAPHICS_QUALITY := {
    "label": "Graphics quality",
    "choices": ["Low", "Balanced", "High", "Ultra"],
}
const MOUSE_POINTER := {
    "label": "Mouse pointer",
    "choices": ["System", "Glove"],
}
const POCKETS_POSITION := {
    "label": "Pockets position",
    "choices": ["Auto", "Top", "Bottom"],
    "tips": ["Use the edge opposite the dock.", "Keep the pockets at the top.", "Keep the pockets at the bottom."],
    "hint": "Auto puts the numbered pockets opposite the dock.",
}
const SHARING_POSITION := {
    "label": "Sharing banner position",
    "choices": ["Auto", "Top", "Bottom"],
    "tips": ["Use the edge opposite the dock.", "Keep the banner near the top.", "Keep the banner near the bottom."],
    "hint": "Choose where Stop sharing appears. Auto uses the edge opposite the dock.",
}
const INTERFACE_LANGUAGE := {
    "label": "Language",
    "choices": ["Auto", "English", "Português (Brasil)", "简体中文"],
    "hint": "Auto follows your system language and uses English if it isn’t supported."
}
const LIMITS := [0,30,60,90,120,144,165,240]

var options
var app
var _book: Book
var _search: SettingsSearch
var _scroll: ScrollContainer
var _body: VBoxContainer
var _session: HBoxContainer
var _current := ""
var _stats: Label
var _timer := 0.
var _drive_space: Label
var _drive_usage: ProgressBar
var _drive_fallback := ""
var _scale: HSlider
var _percent: Label
var _quality: OptionButton
var _limit: OptionButton
var _detail: Label
var _reset: Button
var _managed: Label
var _characters: AgentCharacters
var _update_status: Label
var _update_check: Button
var _update_client: Button
var _update_github: Button
var _update_restart: Button


func setup(controller, args: Dictionary) -> void:
    options = controller
    app = options.app
    _book = Book.new()
    var category: String = args.get("category","environment")
    if not CATEGORIES.has(category): category = "environment"
    _book.setup(app,L10n.text(CATEGORIES[category][0]),"",category,select)
    _book.add_child(self)
    _scroll = _book.scroll
    var page := _book.scroll_page()
    _body = U.col(page,U.XL)
    _managed = MenuLayout.hint(page,L10n.text("Some settings are managed in the game configuration."))
    options.player_update.changed.connect(_refresh_update)
    _search = SettingsSearch.new()
    add_child(_search)
    select(category)
    _search.setup(app,_book,select,args)
    _search.set_enabled(not _book.uses_preferences_layout())
    _book.preferences_layout_changed.connect(_preferences_changed)


func _preferences_changed() -> void:
    _search.set_enabled(not _book.uses_preferences_layout())
    _show_category()


func search_shortcut(event: InputEventKey) -> bool:
    return _book.search_shortcut(event)


func select(key: String) -> void:
    if _search: _search.clear()
    if key == _current:
        if key == "agents": cancel_agent_rule()
        return
    _release_resources()
    _current = key
    app.args.category = key
    _show_category()


func _show_category() -> void:
    U.separation(_body,U.XXL if _book.uses_preferences_layout() else U.XL)
    _book.select(_current)
    _book.local_parent()
    options.clear_preferences()
    U.clear(_body)
    if _session:
        U.clear(_session)
        _book.show_footer(false)
        _session = null
    _quality = null
    _scroll.scroll_vertical = 0
    set_process(_current in ["graphics", "system"])
    match _current:
        "environment": _environment()
        "appearance": _appearance()
        "graphics": _graphics()
        "audio": _audio()
        "desktop": _desktop()
        "hud": _hud()
        "controls": _controls()
        "connectivity": _connectivity()
        "integrations": _integrations()
        "agents": _agents()
        "system": _system()
    refresh()


func _exit_tree() -> void:
    _release_resources()


func _release_resources() -> void:
    if _current == "system" and is_instance_valid(app.plugins):
        app.plugins.release_system_metrics(get_instance_id())


func _text(parent: Control, words: String, size_token := U.BODY, role := U.INK) -> Label:
    var label := U.txt(parent,words,size_token,role,U.REGULAR if role == U.SOFT else U.HEAVY)
    return label


func _group(title: String, gap := U.MD) -> VBoxContainer:
    var preferences := _book.uses_preferences_layout()
    var section := U.col(_body,U.SNUG if preferences else gap)
    U.txt(section,title,U.BODY if preferences else U.LEAD,U.INK,U.HEAVY)
    return section


func _rows(parent: Control, gap := U.SM) -> VBoxContainer:
    return U.preferences_list(parent) if _book.uses_preferences_layout() else U.col(parent,gap)


func _hint(parent: Control, words: String) -> Label:
    return U.wrap(_text(parent,words,U.SMALL,U.SOFT))


func _rule() -> void:
    U.min_height(U.panel(_body,&"slider_track",U.R_TRACK),U.RULE)


func _link(parent: Control, id: String, title: String, hint: String, icon: String, action: Callable, external := false) -> void:
    # Layer the non-interactive contents over a single, full-width target.
    if not parent.has_meta(&"preferences_list"):
        MenuLayout.link(parent,id,title,hint,icon,action,external)
        return
    U.preferences_divider(parent)
    var row := U.sheet(parent,U.CLEAR,U.R_CONTROL,0,0)
    var button := U.button(row,"",action,U.CLEAR,U.INK,"",U.ROW_SM)
    U.style_preference_link(row,button)
    button.name = id
    button.size_flags_vertical = Control.SIZE_FILL
    button.accessibility_name = title
    button.accessibility_description = hint
    var content := U.row(U.pad(row,U.LG,U.SNUG),U.MD)
    U.glyph(content,icon,U.ICON,U.HEADING_INK)
    var labels := U.col(content,U.XXS)
    U.stretch(labels)
    U.wrap(U.txt(labels,title,U.BODY,U.INK,U.REGULAR))
    if hint: U.wrap(U.txt(labels,hint,U.CAPTION,U.SOFT,U.REGULAR))
    U.glyph(content,"launch" if external else "right",U.ICON_MD,U.SOFT)


func _environment() -> void:
    var time := MenuLayout.section(_body,L10n.text("Time of day"))
    options._choices(time,"lighting",options.LIGHTS,options.LIGHTS.find(app.wall_clock_mode))
    _hint(time,L10n.text("Local time follows this computer’s clock."))
    options._choices(_group(L10n.text("Weather")),"weather",options.WEATHER,options.WEATHER.find(options._weather()))
    var wildlife := _body
    if _book.uses_preferences_layout(): wildlife = _rows(_body)
    else: _rule()
    options._switch(wildlife,"wildlife",L10n.text("Wildlife"),L10n.text("Show birds, fish and insects around the island."))
    if get_viewport().disable_3d:
        MenuLayout.hint(_body,L10n.text("Leave Work Focus to see the sky and weather change."))
    elif not app.db.outdoors(app.db.area):
        MenuLayout.hint(_body,L10n.text("Step outside to see the sky and weather change."))


func _appearance() -> void:
    var theme_group := MenuLayout.section(_body,L10n.text(COLOR_THEME.label))
    options._choices(theme_group,"app_theme",COLOR_THEME.choices,options.theme_index())
    MenuLayout.hint(theme_group,L10n.text("System follows the operating system’s light or dark appearance. Changes also apply to supported apps."))
    var accent_group := MenuLayout.section(_body,L10n.text(ACCENT_COLOR.label))
    options._choices(accent_group,"accent_color",ACCENT_COLOR.choices,options.accent_index())
    var motion := _body
    if _book.uses_preferences_layout(): motion = _rows(_body)
    else: _rule()
    options._switch(motion,"reduced_motion",L10n.text("Reduce motion"),L10n.text("Limit animated decorations, launch indicators and flashes."))


func _graphics() -> void:
    var boxed := _book.uses_preferences_layout()
    var scale: VBoxContainer
    var frame: HBoxContainer
    var scale_title := L10n.text("3D render scale")
    var scale_hint := L10n.text("Lower values reduce GPU load. Apps and the HUD stay sharp.")
    var limit_title := L10n.text("Frame rate limit")
    var limit_hint := L10n.text("Choose 30 FPS to save power on the desktop.")
    var displays := _rows(_group(L10n.text("Display settings"))) if boxed else U.col(_body,U.MD)
    _link(displays,"DisplaySettings",L10n.text("Displays"),L10n.text("Choose the game display and check connected monitors."),
        "desktop",app.open.bind("displays"))
    if boxed:
        var rendering := _rows(_group(L10n.text("Rendering")))
        var quality := U.preference_row(rendering,L10n.text(GRAPHICS_QUALITY.label))
        _detail = U.wrap(U.txt(quality.get_child(0),"",U.CAPTION,U.SOFT,U.REGULAR))
        _quality = U.dropdown(quality,L10n.text(GRAPHICS_QUALITY.label))
        _quality.name = "QualityPreset"
        _quality.fit_to_longest_item = true
        U.min_width(_quality,U.NORMAL)
        for preset: String in GRAPHICS_QUALITY.choices: _quality.add_item(L10n.text(preset))
        _quality.item_selected.connect(func(index: int):
            if not _quality.disabled: options._choose("quality",index))
        U.activate_preference_row(quality,_quality)
        var scale_row := U.preference_row(rendering,scale_title,scale_hint)
        scale = U.col(scale_row,0)
        U.min_width(scale,U.WIDE)
        _percent = U.txt(scale,"",U.CAPTION,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_RIGHT)
        frame = U.preference_row(rendering,limit_title,limit_hint)
    else:
        _graphics_readings(_body)
        var group := _group(L10n.text(GRAPHICS_QUALITY.label))
        options._choices(group,"quality",GRAPHICS_QUALITY.choices,app.db.graphics_quality())
        _detail = _hint(group,"")
        scale = U.col(_body,U.XS)
        var line := U.row(scale)
        U.wrap(_text(line,scale_title))
        _percent = _text(line,"")
        frame = U.row(_body)
        var rate := U.col(frame,U.XXS)
        U.stretch(rate)
        U.wrap(_text(rate,limit_title))
        _hint(rate,limit_hint)
    U.interface_text(_percent)
    _scale = options._slider(scale,"render_percent",Vector2(50,100),1.,app.stage.render_percent())
    _scale.accessibility_name = L10n.text("3D render scale, percent of preset resolution")
    _scale.value_changed.connect(_set_scale)
    if not boxed: _hint(scale,scale_hint)
    _limit = U.dropdown(frame,L10n.text("Island frame rate limit"))
    _limit.name = "FrameLimit"
    _limit.fit_to_longest_item = boxed
    U.min_width(_limit,U.NORMAL if boxed else U.WIDE)
    U.interface_text(_limit)
    _limit.item_selected.connect(_set_limit)
    if boxed: U.activate_preference_row(frame,_limit)
    var display := _rows(_group(L10n.text("Display")),U.LG) if boxed else U.col(_body,U.LG)
    options._switch(display,"fps",L10n.text("Show frame rate"),L10n.text("Display a counter on the island."))
    options._switch(display,"vsync",L10n.text("VSync"),L10n.text("Sync frames with the display to prevent tearing."))
    var bindings = app.monitors.workspace.keys.bindings if app.feeds.nested else null
    options._switch(display,"fullscreen",L10n.text("Full screen"),L10n.text("Shortcut  %s") % (bindings.hint("fullscreen") if bindings else "F11"))
    if app.battery_saver.supported():
        options._switch(display,"battery_saver",L10n.text("Battery saver"),L10n.text("Limit island FPS while running on battery power."))
    var effects := _group(L10n.text("Effects"))
    if boxed: effects = _rows(effects)
    var blur_hint := (L10n.text("Soften distant scenery at Ultra quality on this GPU.") if app.stage.light.integrated_scene()
        else L10n.text("Soften distant scenery at High or Ultra quality."))
    if app.stage.light.distance_blur_requires_fullscreen:
        blur_hint = L10n.text("On NVK Wayland, Distance blur is available in Full screen at High or Ultra quality.")
    options._switch(effects,"focus",L10n.text("Distance blur"),blur_hint)
    options._switch(effects,"cinematic",L10n.text("Cinematic effects"),L10n.text("Extra lighting and lens effects require Ultra and Forward+."))
    if boxed: _graphics_readings(_body)


func _graphics_readings(parent: Control) -> void:
    var readings := U.row(parent)
    _stats = _text(readings,"",U.SMALL,U.SOFT)
    _stats.name = "FrameTime"
    U.interface_text(_stats)
    U.wrap(_stats)


func _set_limit(index: int) -> void:
    if _limit.disabled: return
    app.db.settings.frame_limit = _limit.get_item_id(index)
    app.configure_battery_saver()
    app.db.remember()


func _set_scale(value: float) -> void:
    if not _scale.editable: return
    app.db.settings.render_percent = roundi(value)
    _percent.text = "%d%%" % roundi(value)
    app.stage.apply_graphics()
    options.save_soon()


func _process(delta: float) -> void:
    _timer -= delta
    if _timer <= 0.:
        _timer = .5
        _read_stats()


func _read_stats() -> void:
    if _current == "graphics":
        if get_viewport().disable_3d:
            _stats.text = L10n.text("3D rendering paused in Work Focus")
            return
        var fps: int = app.world_rendering.frames_per_second(false)
        var size := Vector2(get_window().size) * get_viewport().scaling_3d_scale
        _stats.text = L10n.text("%d FPS     %.1f ms/frame     %d × %d px") % [fps,1000./maxi(1,fps),roundi(size.x),roundi(size.y)]
    elif _current == "system":
        _read_resources()


func _read_resources() -> void:
    var memory := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.
    var video := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.
    var readings := PackedStringArray()
    if memory > 0.: readings.append(L10n.text("Engine memory %d MiB") % roundi(memory))
    if video > 0.: readings.append(L10n.text("Video memory %d MiB") % roundi(video))
    _stats.text = " · ".join(readings) if not readings.is_empty() else L10n.text("Memory readings unavailable")

    var sample: Dictionary = app.plugins.host_system_metrics(get_instance_id())
    var total: Variant = sample.get("disk_total_bytes")
    var free: Variant = sample.get("disk_available_bytes")
    _drive_usage.visible = total != null and free != null and total > 0 and free >= 0 and free <= total
    if _drive_usage.visible:
        _drive_space.text = L10n.text("%s free of %s") % [String.humanize_size(int(free)),String.humanize_size(int(total))]
        _drive_usage.value = 100. * (1. - float(free)/float(total))
    elif sample.get("serial",0) == 0 and not sample.is_empty():
        _drive_space.text = L10n.text("Measuring…")
    else:
        if _drive_fallback.is_empty():
            var save_folder := DirAccess.open(app.db.root)
            var space := save_folder.get_space_left() if save_folder else 0
            _drive_fallback = "%s free" % String.humanize_size(space) if space > 0 else "Drive space unavailable"
        _drive_space.text = _drive_fallback


func _audio() -> void:
    var volumes := MenuLayout.section(_body,L10n.text("Volume"))
    MenuLayout.hint(volumes,L10n.text("Release a slider to hear a sample. Speaker buttons mute each channel."))
    var levels := U.col(volumes,U.SM)
    for key: String in MAIN_CHANNELS:
        options._level(levels,key,L10n.text(MAIN_CHANNELS[key]),true)
    MenuLayout.hint(volumes,L10n.text("Footstep volume follows the Sound effects level."))
    options.footstep_samples(MenuLayout.flow(volumes,U.GAP))
    if not _book.uses_preferences_layout(): _rule()
    var directional := _rows(_body) if _book.uses_preferences_layout() else _body
    options._switch(directional, "directional", L10n.text("Directional sound"),
        L10n.text("Hear nearby sounds from their position on the island."))
    _reset = U.secondary(_body,L10n.text("Reset volume levels"),options.reset_volumes,"reload",U.TOOL)
    _reset.name = "ResetVolumes"
    _reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _open_hud_editor() -> void:
    var action := get_viewport().gui_get_focus_owner()
    var keyboard := action != null and action.name == &"EditHud" and action.has_focus(true)
    app.open("hud_shortcuts")
    if keyboard and app.mode == "hud_shortcuts":
        options.shortcut_editor.focus_corner()


func _desktop() -> void:
    var tools := _group(L10n.text("Desktop"))
    if _book.uses_preferences_layout(): tools = _rows(tools)
    if app.feeds.nested:
        _link(tools,"OpenWindowSettings",L10n.text("Window layout"),L10n.text("Set how new windows and the dock share space."),"tiled",app.open.bind("window_settings"))
        _link(tools,"OpenDockSettings",L10n.text("Customize dock"),L10n.text("Choose the size, width and controls on the dock."),"sliders",app.open.bind("dock_settings"))
        if app.pages.has("app_shortcuts"):
            _link(tools,"OpenAppShortcuts",L10n.text("App shortcuts"),L10n.text("Manage shortcuts for Linux programs without a menu entry."),"plus",app.open.bind("app_shortcuts"))
    else:
        _link(tools,"OpenWindowSettings",L10n.text("Window layout"),L10n.text("Set the layout and appearance for hosted desktop windows."),"tiled",
            app.open.bind("stock_settings",{"sections":["desktop.layout","desktop.windows"],"title":"Window layout"}))
        _link(tools,"OpenDockSettings",L10n.text("Customize dock"),L10n.text("Set the defaults for the hosted desktop dock."),"sliders",
            app.open.bind("stock_settings",{"sections":["desktop.dock"],"title":"Customize dock"}))
    if OS.get_name() == "Linux":
        var sharing := MenuLayout.section(_body,L10n.text(SHARING_POSITION.label))
        options._choices(sharing,"sharing_position",SHARING_POSITION.choices,options.sharing_index(),options._pick_sharing_position)
        MenuLayout.hint(sharing,L10n.text(SHARING_POSITION.hint))


func _hud() -> void:
    var tools := _rows(_group(L10n.text("Island"))) if _book.uses_preferences_layout() else U.col(_body,U.SM)
    _link(tools,"EditHud",L10n.text("Edit HUD"),L10n.text("Arrange shortcuts and widgets on the island."),"grid",_open_hud_editor)
    _link(tools,"OpenHudAnimation",L10n.text("HUD animation"),L10n.text("Preview transitions for the HUD, dock and windows."),"play",app.open.bind("hud_animation"))
    var pockets := MenuLayout.section(_body,L10n.text(POCKETS_POSITION.label))
    options._choices(pockets,"pockets_position",POCKETS_POSITION.choices,options.pockets_index(),options._pick_pockets_position)
    MenuLayout.hint(pockets,L10n.text(POCKETS_POSITION.hint))


func _controls() -> void:
    var links := U.col(_body,U.SM)
    if app.feeds.nested:
        var chord: String = app.monitors.workspace.keys.prefix_hint("keys","K","/")
        var detail := L10n.text("Shortcut  %s") % chord if chord else L10n.text("Browse and edit bindings for the desktop.")
        MenuLayout.link(links,"EditKeybindings",L10n.text("Keyboard shortcuts"),detail,"keyboard",options._edit_keys,true)
    else:
        MenuLayout.link(links,"EditKeybindings",L10n.text("Keyboard shortcuts"),L10n.text("Browse and edit bindings for the desktop."),"keyboard",
            app.open.bind("stock_settings",{"sections":["input.shortcuts"],"title":"Keyboard shortcuts"}))
    MenuLayout.link(links,"ControlsGuide",L10n.text("Island controls"),L10n.text("Movement, camera and interaction shortcuts."),"help",app.open.bind("help"))
    MenuLayout.link(links,"ReplayTutorial",L10n.text("Replay tutorial"),L10n.text("Practice walking, building and using apps on this island."),"reload",app.ui.replay_tutorial)
    var pointer := MenuLayout.section(_body,L10n.text(MOUSE_POINTER.label))
    options._choices(pointer,"cursor",MOUSE_POINTER.choices,int(options.glove.enabled))


func _connectivity() -> void:
    var links := _rows(_body)
    _link(links,"OpenConnections",L10n.text("Wi-Fi"),L10n.text("Find networks and manage connections."),"wifi",app.open.bind("connections",{"radio":"wifi"}))
    _link(links,"OpenBluetooth",L10n.text("Bluetooth"),L10n.text("Pair and manage nearby devices."),"bluetooth",app.open.bind("connections",{"radio":"bluetooth"}))
    if app.pages.has("tailscale"):
        MenuLayout.link(links,"OpenTailscale",L10n.text("Tailscale"),L10n.text("View connected devices on your network."),"link",app.open.bind("tailscale"))


func _integrations() -> void:
    var links := _rows(_body)
    _link(links,"OpenPlugins",L10n.text("Plugins"),L10n.text("Browse, install and manage plugins."),"group",app.open.bind("plugins"))
    if app.pages.has("devices"):
        MenuLayout.link(links,"OpenDevices",L10n.text("Devices"),L10n.text("Connect devices to objects on the island."),"desktop",app.open.bind("devices"))


func _agents() -> void:
    var access := U.col(_body,U.SM)
    if app.pages.has("agent_access"):
        MenuLayout.link(access,"AgentAccess",L10n.text("Agent access"),L10n.text("Manage permissions for connected agents."),"agent",app.open.bind("agent_access"))
    _characters = AgentCharacters.new()
    _body.add_child(_characters)
    var target: Dictionary = app.args.get("agent_target",{})
    app.args.erase("agent_target")
    _characters.editing_changed.connect(func(editing: bool):
        _search.set_enabled(not editing)
        access.visible = not editing and access.get_child_count() > 0
        _book.local_parent(L10n.text(CATEGORIES.agents[0]) if editing else "",cancel_agent_rule if editing else Callable())
        _book.select("agents","Character rule" if editing else "")
        _scroll.scroll_vertical = 0)
    _characters.setup(app,target)


func cancel_agent_rule() -> bool:
    return _current == "agents" and is_instance_valid(_characters) and _characters.cancel_edit()


func _system() -> void:
    _language()
    var tools := _rows(_body)
    if Platform.computer_settings():
        _link(tools,"OpenSystem",L10n.text("Computer settings"),L10n.text("System sound, power, date and accounts."),"sliders",app.open.bind("system_panel"))
    _link(tools,"Backups",L10n.text("Settings backups"),L10n.text("Back up or restore preferences and Stock settings."),"history",app.open.bind("backup"))
    _link(tools,"OpenStockSettings",L10n.text("Stock settings"),L10n.text("Edit configuration values, colors and shortcuts."),"sliders",app.open.bind("stock_settings"))
    _game_updates()
    _resources()
    _session = _book.footer()
    _book.show_footer(true)
    var warning := L10n.text("Quitting this trial deletes your island and its saves.") if Platform.portable_trial() else \
        L10n.text("Open apps may disconnect.")
    MenuLayout.hint(_session,warning)
    U.danger(_session,L10n.text("Quit game…"),options._ask_quit,"power").name = "QuitGame"


func _language() -> void:
    var label := L10n.text(INTERFACE_LANGUAGE.label)
    var section := MenuLayout.section(_body,label)
    var picker := U.dropdown(section, label)
    picker.name = "InterfaceLanguage"
    picker.fit_to_longest_item = true
    picker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    for choice: String in INTERFACE_LANGUAGE.choices:
        picker.add_item(L10n.text("Auto") if picker.item_count == 0 else choice)
    var saved := L10n.MODES.find(L10n.preference(app.db.settings))
    picker.select(saved)
    picker.item_selected.connect(func(index: int):
        picker.select(saved)
        if index != saved:
            app.open("confirm_quit", {"language_choice": L10n.MODES[index]}))
    picker.disabled = GameConfig.prefers_file(L10n.SECTION, L10n.KEY)
    var explanation := MenuLayout.hint(section, L10n.text(INTERFACE_LANGUAGE.hint))
    explanation.name = "InterfaceLanguageHint"
    if picker.disabled:
        MenuLayout.hint(section, L10n.text("Language is managed in the game configuration."))


func _resources() -> void:
    var card := U.sheet(_body,U.WHITE,U.R_CARD,U.LG,U.LG)
    card.name = "SystemResources"
    card.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var usage := U.col(card,U.MD)
    U.txt(usage,L10n.text("Resources"),U.LEAD,U.HEADING_INK,U.HEAVY)
    var drive := U.col(usage,U.XS)
    U.wrap(_text(drive,L10n.text("Island save drive")))
    _drive_fallback = ""
    _drive_space = MenuLayout.hint(drive,"")
    _drive_space.name = "SaveDriveSpace"
    U.interface_text(_drive_space)
    _drive_usage = U.progress_bar(usage,U.SM)
    _drive_usage.name = "SaveDriveUsage"
    _drive_usage.accessibility_name = L10n.text("Island save drive used")
    _drive_usage.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _stats = MenuLayout.hint(usage,"")
    _stats.name = "ResourceMemory"
    U.interface_text(_stats)


func _game_updates() -> void:
    var update = options.player_update
    var section := MenuLayout.section(_body,L10n.text("Game updates"))
    var version := MenuLayout.hint(section,L10n.text("Version  ") + update.version())
    version.name = "GameVersion"
    U.interface_text(version)
    if not update.supported():
        MenuLayout.hint(section,L10n.text("In-game updates are available in the Linux player launcher."))
        return
    _update_status = MenuLayout.hint(section,"")
    _update_status.name = "GameUpdateStatus"
    var controls := U.col(section,U.SM)
    _update_check = _update_button(controls,"CheckGameUpdate",L10n.text("Check for updates"),update.check,"reload")
    var sources := MenuLayout.flow(controls)
    _update_client = _update_button(sources,"BuildGameUpdate",L10n.text("Build on this device"),update.prepare.bind("client"),"build")
    _update_github = _update_button(sources,"DownloadGameUpdate",L10n.text("Download GitHub build"),update.prepare.bind("github"),"download")
    _update_restart = _update_button(controls,"RestartForUpdate",L10n.text("Restart to update…"),_restart_for_update,"reload",true)
    _refresh_update()


func _update_button(parent: Control, id: String, words: String, action: Callable, icon: String, primary := false) -> Button:
    var button := U.primary(parent,words,action,icon,U.TOOL) if primary else U.secondary(parent,words,action,icon,U.TOOL)
    button.name = id
    button.set_meta(&"agent_private",true)
    button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    return button


func _refresh_update() -> void:
    if _current != "system" or not is_instance_valid(_update_status): return
    var update = options.player_update
    var busy: bool = update.working()
    var ready: bool = update.state == "ready"
    var available: bool = not update.target.is_empty() and not busy and not ready and update.state != "current"
    _update_check.visible = not ready
    _update_check.disabled = busy
    _update_client.visible = available
    _update_github.visible = available
    _update_client.get_parent().visible = available
    _update_restart.visible = ready
    _update_restart.disabled = busy
    match update.state:
        "checking": _update_status.text = L10n.text("Checking GitHub main…")
        "current": _update_status.text = L10n.text("You’re running the latest commit on GitHub main.")
        "available": _update_status.text = L10n.text("%s is available from GitHub main.") % update.version(update.target)
        "downloading": _update_status.text = L10n.text("Downloading and verifying the update ZIP…")
        "building": _update_status.text = L10n.text("Building Nooken on this device…")
        "validating": _update_status.text = L10n.text("Testing the new build with a temporary island…")
        "ready": _update_status.text = L10n.text("%s is ready. Restart to update the game and its agent tools.") % update.version(update.target)
        "error": _update_status.text = update.problem
        _: _update_status.text = L10n.text("Check GitHub main for a newer development build.")


func _restart_for_update() -> void:
    if options.player_update.state == "ready" and not options.player_update.working():
        app.open("confirm_quit",{"update_restart":true})


func refresh() -> void:
    var locked := false
    for bank: Array in options._banks.values(): locked = locked or bank[0].disabled
    for key: String in options._switches: locked = locked or options.switch_managed(key)
    if _current == "graphics":
        if is_instance_valid(_quality):
            _quality.select(app.db.graphics_quality())
            _quality.disabled = options._managed(options.DISPLAY,"quality")
            locked = locked or _quality.disabled
        var quality: int = app.db.graphics_quality()
        _detail.text = (L10n.text("Per-pixel lighting and soft shadows with a smaller 3D render budget.")
            if app.stage.light.integrated_high(quality) else L10n.text(options.DETAIL[quality]))
        _scale.editable = not options._managed(options.DISPLAY,"render_percent")
        options.explain_lock(_scale,not _scale.editable)
        _scale.set_value_no_signal(app.stage.render_percent())
        _percent.text = "%d%%" % roundi(_scale.value)
        _limit.disabled = options._managed(options.DISPLAY,"frame_limit")
        options.explain_lock(_limit,_limit.disabled)
        var cap: int = app.db.frame_limit()
        if not _limit.item_count or _limit.get_selected_id() != cap:
            _limit.clear()
            var values := LIMITS.duplicate()
            if not values.has(cap):
                values.append(cap)
                values.sort()
            for value: int in values: _limit.add_item(L10n.text("%d FPS") % value if value else L10n.text("Automatic"),value)
            _limit.select(values.find(cap))
        locked = locked or not _scale.editable or _limit.disabled
    elif _current == "audio":
        _reset.disabled = true
        for channel: Array in options._levels.values():
            if channel[0].editable: _reset.disabled = false
            else: locked = true
        options.explain_lock(_reset,_reset.disabled)
    _managed.visible = locked
    _read_stats()
