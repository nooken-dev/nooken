extends PanelContainer
## The settings window owns navigation and layout. Preferences and side
## effects stay in Options so pages, shortcuts and agents use the same paths.
const U := preload("res://ui/paint.gd")
const PREVIEW := preload("res://shaders/settings_preview.gdshader")
const AgentCharacters := preload("res://options/agent_characters.gd")
const CATEGORIES := {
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
const MAIN_CHANNELS := {
    "master": "Master volume", "effects": "Sound effects",
    "ambience": "Ambience", "music": "Cove Radio"
}
const LIMITS := [0,30,60,90,120,144,165,240]

var options
var app
var _rail: VBoxContainer
var _navigation := {}
var _picker: OptionButton
var _heading: Label
var _scroll: ScrollContainer
var _body: VBoxContainer
var _current := ""
var _preview_copy: BackBufferCopy
var _preview_image: ColorRect
var _stats: Label
var _timer := 0.
var _scale: HSlider
var _percent: Label
var _limit: OptionButton
var _detail: Label
var _reset: Button
var _managed: Label
var _characters: AgentCharacters


func setup(controller, args: Dictionary) -> void:
    options = controller
    app = options.app
    var ui = app.ui
    ui.dim()
    var center := U.center(ui.overlay)
    U.fill(center,U.MD)
    name = "OptionsPage"
    add_theme_stylebox_override("panel", U.plate(U.PAPER,U.R_FRAME,U.MD,U.MD))
    center.add_child(self)
    ui.set_window_panel(center)
    var split := U.row(self, U.MD)
    _rail = U.col(split, U.MD)
    var title := U.col(U.pad(_rail,U.MD,U.LG), U.XXS)
    U.txt(title,"Settings",U.DISPLAY,U.INK,U.HEAVY)
    _text(title,"Saves automatically",U.SMALL,U.SOFT)
    var menu := U.col(U.scroll(_rail),U.XS)
    U.stretch(menu)
    for key: String in CATEGORIES:
        if key in ["desktop","connectivity"]: U.gap(menu,0,U.SM)
        var item: Array = CATEGORIES[key]
        var button := U.category(menu,item[0],item[1],select.bind(key))
        button.name = "Settings" + key.capitalize()
        _navigation[key] = button
    var page := U.col(U.stretch(U.sheet(split,U.WHITE,U.R_GROUP,U.XL,U.XL)),U.XL)
    var header := U.row(page)
    _heading = U.trim(U.txt(header,"",U.TITLE,U.INK,U.HEAVY))
    U.stretch(_heading)
    _picker = U.dropdown(header,"Settings category")
    _picker.name = "SettingsCategory"
    U.stretch(_picker)
    for key: String in CATEGORIES: _picker.add_item(CATEGORIES[key][0])
    _picker.item_selected.connect(func(i: int): select(CATEGORIES.keys()[i]))
    U.round_btn(header,"close","Close settings",app.close_all,U.TOOL,U.FOG,U.INK).name = "CloseOptions"
    _scroll = U.scroll(page)
    _scroll.name = "SettingsScroll"
    var bar := _scroll.get_v_scroll_bar()
    for state in ["grabber","grabber_highlight","grabber_pressed"]:
        bar.add_theme_stylebox_override(state,U.plate(&"settings.scroll_thumb" if state == "grabber" else U.TEAL,U.R_TRACK,U.XS,U.XS))
    _body = U.col(U.stretch(U.pad(_scroll,U.XS,U.XS)),U.XL)
    _managed = _text(page,"Some settings are managed in the game configuration.",U.SMALL,U.SOFT)
    U.wrap(_managed)
    ui.overlay.resized.connect(_fit)
    U.watch_palette(self,_fit)
    _fit()
    var category: String = args.get("category","environment")
    select(category if CATEGORIES.has(category) else "environment")


func _fit() -> void:
    # Use one category picker in place of the rail when the reading column
    # would get squeezed. Both panes can scroll on shorter displays.
    var viewport: Vector2 = app.ui.overlay.size - Vector2.ONE * U.px(U.MD) * 2
    var rail_width := U.px(U.PICKER) + U.px(U.MD)
    for item: Button in _navigation.values():
        rail_width = maxi(rail_width,ceili(item.get_combined_minimum_size().x))
    var preferred := Vector2(960,684) * U.scale_for("control")
    custom_minimum_size = preferred.min(viewport)
    _rail.custom_minimum_size.x = rail_width
    _rail.visible = custom_minimum_size.x >= rail_width + U.px(U.WIDE) * 3 + U.px(U.SECTION)
    _picker.visible = not _rail.visible
    _heading.visible = _rail.visible
    _size_preview()


func _size_preview() -> void:
    if not is_instance_valid(_preview_image): return
    var short := custom_minimum_size.y < U.px(U.TILE_XL)*3 + U.px(U.ROW_SM)
    U.min_height(_preview_image,U.TILE_MD if short else U.TILE_XL)


func select(key: String) -> void:
    if key == _current: return
    _current = key
    app.args.category = key
    _picker.select(CATEGORIES.keys().find(key))
    _heading.text = CATEGORIES[key][0]
    _scroll.accessibility_name = _heading.text
    for id: String in _navigation:
        U.set_category(_navigation[id],id == key)
    _release_preview()
    options.clear_preferences()
    U.clear(_body)
    _scroll.scroll_vertical = 0
    set_process(key in ["graphics", "system"])
    match key:
        "environment": _environment()
        "appearance": _appearance()
        "graphics": _graphics()
        "audio": _audio()
        "desktop": _desktop()
        "controls": _controls()
        "connectivity": _connectivity()
        "integrations": _integrations()
        "agents": _agents()
        "system": _system()
    refresh()


func _text(parent: Control, words: String, size_token := U.BODY, role := U.INK) -> Label:
    var label := U.txt(parent,words,size_token,role,U.TEXT)
    U.interface_text(label)
    return label


func _group(title: String) -> VBoxContainer:
    var section := U.col(_body,U.MD)
    U.txt(section,title,U.LEAD,U.INK,U.HEAVY)
    return section


func _hint(parent: Control, words: String) -> Label:
    return U.wrap(_text(parent,words,U.SMALL,U.SOFT))


func _rule() -> void:
    U.min_height(U.panel(_body,&"slider_track",U.R_TRACK),U.RULE)


func _link(parent: Control, id: String, title: String, hint: String, icon: String, action: Callable, external := false) -> void:
    # Layer the non-interactive contents over a single, full-width target.
    var row := U.sheet(parent,U.CLEAR,U.R_CONTROL,0,0)
    var button := U.button(row,"",action,U.PAPER,U.INK,"",U.ROW_SM)
    button.name = id
    button.size_flags_vertical = SIZE_FILL
    button.accessibility_name = title
    button.accessibility_description = hint
    var content := U.row(U.pad(row,U.LG,U.MD),U.MD)
    U.glyph(content,icon,U.ICON,U.INK)
    var labels := U.col(content,U.XXS)
    U.stretch(labels)
    U.wrap(_text(labels,title))
    if hint: _hint(labels,hint)
    U.glyph(content,"launch" if external else "right",U.ICON_MD,U.SOFT)


func _environment() -> void:
    if get_viewport().disable_3d:
        _hint(_body,"Leave Work Focus to see the island preview.")
    elif app.db.outdoors(app.db.area):
        _preview(_body)
    else:
        _hint(_body,"Step outside to see the sky and weather change.")
    var time := _group("Time of day")
    options._choices(time,"lighting",options.LIGHTS,options.LIGHTS.find(app.wall_clock_mode))
    _hint(time,"Local time follows this computer’s clock.")
    options._choices(_group("Weather"),"weather",options.WEATHER,options.WEATHER.find(options._weather()))
    _rule()
    options._switch(_body,"wildlife","Wildlife","Show birds, fish and butterflies around the island.")


func _release_preview() -> void:
    if is_instance_valid(_preview_copy):
        _preview_copy.queue_free()
        _preview_copy = null
    if is_instance_valid(_preview_image):
        _preview_image.queue_free()
        _preview_image = null


func _preview(parent: Control) -> void:
    _preview_copy = BackBufferCopy.new()
    _preview_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
    app.ui.overlay.add_child(_preview_copy)
    app.ui.overlay.move_child(_preview_copy,0)
    var picture := ColorRect.new()
    picture.name = "IslandPreview"
    picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var mat := ShaderMaterial.new()
    mat.shader = PREVIEW
    picture.material = mat
    _preview_image = picture
    parent.add_child(picture)
    _size_preview()
    var sync := func():
        mat.set_shader_parameter("extent",picture.size.max(Vector2.ONE))
        mat.set_shader_parameter("radius",float(U.px(U.R_CONTROL)))
    picture.resized.connect(sync)
    U.watch_palette(picture,sync)
    sync.call()


func _appearance() -> void:
    var theme_group := _group("Color theme")
    options._choices(theme_group,"app_theme",["Dark","Light","System"],options.theme_index())
    _hint(theme_group,"System follows the operating system’s light or dark appearance. Changes also apply to supported apps.")
    _rule()
    options._switch(_body,"reduced_motion","Reduce motion","Limit animated decorations, launch indicators and flashes.")


func _graphics() -> void:
    var readings := U.row(_body)
    _stats = _text(readings,"",U.SMALL,U.SOFT)
    _stats.name = "FrameTime"
    U.wrap(_stats)
    if not get_viewport().disable_3d:
        var compare := U.button(readings,"Preview",Callable(),U.FOG,U.INK,"eye",U.TOOL)
        compare.name = "PreviewGraphics"
        U.interface_text(compare)
        compare.pressed.connect(func():
            if is_instance_valid(_preview_image):
                _release_preview()
                compare.text = "Preview"
            else:
                _preview(_body)
                _body.move_child(_preview_image,1)
                compare.text = "Hide preview")
    var group := _group("Graphics quality")
    options._choices(group,"quality",["Low","Balanced","High","Ultra"],app.db.graphics_quality())
    _detail = _hint(group,"")
    var scale := U.col(_body,U.XS)
    var line := U.row(scale)
    U.wrap(_text(line,"3D render scale"))
    _percent = _text(line,"")
    _scale = options._slider(scale,"render_percent",Vector2(50,100),1.,app.stage.render_percent())
    _scale.accessibility_name = "3D render scale, percent of preset resolution"
    _scale.value_changed.connect(_set_scale)
    _hint(scale,"Lower values reduce GPU load. Apps and the HUD stay sharp.")
    var frame := U.row(_body)
    var rate := U.col(frame,U.XXS)
    U.stretch(rate)
    U.wrap(_text(rate,"Frame rate limit"))
    _hint(rate,"Choose 30 FPS to save power on the desktop.")
    _limit = U.dropdown(frame,"Island frame rate limit")
    _limit.name = "FrameLimit"
    U.min_width(_limit,U.WIDE)
    U.interface_text(_limit)
    _limit.item_selected.connect(_set_limit)
    var display := U.col(_body,U.LG)
    options._switch(display,"fps","Show frame rate","Display a counter on the island.")
    options._switch(display,"vsync","VSync","Sync frames with the display to prevent tearing.")
    var bindings = app.monitors.workspace.keys.bindings if app.feeds.nested else null
    options._switch(display,"fullscreen","Full screen","Shortcut  " + (bindings.hint("fullscreen") if bindings else "F11"))
    if app.battery_saver.supported():
        options._switch(display,"battery_saver","Battery saver","Limit island FPS while running on battery power.")
    var effects := _group("Effects")
    options._switch(effects,"focus","Distance blur","Soften distant scenery at High or Ultra quality.")
    options._switch(effects,"cinematic","Cinematic effects","Extra lighting and lens effects require Ultra and Forward+.")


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
            _stats.text = "3D rendering paused in Work Focus"
            return
        var fps := Engine.get_frames_per_second()
        var size := Vector2(get_window().size) * get_viewport().scaling_3d_scale
        _stats.text = "%d FPS     %.1f ms/frame     %d × %d px" % [fps,1000./maxi(1,fps),roundi(size.x),roundi(size.y)]
    elif _current == "system":
        var memory := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.
        var video := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.
        _stats.text = "Engine memory  %d MiB" % roundi(memory) if memory > 0. else ""
        if video > 0.: _stats.text += ("     " if _stats.text else "") + "Video memory  %d MiB" % roundi(video)
        _stats.visible = not _stats.text.is_empty()


func _audio() -> void:
    var volumes := _group("Volume")
    for key: String in MAIN_CHANNELS:
        options._level(volumes,key,MAIN_CHANNELS[key],true)
    _hint(volumes,"Release a slider to hear a sample. Speaker buttons mute each channel.")
    _reset = U.button(volumes,"Reset volume levels",options.reset_volumes,U.FOG,U.INK,"reload",U.TOOL)
    _reset.name = "ResetVolumes"
    _reset.size_flags_horizontal = SIZE_SHRINK_BEGIN
    U.interface_text(_reset)
    options._switch(_body,"directional","Directional sound","Hear nearby sounds from their position on the island.")
    var more := U.col(_body,U.SM)
    _link(more,"OpenSoundDetail","Footsteps & typing","Adjust footstep levels and try keyboard sounds.","keyboard",app.open.bind("sound_detail"))
    _link(more,"TuneRadio","Cove Radio","Choose a station or play a song.","note",app.open.bind("tuner"))


func _desktop() -> void:
    var tools := U.col(_body,U.SM)
    if app.feeds.nested:
        _link(tools,"OpenWindowSettings","Window layout","Set how new windows and the dock share space.","tiled",app.open.bind("window_settings"))
        _link(tools,"OpenDockSettings","Customize dock","Move the dock and arrange its shortcuts.","sliders",app.open.bind("dock_settings"))
    _link(tools,"EditHud","Edit HUD","Arrange shortcuts on the island.","grid",app.open.bind("hud_shortcuts"))
    _link(tools,"OpenHudAnimation","HUD animation","Preview transitions for the HUD, dock and windows.","play",app.open.bind("hud_animation"))


func _controls() -> void:
    var pointer := _group("Mouse pointer")
    options._choices(pointer,"cursor",["System","Glove"],int(options.glove.enabled))
    var links := U.col(_body,U.SM)
    if app.feeds.nested:
        _link(links,"EditKeybindings","Keyboard shortcuts",app.monitors.workspace.keys.prefix_hint("keys","K","/"),"keyboard",options._edit_keys,true)
    _link(links,"ControlsGuide","Island controls","Movement, camera and interaction shortcuts.","help",app.open.bind("help"))


func _connectivity() -> void:
    var links := U.col(_body,U.SM)
    _link(links,"OpenConnections","Wi-Fi","Find networks and manage connections.","wifi",app.open.bind("connections",{"radio":"wifi"}))
    _link(links,"OpenBluetooth","Bluetooth","Pair and manage nearby devices.","bluetooth",app.open.bind("connections",{"radio":"bluetooth"}))
    if app.pages.has("tailscale"):
        _link(links,"OpenTailscale","Tailscale","View connected devices on your network.","link",app.open.bind("tailscale"))


func _integrations() -> void:
    var links := U.col(_body,U.SM)
    _link(links,"OpenPlugins","Plugins","Manage installed plugins and their preferences.","group",app.open.bind("plugins"))
    if app.pages.has("devices"):
        _link(links,"OpenDevices","Devices","Connect devices to objects on the island.","desktop",app.open.bind("devices"))
    if app.pages.has("home_assistant"):
        _link(links,"OpenHomeAssistant","Home Assistant","Manage smart home devices.","home",app.open.bind("home_assistant"))
    if app.pages.has("agent_access"):
        _link(links,"AgentAccess","Agent access","Manage permissions for connected agents.","agent",app.open.bind("agent_access"))


func _agents() -> void:
    _characters = AgentCharacters.new()
    _body.add_child(_characters)
    var target: Dictionary = app.args.get("agent_target",{})
    app.args.erase("agent_target")
    _characters.setup(app,target)


func cancel_agent_rule() -> bool:
    return _current == "agents" and is_instance_valid(_characters) and _characters.cancel_edit()


func _system() -> void:
    var tools := U.col(_body,U.SM)
    if options.system.supported():
        _link(tools,"OpenSystem","Computer settings","System sound, power, date and accounts.","sliders",app.open.bind("system_panel"))
    _link(tools,"Backups","Island backups","Find tools for backup and recovery.","history",app.open.bind("backup"))
    var usage := _group("Resources")
    _stats = _hint(usage,"")
    var save_folder := DirAccess.open(app.db.root)
    if save_folder:
        var space := save_folder.get_space_left()
        if space > 0: _hint(usage,"%s free on the island save drive" % String.humanize_size(space))
    _rule()
    var session := _group("End session")
    _hint(session,"Quitting closes Puffin Bay and may disconnect open apps.")
    var leave := U.button(session,"Quit game…",options._ask_quit,U.FOG,options.DANGER,"power")
    leave.name = "QuitGame"
    leave.size_flags_horizontal = SIZE_SHRINK_BEGIN


func refresh() -> void:
    var locked := false
    for bank: Array in options._banks.values(): locked = locked or bank[0].disabled
    for key: String in options._switches: locked = locked or options.switch_managed(key)
    if _current == "graphics":
        _detail.text = options.DETAIL[app.db.graphics_quality()]
        _scale.editable = not options._managed(options.DISPLAY,"render_percent")
        _scale.set_value_no_signal(app.stage.render_percent())
        _percent.text = "%d%%" % roundi(_scale.value)
        _limit.disabled = options._managed(options.DISPLAY,"frame_limit")
        _limit.clear()
        var cap: int = app.db.frame_limit()
        var values := LIMITS.duplicate()
        if not values.has(cap):
            values.append(cap)
            values.sort()
        for value: int in values: _limit.add_item("%d FPS" % value if value else "Automatic",value)
        _limit.select(values.find(cap))
        locked = locked or not _scale.editable or _limit.disabled
    elif _current == "audio":
        _reset.disabled = true
        for channel: Array in options._levels.values():
            if channel[0].editable: _reset.disabled = false
            else: locked = true
    _managed.visible = locked
    _read_stats()
