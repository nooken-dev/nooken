extends "res://qa/ui_test.gd"
## Exercises the shipped catalogs and the save/reload path behind System → Language.
## Use -- --record with a rendered run to leave the picker and each language visible.

const U := preload("res://ui/paint.gd")
const Menu := preload("res://ui/menu_book.gd")
const GraphicsEffects := preload("res://world/graphics_effects.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const CalendarInk := preload("res://features/interiors/date_ink.gd")
const SYSTEM := {"en":"System", "pt_BR":"Sistema", "zh_CN":"系统"}
const LANGUAGE := {"en":"Language", "pt_BR":"Idioma", "zh_CN":"语言"}
const PLURALS := {"en":"2 files", "pt_BR":"2 arquivos", "zh_CN":"2 个文件"}
const DATES := {"en":"Wed  ·  Dec 23", "pt_BR":"qua.  ·  23 dez.", "zh_CN":"周三  ·  12月23日"}
const FLOATING := {"en":"Floating", "pt_BR":"Flutuante", "zh_CN":"浮动"}
const DESKTOP_VIEWS := ["window_settings", "dock_settings", "app_shortcuts"]
const VIEWS := [
    {"page":"system_panel", "args":{"tab":"tray"}},
    {"page":"system_panel", "args":{"tab":"tray"}, "windows":true},
    {"page":"system_panel", "args":{"tab":"sound"}},
    {"page":"system_panel", "args":{"tab":"power"}},
    {"page":"connections", "args":{"radio":"wifi"}},
    {"page":"devices", "args":{}},
    {"page":"visual_effects", "args":{}},
    {"page":"window_settings", "args":{}, "desk_layout":"floating"},
    {"page":"stock_settings", "args":{"sections":["desktop.windows", "desktop.layout"]}},
    {"page":"plugins", "args":{}},
    {"page":"plugin_details", "args":{"plugin":"nooken.watch"}},
    {"page":"plugin_details", "args":{"plugin":"nooken.visor"}},
    {"page":"plugin_details", "args":{"plugin":"nooken.tailscale"}},
    {"page":"plugin_details", "args":{"plugin":"nooken.office"}},
]
var _profile: String
var _record := "--record" in OS.get_cmdline_user_args()
var _english_views := {}
var _latin_words := RegEx.create_from_string("[A-Za-z]{2,}")


func exercise() -> void:
    check(L10n.resolve("auto", ["pt-PT", "en_US"]) == "pt_BR", "Auto recognizes Portuguese variants")
    check(L10n.resolve("auto", ["fr_FR", "zh_Hant_TW"]) == "zh_CN", "Auto follows preferred languages in order")
    check(L10n.resolve("auto", ["de_DE", "ja_JP"]) == "en", "Auto falls back to English")
    check(L10n.resolve("en", ["zh_CN"]) == "en", "An explicit choice overrides the system")
    check(L10n.resolve("unknown", ["pt_BR"]) == "pt_BR", "An old or invalid preference behaves like Auto")
    for codepoint in "简体中文语言配置系统":
        check(L10n.CJK_FONT.has_char(codepoint.unicode_at(0)), "Bundled font covers " + codepoint)
    check(_chinese_weight(U.font(U.TEXT)) == 400, "Chinese technical text uses the regular face")
    check(_chinese_weight(U.font(U.REGULAR)) == 400, "Chinese body text uses the regular face")
    check(_chinese_weight(U.font(U.STRONG)) == 500, "Chinese actions use the medium face")
    check(_chinese_weight(U.heading_font()) == 600, "Chinese headings use the semibold face")
    var ink := CalendarInk.new(["年月日"])
    ink.begin_page()
    ink.line("年月日", .5, .5, .1, "863e27")
    ink.end_page()
    check(ink.surface_get_array_len(0) == 18, "The world calendar renders three Chinese characters")

    _profile = profile_root().path_join("locale-%d" % Time.get_ticks_usec())
    var onboarding := _profile.path_join("onboarding-fixture")
    check(StartupChoices.save(onboarding, {"onboarding": true, L10n.KEY: "pt_BR"}),
        "Write an isolated onboarding handoff")
    L10n.start(onboarding.path_join("Tutorial"), onboarding)
    check(TranslationServer.get_locale() == "pt_BR", "The first launch reads the onboarding language before showing a screen")
    var managed := _profile.path_join("language-qa.toml")
    OS.set_environment("NOOKEN_GAME_CONFIG", managed)
    await boot(_profile)
    game.open("settings", {"category":"system"})
    await process_frame
    var chooser := _picker()
    check(chooser != null and chooser.selected == 0, "A new island selects Auto")
    if not chooser:
        await done()
        return
    check(chooser.get_item_text(1) == "English" and chooser.get_item_text(2) == "Português (Brasil)" and
        chooser.get_item_text(3) == "简体中文", "Language names are in their own languages")
    var revision: int = db.revision
    chooser.item_selected.emit(3)
    await process_frame
    check(game.mode == "confirm_quit" and game.args.language_choice == "zh_CN", "Language change asks before reload")
    _control("CancelQuit").pressed.emit()
    await process_frame
    check(game.mode == "settings" and game.args.category == "system" and _picker().selected == 0 and
        not db.settings.has(L10n.KEY), "Cancel keeps Auto and returns to System")

    var untranslated := {"Fake button without translation":"Button", "Fake untranslated placeholder":"LineEdit.placeholder_text"}
    check(_untranslated_text(untranslated, untranslated, "zh_CN").size() == 2,
        "The rendered audit catches both uncataloged buttons and uncataloged placeholders")

    for locale in ["en", "pt_BR", "zh_CN", "auto"]:
        if not await _choose(locale):
            quit(1)
            return
        check(db.revision >= revision and db.objects.has("trunk"), "Reload keeps the original island and save revision")
        check(db.prefs("settings").get(L10n.KEY) == locale, "Persisted language is " + locale)
        var active := TranslationServer.get_locale()
        check(active in LANGUAGE and _picker().accessibility_name == LANGUAGE.get(active),
            "Language control is translated after reload")
        var category := _control("SettingsCategory")
        check(category != null and category.text == SYSTEM.get(active), "System category is translated after reload")
        var plural := L10n.plural("%d file", "%d files", 2) % 2
        check(plural == PLURALS.get(active), "Catalog supports a formatted plural in " + active)
        check(L10n.date_label({"year":2026, "month":12, "day":23, "weekday":3}, true) == DATES.get(active),
            "HUD date uses the month, weekday, and ordering for " + active)

        var label := Label.new()
        label.text = "Language"
        root.add_child(label)
        check(label.text == "Language" and label.tr(&"Language") == &"Language",
            "Player text matching a catalog entry keeps its spelling")
        label.free()
        if _record:
            await create_timer(2.).timeout
        if locale != "auto":
            await _audit_views(active)

    var patch := FileAccess.open(managed, FileAccess.WRITE)
    patch.store_string("[profile]\noverride_saved_preferences=true\n[preferences.language]\nlanguage=\"zh_CN\"\n")
    patch.close()
    await create_timer(.6).timeout
    var previous = game
    db = null
    game.reload_session("reset", true)
    if not await _reloaded(previous):
        quit(1)
        return
    check(TranslationServer.get_locale() == "zh_CN" and _picker().disabled,
        "Managed TOML overrides the profile and disables its language picker")
    check(_control("InterfaceLanguageHint") != null, "The setting explains Auto in the active language")
    await done()


func _audit_views(locale: String) -> void:
    var views := VIEWS.duplicate()
    for category: String in Menu.SETTINGS:
        views.append({"page":"settings", "args":{"category":category}})
    for page: String in Menu.OWNERS:
        if not VIEWS.any(func(view): return view.page == page):
            views.append({"page":page, "args":{}})
    for view: Dictionary in views:
        if view.page in DESKTOP_VIEWS and not game.feeds.nested: continue
        if view.page in ["agent_access", "system_panel"] and not game.pages.has(view.page): continue
        if view.args.has("plugin") and not game.plugins.list_plugins().any(func(entry): return entry.id == view.args.plugin):
            continue
        var key: String = view.page + JSON.stringify(view.args) + (" (Windows-managed)" if view.get("windows", false) else "")
        var system = game.modules.options.system
        var windows: bool = system._windows
        if view.get("windows", false): system._windows = true
        game.close_all()
        if Menu.OWNERS.has(view.page):
            game.open("settings", {"category":Menu.OWNERS[view.page]})
            await process_frame
        var desk_layout := ""
        if view.has("desk_layout"):
            var workspace = game.monitors.workspace
            desk_layout = "default" if workspace.follows_default else workspace.layout_name
            workspace.set_layout(view.desk_layout)
        game.open(view.page, view.args.duplicate())
        await process_frame
        await process_frame
        check(game.mode == view.page, "Opened %s for the localization audit" % key)
        if view.page == "settings" and view.args.get("category") == "appearance":
            var toggle := _control("reduced_motion") as Button
            var thumb := toggle.get_node_or_null("Thumb") as Panel if toggle else null
            check(thumb != null,"Appearance shows its motion switch in " + locale)
            if thumb:
                var track := toggle.get_theme_stylebox("normal") as StyleBoxFlat
                var room := toggle.size.x - thumb.size.x - U.px(U.SNUG) - track.content_margin_left
                for label in [L10n.text("Off"), L10n.text("On")]:
                    var width := toggle.get_theme_font("font").get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,
                        toggle.get_theme_font_size("font_size")).x
                    check(width + U.px(U.SM) <= room,
                        "Switch label %s fits beside the thumb without resizing in %s" % [label,locale])
        if view.page == "settings" and view.args.get("category") == "graphics":
            var link := _control("OpenVisualEffects") as Button
            check(link != null and link.accessibility_name == L10n.text("Visual effects") and
                link.accessibility_description == L10n.text("Adjust individual effects or preview changes while you play."),
                "Translated the Visual effects link and its description in " + locale)
        if view.page == "visual_effects":
            var preview := _control("GraphicsLivePreview") as Button
            check(preview != null and preview.text == L10n.text("Live preview"),
                "Translated the live preview action in " + locale)
            await _audit_effects(game.ui.overlay, locale, false)
        if view.page == "window_settings":
            var picker := _control("DeskLayout") as OptionButton
            var caption := _control("DeskLayoutCaption") as Label
            check(picker != null and caption != null and picker.text == FLOATING.get(locale) and
                caption.text.ends_with(FLOATING.get(locale, "")), "Translated the floating desk layout in " + locale)
        if view.page == "plugins":
            var search := _control("DirectorySearch") as LineEdit
            var source := "Find an installed plugin or paste a GitHub URL"
            check(search != null and search.placeholder_text == L10n.text(source) and
                (locale == "en" or search.placeholder_text != source), "Rendered the plugin search placeholder in " + locale)
        _audit_controls(game.ui.overlay, key, locale)
        if desk_layout: game.monitors.workspace.set_layout(desk_layout)
        system._windows = windows
    game.open_graphics_lab()
    await process_frame
    var panel: Control = game.graphics_lab
    var settings := panel.find_child("GraphicsSettings", true, false) as Button if panel else null
    check(settings != null and settings.accessibility_name == L10n.text("Visual effects settings") and
        settings.tooltip_text == settings.accessibility_name, "Translated the preview's Settings action in " + locale)
    await _audit_effects(panel, locale, true)
    game.close_graphics_lab()
    game.open("settings", {"category":"system"})
    await process_frame


func _audit_effects(scope: Control, locale: String, preview: bool) -> void:
    var editor := "Live preview" if preview else "Visual effects"
    var picker := scope.find_child("GraphicsLabGroup", true, false) as OptionButton if scope else null
    var groups := GraphicsEffects.groups()
    var complete := picker != null and picker.item_count == groups.size()
    check(complete, editor + " shows all groups in " + locale)
    if not complete: return
    for index in picker.item_count:
        picker.item_selected.emit(index)
        await process_frame
        var group: String = groups[index]
        check(picker.text == L10n.text(group), "Translated graphics group " + group + " in " + locale)
        _audit_controls(scope, editor + " " + group, locale)
        for effect: Dictionary in GraphicsEffects.entries():
            if effect.group != group: continue
            _audit_slider(scope, effect, locale)
            var details := scope.find_child("GraphicsDetails_" + effect.id, true, false) as Button
            check(details != null and details.is_visible_in_tree(), "Open the settings for " + effect.id + " in " + locale)
            if not details: continue
            details.pressed.emit()
            await process_frame
            if not preview:
                var parent := _control("MenuParent") as Label
                var heading := _control("SettingsCategory") as OptionButton
                check(parent != null and parent.text == L10n.text("Visual effects") and
                    heading != null and heading.text == L10n.text(effect.label),
                    "Translated the return path and heading for " + effect.id + " in " + locale)
            for option: Dictionary in GraphicsEffects.tuning(effect.id):
                _audit_slider(scope, option, locale)
            _audit_controls(scope, editor + " " + effect.id, locale)
            var back := scope.find_child("GraphicsDetailsBack" if preview else "MenuBack", true, false) as Button
            check(back != null and back.is_visible_in_tree(), "Return to the effects from " + effect.id + " in " + locale)
            if not back: return
            back.pressed.emit()
            await process_frame


func _audit_slider(scope: Control, entry: Dictionary, locale: String) -> void:
    var slider := scope.find_child("GraphicsSlider_" + entry.id, true, false) as HSlider
    var hint := scope.find_child("GraphicsHint_" + entry.id, true, false) as Label
    check(slider != null and slider.is_visible_in_tree() and slider.accessibility_name.contains(L10n.text(entry.label)) and
        (not entry.has("amount") or slider.accessibility_name.contains(L10n.text(entry.amount))) and
        slider.accessibility_name.ends_with(L10n.text(", percent")) and hint != null and
        not hint.text.is_empty() and slider.accessibility_description == hint.text,
        "Translated slider name, unit and hint for " + entry.id + " in " + locale)


func _audit_controls(scope: Node, key: String, locale: String) -> void:
    var text := {}
    for control: Control in scope.find_children("*", "Control", true, false):
        if not control.is_visible_in_tree(): continue
        var name := str(control.name)
        if control is Label or control is Button:
            text[control.text.strip_edges()] = name + ".text"
        if control is LineEdit or control is TextEdit:
            text[control.placeholder_text.strip_edges()] = name + ".placeholder_text"
        if control is OptionButton:
            for index in control.item_count:
                text[control.get_item_text(index).strip_edges()] = name + " option"
        if control is BaseButton:
            text[control.accessibility_name.strip_edges()] = name + ".accessibility_name"
        if not control.tooltip_text.is_empty():
            text[control.tooltip_text.strip_edges()] = name + ".tooltip_text"
    text.erase("")
    check(not text.is_empty(), "%s renders controls for the localization audit" % key)
    if locale == "en":
        _english_views[key] = text
    else:
        var failures := _untranslated_text(_english_views.get(key, {}), text, locale)
        check(failures.is_empty(), "%s in %s still renders English UI: %s" % [key, locale, ", ".join(failures)])


func _untranslated_text(english: Dictionary, visible: Dictionary, locale: String) -> PackedStringArray:
    var catalog: Translation = L10n.CATALOGS[L10n.MODES.find(locale) - 1]
    var messages := catalog.get_message_list()
    var findings := PackedStringArray()
    for value: String in visible:
        if not english.has(value) or not _latin_words.search(value): continue
        if value in messages and catalog.get_message(value) == value: continue
        var field: String = visible[value]
        if field == "InterfaceLanguage option" and value in ["English", "Português (Brasil)", "简体中文"]: continue
        if field == "FrameLimit option" and value.ends_with(" FPS") and value.trim_suffix(" FPS").is_valid_int(): continue
        if field.begins_with("HudTiming_") and catalog.get_message("%d ms") == "%d ms" and \
                value.ends_with(" ms") and value.trim_suffix(" ms").is_valid_int(): continue
        if value in ["Linux", "Windows", "Nooken", "game.toml", "Seaside Studio"]: continue
        findings.append("%s (%s)" % [value, field])
    return findings


func _chinese_weight(font: Font) -> int:
    var line := TextLine.new()
    line.add_string("设置", font, U.px(U.BODY), "zh_CN")
    var server := TextServerManager.get_primary_interface()
    var glyphs := server.shaped_text_get_glyphs(line.get_rid())
    if glyphs.is_empty() or not glyphs[0].font_rid.is_valid():
        return 0
    var axes := server.font_get_variation_coordinates(glyphs[0].font_rid)
    return int(axes.get(server.name_to_tag("wght"), 400))


func _control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func _picker() -> OptionButton:
    return _control("InterfaceLanguage") as OptionButton


func _choose(locale: String) -> bool:
    var old = game
    var chooser := _picker()
    if _record:
        chooser.grab_focus()
        chooser.show_popup()
        await create_timer(1.).timeout
        chooser.get_popup().hide()
    chooser.item_selected.emit(L10n.MODES.find(locale))
    await process_frame
    check(game.mode == "confirm_quit", "Selecting " + locale + " opens confirmation")
    if _record:
        await create_timer(1.25).timeout
    var confirm := _control("ApproveQuit") as Button
    if not confirm:
        return false
    db = null
    confirm.pressed.emit()
    return await _reloaded(old)


func _reloaded(previous) -> bool:
    var deadline := Time.get_ticks_msec() + 30000
    while Time.get_ticks_msec() < deadline:
        var next := root.get_node_or_null("Nooken")
        if next != null and next != previous and next.initialized and next.mode == "settings":
            game = next
            db = game.db
            await process_frame
            var ready: bool = _picker() != null and game.args.category == "system"
            check(ready, "Return to System after reloading the game")
            return ready
        await process_frame
    check(false, "Timed out waiting for the reloaded island")
    return false
