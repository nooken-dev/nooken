extends "res://qa/ui_test.gd"
## Navigate the real category controls and verify live preferences against an
## isolated save. The quit check always cancels, including on a dedicated host.
const View := preload("res://ui/settings/settings_view.gd")
const U := preload("res://ui/paint.gd")
const Rules := preload("res://world/character_rules.gd")
const Addons := preload("res://qa/fixtures/sample_addons.gd")
var _patch: String


func _control(id: String) -> Control:
    return game.ui.overlay.find_child(id,true,false)


func _press(id: String) -> void:
    var c := _control(id)
    if not c:
        check(false,"Missing " + id)
        return
    var parent := c.get_parent()
    var target := c
    while parent:
        if parent is ScrollContainer:
            parent.ensure_control_visible(target)
            target = parent
        parent = parent.get_parent()
    await process_frame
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


func exercise() -> void:
    var profile := profile_root().path_join("settings-%d" % Time.get_ticks_usec())
    _patch = profile.path_join("settings-qa.toml")
    OS.set_environment("PUFFIN_GAME_CONFIG",_patch)
    await boot(profile)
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
    await _press("ResetVolumes")
    check(master.value == 100 and is_equal_approx(game.sound._effects,.73) and is_equal_approx(game.sound._ambience,.57),
        "Reset restores the configured mix")
    master.value = 81
    await _page("graphics")
    check(is_equal_approx(db.prefs("settings").master,.81),"Changing categories flushes the pending mix")
    await _shot("graphics")
    _layout("Graphics")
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
    await _shot("graphics-high")
    var sync: bool = db.vsync_enabled()
    await _press("vsync")
    check(db.vsync_enabled() != sync,"VSync updates the platform-specific preference")
    await _press("fps")
    var limit := cap.get_item_index(60)
    cap.select(limit)
    cap.item_selected.emit(limit)
    await _page("desktop")
    await _shot("desktop")
    _layout("Desktop & HUD")
    await _press("pockets_position1")
    check(db.settings.get("pockets_position") == "top" and game.ui.quickbar.get_parent() == game.ui.play_top
        and _control("pockets_position1").accessibility_name == "Top, selected","Pockets position moves the numbered pockets live")
    await _press("pockets_position0")
    check(db.settings.get("pockets_position") == "auto" and game.ui.pockets_on_top() == (game.ui.quickbar.get_parent() == game.ui.play_top),
        "Auto returns the pockets to the edge opposite the dock")
    if OS.get_name() == "Linux":
        check(_control("sharing_position0").accessibility_name == "Auto, selected","Sharing starts with Auto selected")
        await _press("sharing_position2")
        check(game.ui.sharing_position() == "bottom" and _control("sharing_position2").accessibility_name == "Bottom, selected",
            "Desktop & HUD saves the selected sharing banner edge")
    for id in ["OpenWindowSettings","OpenDockSettings"]:
        await _press(id)
        await create_timer(.3).timeout
        check(game.mode in ["window_settings","dock_settings","stock_settings"] and _control("SettingsDesktop").accessibility_name.contains("selected"),
            "Keep Desktop & HUD selected in " + id)
        if not game.feeds.nested:
            check(_control("StockSearch") != null and game.args.sections[0] in ["desktop.layout","desktop.dock"],
                "Edit the scoped desktop defaults on this host")
        await _press("MenuBack")
        await create_timer(.3).timeout
        check(game.mode == "settings" and game.args.category == "desktop","Return to Desktop & HUD from " + id)
    await _press("EditHud")
    check(game.mode == "hud_shortcuts","Open the HUD editor")
    await keyboard(KEY_ESCAPE)
    await create_timer(.35).timeout
    check(game.mode == "settings" and game.args.category == "desktop" and _control("EditHud").has_focus(true),
        "Escape restores Edit HUD focus and retains Desktop & HUD")
    for id in ["controls","connectivity","integrations","system"]:
        await _page(id)
        _layout(id)
        if id == "controls":
            _centered_pair("cursor0")
            _centered_pair("cursor1")
        await _shot(id)
    await _press("QuitGame")
    check(game.mode == "confirm_quit" and not game.quittable,"Quit requires confirmation")
    await _press("CancelQuit")
    await create_timer(.35).timeout
    check(game.mode == "settings" and game.args.category == "system" and not game.quittable,"Cancel stays in System")
    await _page("appearance")
    await _press("app_theme1")
    await _page("environment")
    await _shot("light")
    await _character_rules()
    await _page("audio")
    await _sound_detail_navigation()
    await _managed_preferences()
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
    check(is_equal_approx(AudioServer.get_bus_volume_linear(0),.81) and not U.Palette.dark,
        "The master level and appearance survive a fresh profile load")
    if OS.get_name() == "Linux":
        check(game.ui.sharing_position() == "bottom","Sharing banner position survives a fresh profile load")
    var rules := Rules.active(db.settings)
    check(rules.size() == 1 and rules[0].model == "gpt-6.3-astra" and rules[0].characters == ["fox","owl"],
        "The saved character pool survives a fresh profile load")
    await _gnome_subpages()
    await done()


func _gnome_subpages() -> void:
    var addon := Addons.new()
    var issue := addon.attach(game)
    if not issue: issue = addon.prepare("gnome")
    check(issue.is_empty() and U.Interface.active_id() == Addons.GNOME_UI,"Enable GNOME UI for submenu coverage")
    if issue: return

    var previous := game.ui.overlay.size as Vector2
    game.ui.overlay.size = Vector2(760,669)
    game.open("settings",{"category":"system"})
    game.modules.options.system._windows = true
    await _press("OpenSystem")
    var heading := _control("SettingsPageTitle") as Label
    check(heading and heading.is_visible_in_tree() and heading.text == "Computer settings",
        "Computer settings inherits the GNOME header")
    check(_control("MenuBack").is_visible_in_tree() and _control("PreferencesCard") != null,
        "Computer settings keeps Back and shows Windows management in a preference row")
    _layout("compact GNOME Computer settings")
    await _press("SystemTabAccounts")
    check(game.args.tab == "accounts","Reach the last computer tab in the compact layout")
    await _press("MenuBack")
    check(game.mode == "settings" and game.args.category == "system","Back returns to System")
    game.modules.options.system._windows = false

    if game.pages.has("dock_settings"):
        await _page("desktop")
        var first := _control("OpenWindowSettings").get_theme_stylebox("hover") as StyleBoxFlat
        var middle := _control("OpenDockSettings").get_theme_stylebox("hover") as StyleBoxFlat
        var last := _control("OpenAppShortcuts").get_theme_stylebox("hover") as StyleBoxFlat
        check(first.corner_radius_top_left > 0 and first.corner_radius_bottom_left == 0 and
            middle.corner_radius_top_left == 0 and middle.corner_radius_bottom_left == 0 and
            last.corner_radius_top_left == 0 and last.corner_radius_bottom_left > 0,
            "Preference hover follows the outer corners of the group")
        await _press("OpenDockSettings")
        _layout("compact GNOME dock editor")
        var visibility := _control("DockVisibility") as OptionButton
        check(visibility and visibility.fit_to_longest_item and _control("DoneDockSettings") != null,
            "Dock choices have room for their labels and Done remains reachable")
    game.ui.overlay.size = previous
    addon.detach()


func _character_rules() -> void:
    await _page("agents")
    await _press("AddCharacterRule")
    var model := _control("CharacterModel") as OptionButton
    model.select(model.item_count-1)
    model.item_selected.emit(model.selected)
    var field := _control("CharacterModelID") as LineEdit
    field.text = "gpt-6.3-astra"
    field.text_changed.emit(field.text)
    check(_control("SaveCharacterRule").disabled,"A character rule needs at least one character")
    await _press("Character_fox")
    await _press("Character_owl")
    check(_control("Character_fox").accessibility_name == "Fox, selected"
        and _control("Character_owl").accessibility_name == "Owl, selected","Select multiple named character tiles")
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
    await _press("Character_puffin")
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
    file.store_string("[profile]\noverride_saved_preferences = true\n[preferences.sound]\nmaster = 0.3\n[preferences.display]\nframe_limit = 45\nrender_percent = 80\n[preferences.hud]\nsharing_position = \"top\"\n[preferences.agents]\nagent_characters = [{ app = \"opencode\", characters = [\"rabbit\"] }]\n")
    file.close()
    for i in 120:
        if not _control("master").editable: break
        await create_timer(.05).timeout
    check(not _control("master").editable and _control("Mute_master").disabled and _control("master").value == 30,
        "A live profile override locks both volume actions")
    await _page("graphics")
    check(_control("FrameLimit").disabled and Engine.max_fps == 45 and _control("render_percent").value == 80,
        "Managed graphics values update live")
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


func _sound_detail_navigation() -> void:
    await _press("OpenSoundDetail")
    var back := _control("MenuBack")
    var parent := _control("MenuParent") as Label
    var title := _control("SettingsCategory")
    check(game.mode == "sound_detail" and back and parent and title and back.is_visible_in_tree() and parent.text == "Audio" and
        back.get_global_rect().end.y <= title.get_global_rect().position.y,"Audio Back and its label sit above the nested title")
    var scroll := _control("SettingsScroll")
    var sheet := _control("OptionsPage")
    for name in ["StepGrass","StepBoards","StepSnow","DoneSound"]:
        var action := _control(name)
        check(action and not scroll.is_ancestor_of(action) and sheet.get_global_rect().encloses(action.get_global_rect()),
            name + " can be used without scrolling")
    await _shot("sound-detail")
    await _press("MenuBack")
    await create_timer(.3).timeout
    check(game.mode == "settings" and game.args.category == "audio","Back returns to Audio")
    check(not _control("OpenSoundDetail").has_focus(),"Pointer Back leaves the rebuilt link unfocused")

    await _press("OpenSoundDetail")
    _control("SettingsCategory").grab_focus()
    await keyboard(KEY_TAB,false,true)
    check(_control("MenuBack").has_focus(true),"Shift+Tab visibly focuses the submenu Back button")
    await keyboard(KEY_ENTER)
    check(game.mode == "settings" and _control("OpenSoundDetail").has_focus(true),
        "Keyboard Back restores visible focus to the originating Settings link")

    await keyboard(KEY_ENTER)
    check(game.mode == "sound_detail","Enter reopens the focused Settings link")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and _control("OpenSoundDetail").has_focus(true),
        "Escape restores focus to the originating Settings link")

    await keyboard(KEY_ENTER)
    await _press("SettingsCategory")
    await keyboard(KEY_UP)
    await keyboard(KEY_ENTER)
    await process_frame
    check(game.mode == "settings" and game.args.category == "graphics" and _control("SettingsCategory").has_focus(true),
        "Keyboard category choice from Audio detail focuses the replacement Settings picker")

    game.open("sound_detail",{},false)
    await create_timer(.3).timeout
    back = _control("MenuBack")
    parent = _control("MenuParent") as Label
    check(game.mode == "sound_detail" and game.trail.is_empty() and back and parent and back.is_visible_in_tree() and parent.text == "Audio",
        "A directly opened Settings detail shows its owning category")
    await keyboard(KEY_ESCAPE)
    await create_timer(.3).timeout
    check(game.mode == "settings" and game.args.category == "audio" and _control("SettingsCategory").has_focus(true),
        "Escape from a directly opened detail focuses the parent category picker")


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
        if key == "agents":
            await _press("EditCharacterRule0")
            _layout("scaled character editor" if large else "compact character editor")
            if large: await _shot("scaled-character-editor")
            await _press("CancelCharacterRule")
