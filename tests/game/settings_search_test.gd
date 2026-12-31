extends "res://qa/ui_test.gd"
## Exercise the same index through both of its entry points in a disposable profile.
const Index := preload("res://runtime/find_index.gd")
const Effects := preload("res://world/graphics_effects.gd")


func _control(id: String) -> Control:
    return game.ui.overlay.find_child(id,true,false)


func _search(text: String) -> void:
    await keyboard(KEY_F,true)
    var field := _control("SettingsSearch") as LineEdit
    check(field and field.has_focus() and field.is_editing(), "Ctrl+F is ready for " + text)
    if not field: return
    field.text = text
    field.text_changed.emit(text)
    await process_frame
    await process_frame


func exercise() -> void:
    await boot()
    game.open("settings",{"category":"graphics"})
    await create_timer(.32).timeout
    var book = game.modules.options._settings._book
    var frame: Rect2 = book.get_global_rect()
    book.scroll.scroll_vertical = 100
    var offset: int = book.scroll.scroll_vertical
    await _search("zzzzz")
    check(not book.body.visible and _control("SettingsResults").visible and book.get_global_rect() == frame,
        "No matches leaves the Settings frame in place")
    check(not _control("SettingsGraphics").accessibility_name.contains("selected") and
        book.scroll.accessibility_name == "Search results · 0", "Results span all categories")
    await keyboard(KEY_ESCAPE)
    await process_frame
    check(game.mode == "settings" and book.body.visible and book.scroll.scroll_vertical == offset,
        "Escape restores the current category and scroll position")
    check(_control("SettingsGraphics").accessibility_name.contains("selected") and
        book.scroll.accessibility_name == book.picker.text, "Escape also restores the category for assistive technology")
    await _search("hud")
    await keyboard(KEY_DOWN)
    check(_control("SettingsSearch").tooltip_text.is_empty(), "Shortcut hints stay out of the results")
    await keyboard(KEY_END)
    var results := _control("SettingsResults").find_children("*","Button",true,false)
    var summary := _control("SettingsSearchSummary") as Label
    check(summary and summary.is_visible_in_tree() and summary.text == "Search results · %d" % results.size()
        and not _control("SettingsCategory").visible and _control("SearchBack").visible,
        "Search results replace the previous category title without moving the query")
    check(results.size() > 1 and results[-1].has_focus(), "End reaches the last matching setting")
    await keyboard(KEY_DOWN)
    check(results[-1].has_focus(), "Down stays within the result list at its last row")
    await keyboard(KEY_HOME)
    check(results[0].has_focus(), "Home returns to the first result")
    await _search("hud animation")
    await keyboard(KEY_DOWN)
    check(_control("SettingsResultOpenHudAnimation").has_focus(), "Down focuses the first matching link")
    await keyboard(KEY_UP)
    check(_control("SettingsSearch").has_focus(), "Up returns to the query")
    await keyboard(KEY_ENTER)
    check(game.mode == "hud_animation" and game.trail.size() == 1, "A result opens its editor in one step")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and game.args.category == "hud" and _control("OpenHudAnimation").has_focus(),
        "Back restores the editor's actual parent and link")
    await _search("widgets")
    await keyboard(KEY_ENTER)
    check(game.mode == "hud_shortcuts" and game.args.get("corner") == "widgets" and
        _control("HudTab_widgets").has_focus() and _control("HudWidgetWidth").is_visible_in_tree(),
        "Searching for widgets opens the matching editor tab directly")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and _control("EditHud").has_focus(),
        "Back from the Widgets tab restores Edit HUD")
    await _search("Mirror resolution")
    await keyboard(KEY_DOWN)
    var result := _control("SettingsResultGraphicsDetails_planar_reflections")
    check(result and result.has_focus(), "A tuning label finds its effect in Settings")
    await keyboard(KEY_ENTER)
    check(game.mode == "visual_effects" and _control("GraphicsSlider_reflection_resolution")
        and _control("GraphicsToggle_planar_reflections").has_focus() and not game.graphics_lab,
        "Open the effect's tuning page in Settings without enabling it")
    check(Effects.saved(db.settings).is_empty(), "Following an effect result preserves the preset")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "visual_effects" and _control("GraphicsDetails_planar_reflections").has_focus()
        and _control("GraphicsLabGroup").text == "Water", "Escape restores the selected group and original effect")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and game.args.category == "graphics" and _control("OpenVisualEffects").has_focus(),
        "Back from a search result restores Visual effects in Display & graphics")
    await _search("Island HUD")
    await keyboard(KEY_ENTER)
    check(game.mode == "settings" and _control("SettingsCategory").has_focus(),
        "A category can be found and selected again")
    await _search("quit game")
    await keyboard(KEY_ENTER)
    check(game.mode == "settings" and _control("QuitGame").has_focus(), "Finding Quit never invokes it")
    await _search("weather")
    check(not _control("QuitGame").is_visible_in_tree(), "The System footer stays out of search results")
    await keyboard(KEY_ENTER)
    check(game.args.category == "environment" and root.gui_get_focus_owner().name.begins_with("weather"),
        "A choice result focuses the existing preference")
    await _compact()
    await _check_index()
    game.close_all()
    await _launcher()
    await done()


func _compact() -> void:
    var overlay: Control = game.ui.overlay
    var previous := overlay.size
    overlay.size = Vector2(580,510)
    await create_timer(.24).timeout
    var button := _control("FindSettings")
    var field := _control("SettingsSearch") as LineEdit
    check(button.is_visible_in_tree() and not field.visible, "Narrow Settings offers a find button")
    var picker := _control("SettingsCategory") as OptionButton
    await click(picker)
    await keyboard(KEY_F,true)
    check(picker.get_popup().visible and not field.visible, "Ctrl+F leaves the category menu in control")
    await keyboard(KEY_ESCAPE)
    check(not picker.get_popup().visible and game.mode == "settings", "Escape dismisses only the menu")
    await click(button)
    check(field.has_focus() and field.is_editing(), "The compact search button focuses the field")
    var back := _control("SearchBack")
    check(back.is_visible_in_tree() and not picker.visible, "Narrow search replaces the picker with Back")
    await click(back)
    check(picker.visible and picker.has_focus() and not field.visible, "Back restores the category in a compact header")
    await click(button)
    field.text = "backups"
    field.text_changed.emit(field.text)
    await process_frame
    var result := _control("SettingsResultBackups")
    check(result and result.has_meta(&"agent_private"), "Private links remain private in search")
    game.modules.options._settings.select("agents")
    await process_frame
    check(not _control("SettingsResults").visible and field.text.is_empty(), "Changing categories cancels search")
    _control("AddCharacterRule").pressed.emit()
    await process_frame
    var editor_focus := root.gui_get_focus_owner()
    await keyboard(KEY_F,true)
    check(not button.visible and not field.visible and root.gui_get_focus_owner() == editor_focus,
        "Ctrl+F leaves focus inside the character rule editor")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and button.visible, "Escape returns to the searchable Agents category")
    overlay.size = previous
    await process_frame


func _check_index() -> void:
    var index := Index.new()
    Index.Destinations.add_to(index,game)
    check(not index.find("","Tools"), "Empty Launcher searches keep the normal suggestions")
    check(not index.find("footsteps","Files"), "Settings stay out of unrelated Launcher filters")
    var aliases := {"F1":"ControlsGuide","Windows key":"EditKeybindings",
        "Portuguese":"InterfaceLanguage","小组件":"HudTab_widgets","Visual effects":"OpenVisualEffects"}
    for term: String in aliases:
        var match_list := index.find(term,"Tools")
        check(match_list and match_list[0].destination == aliases[term], "Find the expected setting by " + term)
    for effect: Dictionary in Effects.entries():
        var destination := "GraphicsDetails_" + str(effect.id)
        for option: Dictionary in [effect] + Effects.tuning(effect.id):
            var matches := index.find(option.label,"Tools")
            check(matches.any(func(row): return row.destination == destination),
                "Find " + effect.label + " by " + option.label)
    check(index.find("tailscale","Tools").is_empty() != game.pages.has("tailscale"),
        "Plugin pages follow availability")
    check(index.find("battery saver","Tools").is_empty() != game.battery_saver.supported(),
        "Battery saver follows platform support")
    for row in index.rows:
        if not row.destination:
            game.modules.options._settings.select(row.category)
            await process_frame
            continue
        var target := _control(row.control)
        check(target and target.is_visible_in_tree() and (not row.link or target is Button),
            row.title + " leads to a visible " + row.category + " control")
    var locale := TranslationServer.get_locale()
    for language in ["zh_CN","pt_BR"]:
        TranslationServer.set_locale(language)
        index.rows.clear()
        Index.Destinations.add_to(index,game)
        var label := L10n.text("Reduce motion")
        var hits := index.find(label,"Tools")
        check(label != "Reduce motion" and hits and hits[0].destination == "reduced_motion",
            "The translated preference name opens the same destination in " + language)
        hits = index.find(L10n.text("Dark"),"Tools")
        check(hits and hits[0].destination == "app_theme0", "Find a theme by its translated choice in " + language)
        label = L10n.text("Visual effects")
        hits = index.find(label,"Tools")
        check(label != "Visual effects" and hits and hits[0].destination == "OpenVisualEffects",
            "Find the translated effects editor in " + language)
        label = L10n.text("Halo width")
        hits = index.find(label,"Tools")
        check(label != "Halo width" and hits and hits[0].destination == "GraphicsDetails_emissive_bloom",
            "Find bloom by its translated tuning label in " + language)
    TranslationServer.set_locale(locale)


func _launcher() -> void:
    var finder = game.modules.quick_find
    game.open("launcher",{"query":"hud","filter":"Tools"})
    await keyboard(KEY_ENTER)
    check(game.mode == "settings" and game.args.category == "hud" and _control("SettingsCategory").has_focus(),
        "The HUD category wins over partial matches")
    game.close_all()
    game.open("launcher",{"query":"footsteps","filter":"Tools"})
    await process_frame
    check(finder.results and finder.results[0].destination == "footsteps",
        "Footsteps goes to the mixer instead of the legacy page")
    await keyboard(KEY_ENTER)
    check(game.mode == "settings" and game.args.category == "audio" and _control("footsteps").has_focus(),
        "Launcher focuses the requested volume slider")
    game.close_all()
    game.open("launcher",{"query":"hud animation"})
    await keyboard(KEY_ENTER)
    check(game.mode == "hud_animation" and game.trail.size() == 1, "Launcher replaces itself with the subpage")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and game.args.category == "hud" and not game.args.has("destination"),
        "Back consumes the Launcher destination once")
    await keyboard(KEY_ESCAPE)
    check(game.mode.is_empty(), "A second Escape returns to the island")
    game.open("launcher",{"query":"Camera damping","filter":"Tools"})
    await keyboard(KEY_ENTER)
    check(game.mode == "visual_effects" and game.trail.size() == 1 and _control("GraphicsSlider_turn_damping")
        and _control("GraphicsToggle_camera_damping").has_focus(), "Launcher opens the named effect directly")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings" and game.args.category == "graphics" and not game.args.has("destination"),
        "Back consumes the effect destination without reopening its detail")
    await keyboard(KEY_ESCAPE)
    check(game.mode.is_empty(), "Escape leaves Settings without returning to Launcher")
