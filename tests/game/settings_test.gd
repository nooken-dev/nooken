extends "res://qa/ui_test.gd"
## Navigate the real category controls and verify live preferences against an
## isolated save. The quit check always cancels, including on a dedicated host.
const View := preload("res://ui/settings/settings_view.gd")
const U := preload("res://ui/paint.gd")
const Rules := preload("res://world/character_rules.gd")
const Effects := preload("res://world/graphics_effects.gd")
const SampleHost := preload("res://qa/ui_pixel_host.gd")
const SHADOW_SETTINGS := {"soft_shadows": 67, "shadow_distance": 51}
var _patch: String


func _control(id: String) -> Control:
    return game.ui.overlay.find_child(id,true,false)


func _reveal(c: Control) -> void:
    var parent := c.get_parent()
    var target := c
    while parent:
        if parent is ScrollContainer:
            parent.ensure_control_visible(target)
            target = parent
        parent = parent.get_parent()
    await process_frame


func _press(id: String) -> void:
    var c := _control(id)
    if not c:
        check(false,"Missing " + id)
        return
    await _reveal(c)
    await click(c)
    await process_frame
    await process_frame


func _page(key: String) -> void:
    await _press("Settings" + key.capitalize())
    check(game.mode == "settings" and game.args.category == key,"Select " + key + " from the sidebar")


func _shot(tag: String) -> void:
    if DisplayServer.get_name() != "headless": await capture("preferences-" + tag)


func _layout(tag: String) -> void:
    var page := _control("OptionsPage")
    var rect := Rect2(Vector2.ZERO,game.ui.overlay.size).grow(1.)
    check(rect.encloses(page.get_global_rect()),"Window fits " + tag)
    var scroll := _control("SettingsScroll") as ScrollContainer
    var clipped := []
    for c: Control in scroll.find_children("*","Control",true,false):
        if not c.is_visible_in_tree() or not (c is Button or c is Label or c is HSlider): continue
        var bounds := c.get_global_rect()
        var viewport := scroll.get_global_rect().grow(1.)
        if bounds.position.x < viewport.position.x or bounds.end.x > viewport.end.x:
            clipped.append(c.name)
    check(clipped.is_empty(),"No horizontal overflow in %s %s" % [tag,clipped])


func _centered_pair(id: String) -> void:
    var button := _control(id)
    var art := button.find_child("ChoiceArt",true,false) as TextureRect
    var caption := button.find_child("ChoiceLabel",true,false) as Label
    var pair := art.get_global_rect().merge(caption.get_global_rect())
    var face := button.get_global_rect()
    check(art.texture != null and face.grow(1.).encloses(pair) and absf(face.get_center().x-pair.get_center().x) <= 1.,
        "Center icon and label together on " + id)


func _display_pointer(point: Vector2, button_pressed: Variant = null) -> void:
    var event: InputEventMouse
    if button_pressed == null:
        event = InputEventMouseMotion.new()
        event.button_mask = MOUSE_BUTTON_MASK_LEFT
    else:
        event = InputEventMouseButton.new()
        event.button_index = MOUSE_BUTTON_LEFT
        event.pressed = button_pressed
        if button_pressed: event.button_mask = MOUSE_BUTTON_MASK_LEFT
    event.position = point
    event.global_position = point
    root.push_input(event, true)
    await process_frame


func _display_arrangement() -> void:
    var map := _control("DisplayArrangement")
    check(is_instance_valid(map) and map.is_visible_in_tree(), "Two connected monitors show the arrangement")
    if not is_instance_valid(map) or not map.is_visible_in_tree(): return
    await _reveal(map)
    await RenderingServer.frame_post_draw
    var panel = map.get_parent().get_parent()
    var origin := map.get_global_position()
    var left: Rect2 = panel._tiles["eDP-1"]
    var right: Rect2 = panel._tiles["DP-1"]
    var start := origin + left.get_center()
    var destination := Vector2(origin.x + right.end.x + left.size.x * .5, start.y)
    check(_control("OpenDisplayApps").disabled, "The game display keeps its app surface")
    await hit(origin + right.get_center())
    check(not _control("OpenDisplayApps").disabled, "Select the other display as the app launcher destination")
    await _press("OpenDisplayApps")
    check(_control("DisplayStatus").text == "Select another connected display to open its Launcher.",
        "Explain why a display without a game canvas cannot open the Launcher")
    await _reveal(map)
    origin = map.get_global_position()
    start = origin + left.get_center()
    destination = Vector2(origin.x + right.end.x + left.size.x * .5, start.y)
    await _display_pointer(start, true)
    await _display_pointer(destination)
    check(panel._dragging == "eDP-1" and panel._drag_offset.x > 0 and _control("ApplyDisplayPositions").disabled,
        "The grabbed display follows the pointer while the saved layout stays put")
    await keyboard(KEY_ESCAPE)
    await _display_pointer(destination, false)
    check(game.mode == "displays" and _control("ApplyDisplayPositions").disabled,
        "Escape cancels the drag without leaving Displays or changing the draft")
    await _display_pointer(start, true)
    await _display_pointer(destination)
    await _display_pointer(destination, false)
    check(_control("DisplayPositionX").text == "4480" and _control("DisplayPositionY").text == "0" and
        not _control("ApplyDisplayPositions").disabled, "Dropping beyond the right edge snaps the display alongside it")
    var current: Dictionary = await game.displays.read()
    check(current.outputs[1].rect.x == 0, "Dragging does not send live output commands")
    await _reveal(_control("PlaceDisplayUp"))
    _control("PlaceDisplayUp").grab_focus()
    await keyboard(KEY_ENTER)
    check(_control("DisplayPositionX").text == "1920" and _control("DisplayPositionY").text == "-1080",
        "The placement buttons can arrange a monitor using the keyboard")
    await _press("ApplyDisplayPositions")
    current = await game.displays.read()
    check(current.outputs[1].rect.x == 1920 and current.outputs[1].rect.y == -1080 and
        _control("ApplyDisplayPositions").disabled, "Apply saves the snapped coordinates")
    var background := _control("CompanionBackground") as OptionButton
    background.select(2)
    background.item_selected.emit(2)
    await process_frame
    await process_frame
    var hex := _control("CompanionColor") as LineEdit
    hex.text = "#123031"
    await _press("ApplyCompanionColor")
    current = await game.displays.read()
    check(current.get("backgrounds", {}).get("eDP-1") == {"mode": "solid", "color": "#123031"},
        "Apply the solid background to the selected display")
    var picker := _control("ConnectedDisplay") as OptionButton
    picker.select(0)
    picker.item_selected.emit(0)
    check(background.selected == 1 and not hex.is_visible_in_tree(), "The other display keeps its default live camera")


func exercise() -> void:
    var profile := profile_root().path_join("settings-%d" % Time.get_ticks_usec())
    _patch = profile.path_join("settings-qa.toml")
    OS.set_environment("NOOKEN_GAME_CONFIG",_patch)
    await boot(profile)
    # The private inbox can belong to another running game. Exercise the same
    # local settings panel without opening an inbox for the QA profile.
    if not game.modules.has("agent_access"):
        game.install("agent_access", "res://desktop/agent_access.gd")
    game.open("settings")
    await create_timer(.45).timeout
    _layout("Environment")
    for id in ["weather0","weather1","weather2"]: _centered_pair(id)
    check(not _control("IslandPreview") and not _control("PocketSettings") and not _control("QuitGame"),
        "Environment uses the live island without a second viewport copy")
    await _shot("environment")
    await _press("lighting1")
    await _press("weather1")
    check(db.settings.lighting == "Sunset" and db.settings.weather == "Rain","Preview sunlight and weather in place")
    await _shot("sunset")
    await _press("lighting0")
    await _press("weather0")
    _control("SettingsGraphics").grab_focus()
    await keyboard(KEY_TAB)
    check(game.mode == "settings" and _control("SettingsAudio").has_focus(),"Tab moves down the category list")
    if game.mode != "settings":
        await done()
        return
    await keyboard(KEY_ENTER)
    await process_frame
    check(game.args.category == "audio","Keyboard activation changes the category")
    if game.args.category != "audio": await _page("audio")
    await _shot("audio")
    _layout("Audio")
    var master := _control("master") as HSlider
    var footsteps := _control("footsteps") as HSlider
    check(footsteps and _control("Mute_footsteps") and not _control("OpenSoundDetail"),
        "Footsteps shares the Audio mixer and has an independent mute button")
    if not footsteps:
        await done()
        return
    for id in ["effects", "ambience", "footsteps"]:
        var slider := _control(id)
        check(slider.get_global_rect().position.x == master.get_global_rect().position.x and slider.size.x == master.size.x,
            "Align " + id + " with Master volume")
    for id in ["StepGrass", "StepBoards", "StepSnow"]:
        var sample := _control(id)
        check(sample and sample.is_visible_in_tree() and sample.accessibility_name.contains("footsteps"),
            "Preview a surface from the Audio mixer with a named action " + id)
    master.grab_focus()
    await keyboard(KEY_LEFT)
    check(master.value == 99,"Arrow keys change the focused volume slider")
    master.value = 65
    var ambience := _control("ambience") as HSlider
    var before: int = game.sound._cursor
    ambience.drag_ended.emit(true)
    check(game.sound._cursor != before,"Releasing the ambience slider plays a preview")
    await _press("Mute_effects")
    check(is_zero_approx(game.sound._effects) and is_equal_approx(AudioServer.get_bus_volume_linear(0),.65),
        "Mute only the chosen channel")
    await _press("Mute_effects")
    await _press("Mute_master")
    check(is_zero_approx(AudioServer.get_bus_volume_linear(0)) and is_equal_approx(game.sound._effects,.73),
        "Master mute preserves the effects level")
    await _press("Mute_master")
    check(is_equal_approx(AudioServer.get_bus_volume_linear(0),.65),"Unmute restores the previous level")
    footsteps.value = 45
    before = game.sound._cursor
    footsteps.drag_ended.emit(true)
    check(game.sound._cursor != before, "Releasing the Footsteps slider plays a step")
    await _press("Mute_footsteps")
    check(is_zero_approx(game.sound.footsteps) and is_equal_approx(game.sound._effects,.73),
        "Muting footsteps leaves the sound effects level intact")
    await _press("Mute_footsteps")
    check(footsteps.value == 45, "Unmuting footsteps restores its previous level")
    await _press("ResetVolumes")
    check(master.value == 100 and is_equal_approx(game.sound._effects,.73) and is_equal_approx(game.sound._ambience,.57)
        and footsteps.value == 100, "Reset restores all four configured levels")
    master.value = 81
    await _page("graphics")
    check(is_equal_approx(db.prefs("settings").master,.81),"Changing categories flushes the pending mix")
    await _shot("graphics")
    _layout("Graphics")
    var desktop_request: Callable = game.displays.request
    var display_sample := SampleHost.new()
    display_sample.sample_displays(game, 2)
    await _press("DisplaySettings")
    check(game.mode == "displays" and _control("ConnectedDisplay") != null, "Open Displays from Display & graphics")
    if DisplayServer.get_name() != "headless": await _display_arrangement()
    await keyboard(KEY_ESCAPE)
    game.displays.request = desktop_request
    check(game.mode == "settings" and game.args.category == "graphics", "Back from Displays restores Display & graphics")
    var cap := _control("FrameLimit") as OptionButton
    var original := Engine.max_fps
    cap.item_selected.emit(cap.get_item_index(30))
    check(Engine.max_fps == 30,"Limit the active island")
    cap.item_selected.emit(cap.get_item_index(0))
    check(Engine.max_fps == original,"Automatic restores the launch cap")
    var quality: int = db.graphics_quality()
    var preset: float = root.scaling_3d_scale
    var scale := _control("render_percent") as HSlider
    scale.value = 70
    check(is_equal_approx(root.scaling_3d_scale,preset*.7) and db.graphics_quality() == quality,
        "Scale only the 3D budget of the current preset")
    check(not _control("PreviewGraphics") and not _control("IslandPreview"),"Graphics uses the same live scene")
    await _press("quality0")
    check(_control("cinematic").disabled and _control("focus").disabled,"Unsupported effects are unavailable on Low")
    await _press("quality2")
    var fullscreen := root.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
    check(_control("focus").disabled == (game.stage.light.compatibility or game.stage.light.integrated_scene() or
        (game.stage.light.distance_blur_requires_fullscreen and not fullscreen)),
        "High explains when the GPU or window mode excludes distance blur")
    await _shot("graphics-high")
    var sync: bool = db.vsync_enabled()
    await _press("vsync")
    check(db.vsync_enabled() != sync,"VSync updates the platform-specific preference")
    await _press("fps")
    var limit := cap.get_item_index(60)
    cap.select(limit)
    cap.item_selected.emit(limit)
    await _visual_effects()
    await _page("desktop")
    await _shot("desktop")
    _layout("Desktop")
    check(not _control("EditHud") and not _control("pockets_position1"), "Desktop keeps island controls in Island HUD")
    if OS.get_name() == "Linux":
        check(_control("sharing_position0").accessibility_name == "Auto, selected","Sharing starts with Auto selected")
        await _press("sharing_position2")
        check(game.ui.sharing_position() == "bottom" and _control("sharing_position2").accessibility_name == "Bottom, selected",
            "Desktop saves the selected sharing banner edge")
    for id in ["OpenWindowSettings","OpenDockSettings"]:
        await _press(id)
        await create_timer(.3).timeout
        check(game.mode in ["window_settings","dock_settings","stock_settings"] and _control("SettingsDesktop").accessibility_name.contains("selected"),
            "Keep Desktop selected in " + id)
        if not game.feeds.nested:
            check(_control("StockSearch") != null and game.args.sections[0] in ["desktop.layout","desktop.dock"],
                "Edit the scoped desktop defaults on this host")
        await _press("MenuBack")
        await create_timer(.3).timeout
        check(game.mode == "settings" and game.args.category == "desktop","Return to Desktop from " + id)
    await _press("OpenDockSettings")
    await _press("CloseOptions")
    check(not game.mode and game.trail.is_empty(),"Close settings exits the dock editor and its Settings parent")
    game.open("settings",{"category":"desktop"},false)
    await create_timer(.3).timeout
    await _page("hud")
    await _shot("hud")
    _layout("Island HUD")
    check(_control("OpenHudAnimation") and not _control("OpenWindowSettings") and not _control("sharing_position0"),
        "Island HUD keeps the HUD editors together")
    await _press("pockets_position1")
    check(db.settings.get("pockets_position") == "top" and game.ui.quickbar.get_parent() == game.ui.play_top
        and _control("pockets_position1").accessibility_name == "Top, selected","Pockets position moves the numbered pockets live")
    await _press("pockets_position0")
    check(db.settings.get("pockets_position") == "auto" and game.ui.pockets_on_top() == (game.ui.quickbar.get_parent() == game.ui.play_top),
        "Auto returns the pockets to the edge opposite the dock")
    await _press("EditHud")
    check(game.mode == "hud_shortcuts","Open the HUD editor")
    await keyboard(KEY_ESCAPE)
    await create_timer(.35).timeout
    check(game.mode == "settings" and game.args.category == "hud" and _control("EditHud").has_focus(true),
        "Escape restores Edit HUD focus and retains Island HUD")
    await keyboard(KEY_ENTER)
    check(game.mode == "hud_shortcuts","Keyboard activation reopens Edit HUD")
    _control("SettingsAudio").grab_focus()
    await keyboard(KEY_ENTER)
    check(game.mode == "settings" and game.args.category == "audio" and _control("SettingsAudio").has_focus(true),
        "Opening Audio from Edit HUD keeps keyboard focus on the replacement sidebar")
    await keyboard(KEY_DOWN)
    check(_control("SettingsDesktop").has_focus(true),"Down immediately continues to the next category")
    for id in ["controls","connectivity","integrations","system"]:
        await _page(id)
        _layout(id)
        if id == "controls":
            _centered_pair("cursor0")
            _centered_pair("cursor1")
            await _press("ControlsGuide")
            var controls := _control("SettingsControls")
            check(game.mode == "help" and _control("GuidePage") and controls
                and controls.accessibility_name.contains("selected"),
                "Island controls uses the Settings Controls frame")
            await _press("MenuBack")
            check(game.mode == "settings" and game.args.category == "controls",
                "Back from the field guide restores Settings Controls")
        if id == "integrations":
            check(not _control("AgentAccess"), "Agent permissions are grouped with character rules")
            await _press("OpenDevices")
            var integrations := _control("SettingsIntegrations")
            var directory := _control("DeviceDirectory")
            check(game.mode == "devices" and directory and integrations
                and integrations.accessibility_name.contains("selected"),
                "Open the Devices directory with Integrations selected")
            var search := _control("DirectorySearch")
            var rows := directory.find_children("*", "Button", true, false) if directory else []
            check(search and not rows.is_empty(), "Devices has a search field and rows")
            if search and not rows.is_empty():
                var field := search.get_global_rect()
                for row: Button in rows:
                    var bounds := row.get_global_rect()
                    check(is_equal_approx(bounds.position.x, field.position.x) and is_equal_approx(bounds.size.x, field.size.x),
                        "Device rows align with the search field")
                    var outline := row.get_theme_stylebox("focus") as StyleBoxFlat
                    check(outline and outline.border_width_left > 0 and is_zero_approx(outline.expand_margin_left),
                        "Device selection keeps the focus outline inside the row")
            await _press("MenuBack")
            check(game.mode == "settings" and game.args.category == "integrations",
                "Back from Devices restores Settings Integrations")
        await _shot(id)
    await _press("QuitGame")
    check(game.mode == "confirm_quit" and not game.quittable,"Quit requires confirmation")
    await _press("CancelQuit")
    await create_timer(.35).timeout
    check(game.mode == "settings" and game.args.category == "system" and not game.quittable,"Cancel stays in System")
    await _page("appearance")
    check(not _control("QuitGame"), "Leaving System removes the session action")
    await _press("app_theme1")
    check(U.Palette.accent == "yellow" and _control("accent_color0").accessibility_name.contains("selected"),
        "Appearance starts with Yellow selected")
    var paper := _control("OptionsPage").get_theme_stylebox("panel") as StyleBoxFlat
    var yellow_paper := paper.bg_color
    var yellow_heading := _control("SettingsCategory").get_theme_color("font_color")
    await _press("accent_color%d" % U.Palette.ACCENTS.find("blue"))
    check(db.settings.get("accent_color") == "blue" and U.Palette.accent == "blue",
        "The Blue choice repaints the running game and updates the profile")
    var blue_heading := _control("SettingsCategory").get_theme_color("font_color")
    check(paper.bg_color != yellow_paper and paper.bg_color == U.background(U.PAPER)
        and blue_heading != yellow_heading and blue_heading == U.foreground(U.HEADING_INK),
        "Choosing Blue repaints the open menu and its heading immediately")
    await _page("environment")
    await _shot("light")
    await _character_rules()
    await _direct_links()
    await _managed_preferences()
    await _scrolling_sidebar()
    await _compact()
    var file := FileAccess.open(_patch, FileAccess.WRITE)
    file.store_string("[ui.sizing]\nfont_scale = 1.3\ncontrol_scale = 1.25\nicon_scale = 1.3\nspacing_scale = 1.25\n")
    file.close()
    for i in 120:
        if U.px(U.BODY) > 20: break
        await create_timer(.05).timeout
    check(U.px(U.BODY) > 20,"Live sizing reaches enlarged text")
    await _compact(true)
    DirAccess.remove_absolute(_patch)
    await _press("CloseOptions")
    check(not game.mode,"Single close returns to play")
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await process_frame
    await boot(profile)
    check(db.frame_limit() == 60 and game.stage.render_percent() == 70 and db.vsync_enabled() != sync,
        "The frame limit, 3D scale and VSync survive a fresh profile load")
    check(Effects.saved(db.settings) == SHADOW_SETTINGS
        and game.stage.light._effects.get("shadow_distance") == 51, "Reopen with the saved effect and detail active")
    check(is_equal_approx(AudioServer.get_bus_volume_linear(0),.81) and not U.Palette.dark,
        "The master level and appearance survive a fresh profile load")
    check(U.Palette.accent == "blue", "The accent survives a fresh profile load")
    if OS.get_name() == "Linux":
        check(game.ui.sharing_position() == "bottom","Sharing banner position survives a fresh profile load")
    var rules := Rules.active(db.settings)
    check(rules.size() == 1 and rules[0].model == "gpt-6.3-astra" and rules[0].characters == ["fox","owl","bramble"],
        "The saved character pool survives a fresh profile load")
    await done()


func _visual_effects() -> void:
    await _press("quality0")
    await _press("OpenVisualEffects")
    check(game.mode == "visual_effects" and not game.graphics_lab and _control("SettingsGraphics")
        and _control("SettingsGraphics").accessibility_name.contains("selected"),
        "Edit Visual effects without leaving Display & graphics")
    if game.mode != "visual_effects": return
    _layout("Visual effects")
    var bloom := _control("GraphicsSlider_emissive_bloom") as HSlider
    var status := _control("GraphicsLabStatus") as Label
    check(bloom.editable and bloom.value == 0 and _control("GraphicsReset").disabled and status.text == "Preset",
        "Low starts with bloom off and no overrides")
    await _press("GraphicsToggle_emissive_bloom")
    check(bloom.value > 0 and game.stage.light.env.glow_enabled, "Switch bloom on in Settings")
    await _press("GraphicsDetails_emissive_bloom")
    var threshold := _control("GraphicsSlider_bloom_threshold") as HSlider
    threshold.grab_focus()
    await keyboard(KEY_LEFT)
    check(threshold.value == 49 and game.stage.light._effects.get("bloom_threshold") == 49 and status.text == "Custom · 2",
        "Arrow keys tune the live effect in Settings")
    await _press("GraphicsToggle_emissive_bloom")
    check(not threshold.editable and not game.stage.light.env.glow_enabled
        and db.settings.graphics_effects.bloom_threshold == 49, "Keep the tuning while the effect is off")
    await _press("GraphicsToggle_emissive_bloom")
    await _press("GraphicsReset_bloom_threshold")
    check(threshold.editable and threshold.value == 50 and not db.settings.graphics_effects.has("bloom_threshold")
        and game.stage.light.env.glow_enabled, "Reset a single detail without switching off its parent")
    threshold.value = 36
    await _press("GraphicsReset_emissive_bloom")
    check(not db.settings.has(Effects.KEY) and not threshold.editable and not game.stage.light.env.glow_enabled
        and status.text == "Preset",
        "Reset the effect and its tuning together")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "visual_effects" and _control("GraphicsDetails_emissive_bloom").has_focus(),
        "Escape returns to the effect that opened the detail page")
    _control("GraphicsSlider_soft_shadows").value = 67
    await _press("GraphicsDetails_soft_shadows")
    _control("GraphicsSlider_shadow_distance").value = 51
    await _press("MenuBack")
    check(game.mode == "visual_effects" and _control("GraphicsDetails_soft_shadows") != null,
        "Back leaves the detail page before leaving its group")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and game.args.category == "graphics" and _control("OpenVisualEffects").has_focus(),
        "Escape restores focus to Visual effects")
    for frame in 90:
        if not db.settings_autosaving: break
        await process_frame
    check(Effects.saved(db.prefs("settings")) == SHADOW_SETTINGS, "Leaving Visual effects saves the current tuning")
    await _press("quality1")
    await _press("OpenVisualEffects")
    check(_control("GraphicsSlider_emissive_bloom").value > 0 and game.stage.light.env.glow_enabled
        and _control("GraphicsSlider_soft_shadows").value == 67 and game.stage.light._effects.get("shadow_distance") == 51,
        "Balanced updates inherited effects and preserves custom strength and tuning")
    await _depth_of_field()
    _windowed_depth_of_field()
    await _press("quality2")


func _depth_of_field() -> void:
    var groups := _control("GraphicsLabGroup") as OptionButton
    groups.grab_focus()
    await keyboard(KEY_ENTER)
    var camera := Effects.groups().find("Camera")
    for i in camera: await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    var blur := _control("GraphicsSlider_depth_of_field") as HSlider
    check(groups.selected == camera and blur != null, "Choose Camera with the keyboard")
    if not blur:
        await _press("MenuBack")
        return
    var reason := Effects.unavailable(game.stage,"depth_of_field")
    if reason:
        check(not blur.editable and blur.accessibility_description == reason and _control("GraphicsToggle_depth_of_field").disabled,
            "Explain why the current renderer cannot blur distant scenery")
        await _press("MenuBack")
        return
    blur.value = 61
    await _press("MenuBack")
    var focus := _control("focus") as Button
    check(focus.disabled and focus.text == "On" and focus.accessibility_description.contains("Visual effects")
        and game.stage.light.lens.dof_blur_far_enabled, "Manual Depth of field overrides Distance blur on Balanced")
    await _press("OpenVisualEffects")
    _control("GraphicsLabGroup").item_selected.emit(camera)
    await process_frame
    await _press("GraphicsReset_depth_of_field")
    await _press("MenuBack")
    check(_control("focus").text == "Off" and not game.stage.light.lens.dof_blur_far_enabled,
        "Reset restores the Balanced preset's distance blur policy")


func _windowed_depth_of_field() -> void:
    var light = game.stage.light
    if light.compatibility or root.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]: return
    # Simulate NVK's window restriction without moving the QA window or
    # requiring an NVK adapter. Ultra includes blur on integrated GPUs too.
    var requires_fullscreen: bool = light.distance_blur_requires_fullscreen
    var focus := _control("focus") as Button
    var saved: Dictionary = db.settings.graphics_effects
    db.settings.quality = 3
    light.distance_blur_requires_fullscreen = false
    game.apply_settings()
    var distance: float = light.lens.dof_blur_far_distance
    light.distance_blur_requires_fullscreen = true
    db.settings.graphics_effects = saved.merged({"focus_distance": 75})
    game.apply_settings()
    check(focus.disabled and focus.text == "Off" and not light.lens.dof_blur_far_enabled,
        "Windowed NVK pauses inherited distance blur")
    light.distance_blur_requires_fullscreen = false
    game.windows.fullscreen_settled.emit()
    game.stage._update_focus()
    check(not focus.disabled and focus.text == "On" and light.lens.dof_blur_far_enabled
        and light.lens.dof_blur_far_distance > distance * 1.5,
        "Returning to full screen resumes inherited blur with its saved focus distance")
    light.distance_blur_requires_fullscreen = true
    db.settings.graphics_effects.depth_of_field = 61
    game.apply_settings()
    check(focus.disabled and focus.text == "Off" and focus.accessibility_description.contains("full screen")
        and not light.lens.dof_blur_far_enabled, "Windowed NVK explains a paused manual Depth of field choice")
    light.distance_blur_requires_fullscreen = requires_fullscreen
    db.settings.graphics_effects = saved
    game.apply_settings()


func _character_rules() -> void:
    await _page("agents")
    await _agent_access()
    await _shot("agents")
    _control("AddCharacterRule").pressed.emit()
    _control("CancelCharacterRule").pressed.emit()
    await process_frame
    check(_control("AddCharacterRule").has_focus(),"Cancelling in the same frame focuses the restored rule list")
    await _press("AddCharacterRule")
    check(not _control("AgentAccess").is_visible_in_tree() and _control("MenuParent").text == "Agents",
        "The character editor has its own Back destination with no unrelated navigation rows")
    var model := _control("CharacterModel") as OptionButton
    model.select(model.item_count-1)
    model.item_selected.emit(model.selected)
    var field := _control("CharacterModelID") as LineEdit
    field.text = "gpt-6.3-astra"
    field.text_changed.emit(field.text)
    check(_control("SaveCharacterRule").disabled,"A character rule needs at least one character")
    await _press("Character_fox")
    await _press("Character_owl")
    await _press("Character_bramble")
    check(_control("Character_fox").accessibility_name == "Fox, selected"
        and _control("Character_owl").accessibility_name == "Owl, selected"
        and _control("Character_bramble").accessibility_name == "Bramble, selected","Select multiple named character tiles")
    await _press("PreviewCharacterPick")
    _layout("Character editor")
    await _shot("character-editor")
    await _press("SaveCharacterRule")
    var stored: Array = db.prefs("settings").get(Rules.KEY,[])
    check(stored.size() == 1 and stored[0].app == "t3" and stored[0].model == "gpt-6.3-astra",
        "Save the full model ID under the selected agent app")
    await _press("AddCharacterRule")
    model = _control("CharacterModel") as OptionButton
    model.select(2)
    model.item_selected.emit(2)
    await _press("Character_auk")
    await _press("SaveCharacterRule")
    check(_control("SaveCharacterRule") != null and Rules.active(db.settings).size() == 1,
        "A duplicate target leaves the saved rule intact")
    await keyboard(KEY_ESCAPE)
    await process_frame
    check(game.args.category == "agents" and not _control("SaveCharacterRule"),"Escape returns to the character rules")
    await _press("AddCharacterRule")
    model = _control("CharacterModel") as OptionButton
    model.select(1)
    model.item_selected.emit(1)
    await _press("Character_rabbit")
    await _press("SaveCharacterRule")
    check(Rules.active(db.settings).size() == 2,"Save an app-wide default beside the exact model rule")
    await _press("EditCharacterRule1")
    await _press("RemoveCharacterRule")
    check(Rules.active(db.settings).size() == 1 and _control("EditCharacterRule0") != null,
        "Remove a single character rule from the profile")


func _managed_preferences() -> void:
    var file := FileAccess.open(_patch, FileAccess.WRITE)
    file.store_string("[profile]\noverride_saved_preferences = true\n[preferences.sound]\nmaster = 0.3\nfootsteps = 0.4\n"
        + "[preferences.display]\nframe_limit = 45\nrender_percent = 80\naccent_color = \"yellow\"\nreduced_motion = true\n"
        + "[preferences.graphics_effects]\nsoft_shadows = 80\nshadow_distance = 35\n"
        + "[preferences.hud]\nsharing_position = \"top\"\n[preferences.agents]\nagent_characters = [{ app = \"opencode\", characters = [\"rabbit\"] }]\n")
    file.close()
    for i in 120:
        if not _control("master").editable: break
        await create_timer(.05).timeout
    check(not _control("master").editable and _control("Mute_master").disabled and _control("master").value == 30,
        "A live profile override locks both volume actions")
    check(not _control("footsteps").editable and _control("Mute_footsteps").disabled
        and _control("footsteps").tooltip_text.contains("configuration"), "A managed footstep level explains its lock")
    await _press("ResetVolumes")
    check(_control("footsteps").value == 40 and _control("master").value == 30, "Reset leaves managed levels intact")
    await _page("graphics")
    check(_control("FrameLimit").disabled and Engine.max_fps == 45 and _control("render_percent").value == 80,
        "Managed graphics values update live")
    check(_control("FrameLimit").tooltip_text.contains("configuration") and
        _control("render_percent").accessibility_description.contains("configuration"),
        "Explain managed graphics values on their controls")
    await _managed_visual_effects()
    await _page("appearance")
    var blue := _control("accent_color%d" % U.Palette.ACCENTS.find("blue")) as Button
    check(U.Palette.accent == "yellow" and blue.disabled
        and blue.accessibility_description.contains("configuration"),
        "A managed accent repaints the game and explains its locked choices")
    if OS.get_name() == "Linux":
        await _page("desktop")
        var sharing := _control("sharing_position1") as Button
        check(sharing.disabled and sharing.accessibility_name == "Top, selected" and sharing.tooltip_text.contains("configuration"),
            "A managed sharing position updates live and explains the disabled choice")
    await _page("agents")
    var rules := Rules.active(db.settings)
    check(_control("AddCharacterRule").disabled and _control("EditCharacterRule0").disabled
        and rules.size() == 1 and rules[0].app == "opencode","Configuration can manage the character rules")
    DirAccess.remove_absolute(_patch)
    for i in 120:
        if not _control("AddCharacterRule").disabled: break
        await create_timer(.05).timeout
    check(Rules.active(db.settings)[0].app == "t3","Removing the override restores the saved character rules")
    await _page("graphics")
    check(_control("render_percent").value == 70 and is_equal_approx(AudioServer.get_bus_volume_linear(0),.81),
        "Removing the patch restores saved graphics and master volume")
    check(game.stage.light._effects.get("soft_shadows") == 67 and game.stage.light._effects.get("shadow_distance") == 51,
        "Removing the patch restores both personal effect choices")


func _managed_visual_effects() -> void:
    await _press("OpenVisualEffects")
    check(game.mode == "visual_effects", "Open Visual effects with managed graphics")
    if game.mode != "visual_effects": return
    var toggle := _control("GraphicsToggle_soft_shadows") as Button
    check(toggle.disabled and toggle.accessibility_description.contains("configuration")
        and _control("GraphicsSlider_soft_shadows").value == 80 and _control("GraphicsReset_soft_shadows").disabled,
        "Managed strength explains its lock and excludes the saved value from reset")
    await _press("GraphicsDetails_soft_shadows")
    var reach := _control("GraphicsSlider_shadow_distance") as HSlider
    check(not reach.editable and reach.value == 35 and reach.accessibility_description.contains("configuration")
        and _control("MenuBack").has_focus(), "Managed details stay readable and place focus on Back")
    await keyboard(KEY_ESCAPE)
    _control("GraphicsSlider_emissive_bloom").value = 72
    await _press("GraphicsReset")
    check(_control("GraphicsReset").disabled and Effects.saved(db.settings) == SHADOW_SETTINGS
        and game.stage.light._effects.get("shadow_distance") == 35, "Reset all clears only editable changes")
    var groups := _control("GraphicsLabGroup") as OptionButton
    groups.item_selected.emit(Effects.groups().find("Nature"))
    await process_frame
    for id in ["gpu_particles","vertex_wind"]:
        var slider := _control("GraphicsSlider_" + id) as HSlider
        check(not slider.editable and _control("GraphicsToggle_" + id).disabled
            and slider.accessibility_description.contains("Reduce motion"), "Explain why Reduce motion limits " + id)
    await _press("MenuBack")


func _agent_access() -> void:
    var access := _control("AgentAccess")
    check(access and access.is_visible_in_tree() and _control("AddCharacterRule"),
        "Agent permissions and character rules share one Settings category")
    if not access: return
    await _press("AgentAccess")
    await create_timer(.3).timeout
    var back := _control("MenuBack")
    var parent := _control("MenuParent") as Label
    var title := _control("MenuPageTitle") as Label
    check(game.mode == "agent_access" and back and parent and title and title.is_visible_in_tree()
        and title.text == "Agent access" and not _control("SettingsCategory").is_visible_in_tree()
        and back.is_visible_in_tree() and parent.text == "Agents"
        and back.get_global_rect().end.y <= title.get_global_rect().position.y,
        "Agent access has a plain title below the route back when the category index is visible")
    _layout("Agent access")
    await _shot("agent-access")
    await _press("MenuBack")
    await create_timer(.3).timeout
    check(game.mode == "settings" and game.args.category == "agents","Back returns to Agents")
    check(not _control("AgentAccess").has_focus(),"Pointer Back leaves the rebuilt link unfocused")

    await _press("AgentAccess")
    _control("CloseOptions").grab_focus()
    await keyboard(KEY_TAB,false,true)
    check(_control("MenuBack").has_focus(true),"Shift+Tab visibly focuses the submenu Back button")
    await keyboard(KEY_ENTER)
    check(game.mode == "settings" and _control("AgentAccess").has_focus(true),
        "Keyboard Back restores visible focus to the originating Settings link")

    await keyboard(KEY_ENTER)
    check(game.mode == "agent_access","Enter reopens the focused Settings link")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and _control("AgentAccess").has_focus(true),
        "Escape restores focus to the originating Settings link")

    await keyboard(KEY_ENTER)
    _control("SettingsAgents").grab_focus()
    await keyboard(KEY_UP)
    await keyboard(KEY_ENTER)
    await process_frame
    check(game.mode == "settings" and game.args.category == "integrations" and _control("SettingsIntegrations").has_focus(true),
        "A keyboard category change from Agent access keeps focus on the selected category")
    await _page("agents")


func _direct_links() -> void:
    for pair in [["agent_access","agents"], ["hud_animation","hud"], ["visual_effects","graphics"], ["sound_detail","audio"]]:
        var page: String = pair[0]
        var category: String = pair[1]
        game.open(page,{},false)
        await create_timer(.3).timeout
        var back := _control("MenuBack")
        var parent := _control("MenuParent") as Label
        check(game.mode == page and game.trail.is_empty() and back and parent and back.is_visible_in_tree()
            and parent.text == View.CATEGORIES[category][0], "A direct link to " + page + " shows its owning category")
        if page == "sound_detail":
            var scroll := _control("SettingsScroll")
            var sheet := _control("OptionsPage")
            for id in ["StepGrass","StepBoards","StepSnow","DoneSound"]:
                var action := _control(id)
                check(action and not scroll.is_ancestor_of(action) and sheet.get_global_rect().encloses(action.get_global_rect()),
                    id + " remains available from the direct Footsteps link")
            await _shot("sound-detail")
            var overlay: Control = game.ui.overlay
            var previous := overlay.size
            var audio := _control("SettingsAudio")
            var picker := _control("SettingsCategory")
            audio.grab_focus()
            overlay.size = Vector2(580,510)
            await process_frame
            check(picker.is_visible_in_tree() and picker.has_focus(true) and not audio.is_visible_in_tree(),
                "Narrowing a detail page keeps keyboard focus on its compact category picker")
            overlay.size = previous
            await process_frame
            check(audio.has_focus(true) and not picker.is_visible_in_tree() and _control("MenuPageTitle").is_visible_in_tree(),
                "Widening a detail page puts focus back on the selected category")
        await keyboard(KEY_ESCAPE)
        await create_timer(.3).timeout
        var target := "OpenVisualEffects" if page == "visual_effects" else "SettingsCategory"
        check(game.mode == "settings" and game.args.category == category and _control(target).has_focus(true),
            "Escape from " + page + " restores " + target + " in " + category)


func _scrolling_sidebar() -> void:
    # Keep the sidebar wide enough to show and short enough to scroll.
    game.ui.overlay.size = Vector2(1000,654)
    game.open("settings",{"category":"environment"},false)
    await create_timer(.3).timeout
    var first := _control("SettingsEnvironment")
    var last := _control("SettingsSystem")
    var sidebar := _control("MenuSidebar").find_children("*","ScrollContainer",true,false)[0] as ScrollContainer
    var bookmark := first.get_node_or_null("CurrentCategory") as Control
    var header := _control("MenuHeader")
    check(sidebar.get_parent() == _control("MenuSidebar") and not first.has_node("Selection")
        and bookmark and bookmark.is_visible_in_tree() and bookmark.mouse_filter == Control.MOUSE_FILTER_IGNORE,
        "The index is printed on the sheet and has a single non-interactive bookmark")
    check(is_equal_approx(first.get_global_rect().get_center().y,header.get_global_rect().get_center().y),
        "The first category and the page heading are aligned")
    var original_width := first.size.x
    check(first.is_visible_in_tree() and sidebar.get_v_scroll_bar().max_value > sidebar.size.y,
        "A short menu scrolls its category list independently")
    first.grab_focus()
    await keyboard(KEY_END)
    await keyboard(KEY_ENTER)
    await process_frame
    var margin := U.px(U.XS)
    check(game.args.category == "system" and last.has_focus(true) and
        sidebar.get_global_rect().encloses(last.get_global_rect().grow(margin)),
        "Opening System keeps the focused category and its outline visible when the footer first wraps")
    check(bookmark and not bookmark.visible and last.get_node("CurrentCategory").visible
        and last.size.x == original_width, "The bookmark moves to System without resizing the rows")
    await keyboard(KEY_HOME)
    await process_frame
    check(first.has_focus(true) and sidebar.get_global_rect().encloses(first.get_global_rect().grow(margin)),
        "Home reveals the first category and its focus outline")


func _compact(large := false) -> void:
    # Force the actual overlay narrow even on hosts with a minimum canvas.
    var overlay: Control = game.ui.overlay
    overlay.size = Vector2(580,510)
    await create_timer(.3).timeout
    var picker := _control("SettingsCategory") as OptionButton
    check(picker.visible and not _control("SettingsSystem").is_visible_in_tree(),"Use one category picker on narrow displays")
    var popup := picker.get_popup()
    var lists := popup.find_children("*","ScrollContainer",true,false)
    check(not lists.is_empty() and lists[0].vertical_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_NEVER,
        "Category popup can scroll without painting a scrollbar")
    for i in View.CATEGORIES.size():
        var key: String = View.CATEGORIES.keys()[i]
        picker.item_selected.emit(i)
        await create_timer(.12).timeout
        check(game.args.category == key,"Compact category " + key)
        _layout(("scaled " if large else "compact ") + key)
        if key == "environment": await _shot("scaled" if large else "compact")
        if large and key == "audio": await _shot("scaled-audio")
        if key == "system":
            var quit_button := _control("QuitGame")
            check(quit_button and not _control("SettingsScroll").is_ancestor_of(quit_button) and
                _control("OptionsPage").get_global_rect().encloses(quit_button.get_global_rect()),
                "System keeps Quit in the footer at compact width")
            if large: await _shot("scaled-system")
        if key == "agents":
            await _press("EditCharacterRule0")
            _layout("scaled character editor" if large else "compact character editor")
            if large: await _shot("scaled-character-editor")
            await _press("CancelCharacterRule")
    picker.item_selected.emit(View.CATEGORIES.keys().find("graphics"))
    await process_frame
    await _press("OpenVisualEffects")
    check(game.mode == "visual_effects", "Open Visual effects from the compact category picker")
    if game.mode == "visual_effects":
        _layout("scaled visual effects" if large else "compact visual effects")
        for id in ["GraphicsLivePreview","GraphicsReset"]:
            var action := _control(id)
            check(action and action.is_visible_in_tree() and not _control("SettingsScroll").is_ancestor_of(action)
                and _control("OptionsPage").get_global_rect().encloses(action.get_global_rect()),
                id + " stays in the compact footer")
        await _press("GraphicsDetails_emissive_bloom")
        _layout("scaled bloom tuning" if large else "compact bloom tuning")
        await keyboard(KEY_ESCAPE)
        await keyboard(KEY_ESCAPE)
        picker = _control("SettingsCategory") as OptionButton
    picker.item_selected.emit(View.CATEGORIES.keys().find("agents"))
    await process_frame
    await _press("AgentAccess")
    await create_timer(.3).timeout
    _layout("scaled agent permissions" if large else "compact agent permissions")
    check(_control("SettingsCategory").is_visible_in_tree() and not _control("MenuPageTitle").visible,
        "The compact submenu retains the category picker")
    _control("SettingsCategory").grab_focus()
    await keyboard(KEY_TAB,false,true)
    check(_control("MenuBack").has_focus(true),"Compact Back is directly before the picker")
    var panel := _control("TogglePanelAccess") as Button
    var before: bool = game.modules.agent_access.enabled
    panel.grab_focus()
    await keyboard(KEY_ENTER)
    check(panel.has_focus(true) and game.modules.agent_access.enabled != before,
        "Updating the session permission preserves keyboard focus")
    await keyboard(KEY_ENTER)
    check(game.modules.agent_access.enabled == before, "The same keyboard action restores the permission")
    var logs := _control("ToggleEngineLogs")
    logs.grab_focus()
    await process_frame
    await process_frame
    var scroll := _control("SettingsScroll")
    check(scroll.get_global_rect().grow(1.).encloses(logs.get_global_rect()),
        "A compact Agent access page can scroll to the last permission")
    if large: await _shot("scaled-agent-access")
    await keyboard(KEY_ESCAPE)
    await create_timer(.3).timeout
