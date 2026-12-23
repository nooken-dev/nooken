extends "res://qa/ui_test.gd"
## Exercises the shipped catalogs and the save/reload path behind System → Language.
## Use -- --record with a rendered run to leave the picker and each language visible.

const U := preload("res://ui/paint.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const CalendarInk := preload("res://features/interiors/date_ink.gd")
const SYSTEM := {"en":"System", "pt_BR":"Sistema", "zh_CN":"系统"}
const LANGUAGE := {"en":"Language", "pt_BR":"Idioma", "zh_CN":"语言"}
const PLURALS := {"en":"2 files", "pt_BR":"2 arquivos", "zh_CN":"2 个文件"}
const DATES := {"en":"Wed  ·  Dec 23", "pt_BR":"qua.  ·  23 dez.", "zh_CN":"周三  ·  12月23日"}
var _profile: String
var _record := "--record" in OS.get_cmdline_user_args()


func exercise() -> void:
    check(L10n.resolve("auto", ["pt-PT", "en_US"]) == "pt_BR", "Auto recognizes Portuguese variants")
    check(L10n.resolve("auto", ["fr_FR", "zh_Hant_TW"]) == "zh_CN", "Auto follows preferred languages in order")
    check(L10n.resolve("auto", ["de_DE", "ja_JP"]) == "en", "Auto falls back to English")
    check(L10n.resolve("en", ["zh_CN"]) == "en", "An explicit choice overrides the system")
    check(L10n.resolve("unknown", ["pt_BR"]) == "pt_BR", "An old or invalid preference behaves like Auto")
    for codepoint in "简体中文语言配置系统":
        check(L10n.CJK_FONT.has_char(codepoint.unicode_at(0)), "Bundled font covers " + codepoint)
    check(_chinese_weight(U.font(U.TEXT)) == U.metric(U.TEXT), "Chinese technical text uses the regular face")
    check(_chinese_weight(U.font(U.REGULAR)) == U.metric(U.REGULAR), "Chinese body text uses the configured weight")
    check(_chinese_weight(U.font(U.STRONG)) == U.metric(U.STRONG), "Chinese actions use the configured weight")
    check(_chinese_weight(U.heading_font()) == U.metric(U.HEAVY), "Chinese headings use the heavy face")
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
    OS.set_environment("PUFFIN_GAME_CONFIG", managed)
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

    for locale in ["pt_BR", "zh_CN", "en", "auto"]:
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
        var next := root.get_node_or_null("PuffinBay")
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
