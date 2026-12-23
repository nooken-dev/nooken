extends "res://qa/ui_test.gd"
## Exercise the Interface theme contract with the normal manager and a private island save.
const U := preload("res://ui/paint.gd")
const Settings := preload("res://ui/settings/settings_view.gd")
const Packages := preload("res://qa/fixtures/plugin_packages.gd")
const SampleAddons := preload("res://qa/fixtures/sample_addons.gd")
const Package := preload("res://plugins/host/package.gd")
const WindowAppearance := preload("res://desktop/window_appearance.gd")
const FlatWindow := preload("res://desktop/flat_window.gd")
const THEME := "example.interface-qa-theme"
const GUEST := "example.interface-qa"
const FORWARD := "example.interface-future"
const DESKTOP := Vector2i(1920, 1080)
const COMPACT := Vector2(580, 510)
const LOCAL_PAINT := Color("73638e")
const QA_CONFIG := "[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n" + \
    "[preferences.display]\nreduced_motion = true\n"
# The guest exports memory, allocates input at byte 1024, and returns a status from byte zero.
const GUEST_WASM := "0061736d01000000010c0260017f017f60027f7f017e03030200010503010001072803066d656d6f727902000c6e6f6f6b656e5f616c6c6f6300000c6e6f6f6b656e5f6576656e7400010a0c0205004180080b040042190b0b1f010041000b197b22737461747573223a22496e74657266616365205141227d"

var _config_path: String
var _archive := {}
var _manifest := {}
var _stock_body: String
var _stock_heading: String
var _stock_icon: String
var _stock_focus: int
var _stock_window: Dictionary
var _stock_sheet: Rect2
var _stock_top: Rect2
var _stock_bottom: Rect2


func exercise() -> void:
    var folder := profile_root().path_join("interface-qa-%d-%d" % [Time.get_ticks_usec(), randi()])
    DirAccess.make_dir_recursive_absolute(folder)
    _config_path = folder.path_join("game.local.toml")
    if not _write_config():
        check(false, "Create the isolated QA configuration")
        quit(1)
        return
    OS.set_environment("NOOKEN_GAME_CONFIG_SOURCE", U.Config.MASTER)
    OS.set_environment("NOOKEN_GAME_CONFIG", _config_path)
    root.size = DESKTOP
    var profile := folder.path_join("Island")
    await boot(profile)
    game.force_input = true
    var package_path := folder.path_join("interface-qa-theme.zip")
    if not _write_sample(package_path):
        check(false, "Build the interface contract fixture from the Neutral UI sample")
        await done()
        return

    _stock_body = U.font().get_font_name()
    _stock_heading = U.heading_font().get_font_name()
    _stock_icon = U.Ink.svg("close", Color.WHITE)
    _stock_focus = U.px(U.FOCUS)
    _stock_window = WindowAppearance.settings()
    _stock_window.erase("border_color")
    game.ui.shortcuts.pins = {"top": ["bag", "watch", "devices"], "bottom": ["browser", "t3"]}
    game.ui.shortcuts.save()
    var saved_pins: Dictionary = db.settings.hud_shortcuts.duplicate(true)
    await _settle()
    _stock_top = _rect("HudTop")
    _stock_bottom = _rect("HudBottom")
    game.open("settings", {"category": "integrations"})
    await _settle()
    _stock_sheet = _rect("OptionsPage")

    var issue: String = game.plugins.install_package(package_path)
    check(issue.is_empty(), "Install the test theme through the ZIP manager. " + issue)
    if not issue.is_empty():
        await done()
        return
    check(not _entry(THEME).enabled and not _entry(THEME).active and _stock_interface()
        and _rect("OptionsPage").is_equal_approx(_stock_sheet), "Installation leaves the open screen in stock Paint")
    check(_window_matches(_stock_window), "The unapproved ZIP leaves game-owned window decorations at their defaults")
    await _press("OpenPlugins")
    await _press(_plugin_button(THEME))
    var permissions: Array = _entry(THEME).get("permissions", [])
    check(permissions.is_empty() and _entry(THEME).has_interface,
        "The interface recipe is identified without an access permission")
    await _press("TogglePlugin")
    check(_entry(THEME).active and U.Interface.active_id() == THEME, "The Plugins toggle approves and applies the test theme")
    var mode := "dark" if U.Palette.dark else "light"
    var press: StyleBoxFlat = game.ui.settings_btn.get_theme_stylebox("pressed")
    check(press.bg_color == Color(_manifest.host_theme.colors[mode]["hud.shortcut_pressed"]),
        "The theme package supplies its own HUD Settings pressed paint")
    var window: Dictionary = _manifest.host_theme.interface.layout.get("window", {})
    check(not window.is_empty() and _window_matches(window), "Game-owned windows resolve the approved decoration recipe")
    await _press("MenuBack")
    await _press("MenuBack")
    check(game.mode == "settings" and game.args.get("category") == "integrations",
        "Back from plugin details returns to the selected Settings category")

    await _navigation()
    await _hud(saved_pins)
    await _shared_controls(folder)
    _reject_replacements(folder)
    game.close_all()
    await game.shutdown()
    game.queue_free()
    # The harness also holds the RefCounted state that owns the profile lock.
    db = null
    await _settle()
    await boot(profile)
    game.force_input = true
    check(_entry(THEME).active and U.Interface.active_id() == THEME and db.settings.hud_shortcuts == saved_pins,
        "Reloading the profile restores approval and preserves saved shortcuts")
    await _restore_stock(package_path)
    await _gnome_ui()
    await _optional_ids(folder)
    await done()


func _navigation() -> void:
    var sheet := _rect("OptionsPage")
    var navigation := _rect("MenuSidebar")
    var viewport := Rect2(Vector2.ZERO, game.ui.overlay.size)
    check(viewport.encloses(sheet) and sheet.position.x > _stock_sheet.position.x
        and absf(sheet.get_center().x - viewport.get_center().x) <= U.px(U.LG)
        and _shown("MenuSidebar") and sheet.encloses(navigation) and navigation.end.x <= _rect("SettingsScroll").position.x
        and not _shown("MenuRibbon"), "The theme centers the sheet with leading navigation and plain chrome")
    var config: Dictionary = _manifest.host_theme.interface.layout.menus
    var available: Array = Settings.CATEGORIES.keys()
    var wanted: Array = config.get("settings", [])
    var expected := _prioritized(wanted, available)
    check(expected != available, "The sample defines a distinct Settings category order")
    var picker := _find("SettingsCategory") as OptionButton
    var expected_titles := expected.map(func(id): return Settings.CATEGORIES[id][0])
    check(_picker_items(picker) == expected_titles,
        "The visible navigation and compact dropdown use the theme order without losing categories")
    var optional := available.duplicate()
    optional.push_front("future_extension")
    check(U.Interface.ordered("settings", optional) == _prioritized(wanted, optional)
        and U.Interface.ordered("no_such_menu", optional) == optional,
        "Known IDs are prioritized while unmatched optional destinations keep their original relative order")
    var first := _find("Settings" + expected[0].capitalize())
    var next := _find("Settings" + expected[1].capitalize())
    if first and next and first.is_visible_in_tree() and next.is_visible_in_tree():
        first.grab_focus()
        await keyboard(KEY_TAB)
        check(next.has_focus(), "Tab follows the themed Settings order")
        await keyboard(KEY_ENTER)
        await _settle()
        check(game.mode == "settings" and game.args.get("category") == expected[1],
            "Enter activates the focused category")
    else:
        check(false, "Show the first two themed category controls")

    var sky := _choice_art("lighting0")
    var weather := _choice_art("weather2")
    check(sky and sky.resource_path.is_empty() and weather and weather.resource_path.is_empty(),
        "Environment uses the package's original time and weather symbols")
    await _press("SettingsSystem")
    await _press("OpenStockSettings")
    var back := _find("MenuBack")
    if back:
        back.grab_focus()
        await keyboard(KEY_ENTER)
        await _settle()
    check(game.mode == "settings" and game.args.get("category") == "system" and
        _find("OpenStockSettings") and _find("OpenStockSettings").has_focus(),
        "Keyboard Back restores the System category and its originating control")

    # Force the actual menu canvas to a narrow width even on a desktop-sized host window.
    var full: Vector2 = game.ui.overlay.size
    game.ui.overlay.size = COMPACT
    for appearance: String in ["light", "dark"]:
        U.apply_theme(appearance)
        await _settle()
        picker = _find("SettingsCategory") as OptionButton
        check(picker and picker.is_visible_in_tree() and not _shown("MenuSidebar") and not _shown("MenuRail")
            and Rect2(Vector2.ZERO, COMPACT).grow(1).encloses(_rect("OptionsPage"))
            and _picker_items(picker) == expected_titles,
            "Compact Settings keeps its destinations in the picker in " + appearance)
    if picker:
        picker.grab_focus()
        await keyboard(KEY_ENTER)
        var popup := picker.get_popup()
        if popup.visible:
            popup.set_focused_item(expected.find("integrations"))
            await keyboard(KEY_ENTER)
            await _settle()
        check(game.mode == "settings" and game.args.get("category") == "integrations",
            "The compact picker opens the keyboard-selected destination")
    game.ui.overlay.size = full
    game.close_all()
    await _settle()


func _hud(saved_pins: Dictionary) -> void:
    var top := _rect("HudTop")
    var bottom := _rect("HudBottom")
    var view := Rect2(Vector2.ZERO, game.ui.play.size)
    check(view.encloses(top) and view.encloses(bottom) and top.get_center().x < view.get_center().x
        and top.position.x < _stock_top.position.x and bottom.position.x < _stock_bottom.position.x
        and absf(bottom.get_center().x - game.ui.composed_shortcut_space(false).get_center().x) <= U.px(U.LG),
        "The theme places the top shortcuts on the left and centers the bottom shortcuts in their available area")
    var watch: Button = game.ui.shortcuts.button_for("watch")
    check(watch and watch.is_visible_in_tree() and watch.text == "Watch" and watch.accessibility_name.begins_with("Watch"),
        "A bundled plugin's HUD shortcut displays its themed caption and meaningful accessible name")
    if watch:
        await _press("Hud_watch")
        check(game.mode == "watch", "The moved Watch shortcut still opens the plugin")
        game.close_all()
    check(db.settings.hud_shortcuts == saved_pins, "Applying the theme does not rewrite the profile's pinned shortcuts")
    await _settle()


func _shared_controls(folder: String) -> void:
    var path := folder.path_join("guest.zip")
    var manifest := {"api": Package.API, "min_game_version": "0.1.0-beta", "id": GUEST, "name": "Interface QA guest", "version": "1.0.0",
        "wasm": "guest.wasm", "commands": [{"id": "status", "name": "Report status"}]}
    if not _write_zip(path, manifest, {"guest.wasm": GUEST_WASM.hex_decode()}):
        check(false, "Create a command and HUD status test guest")
        return
    var issue: String = game.plugins.install_package(path)
    if issue.is_empty(): issue = game.plugins.set_enabled(GUEST, true)
    check(issue.is_empty(), "Enable the real Wasm add-on fixture. " + issue)
    if not issue.is_empty(): return
    var status := await _status()
    check(status and status.text == "Interface QA", "The approved guest supplies a host-rendered HUD status")
    game.open("plugins", {"query": "Interface QA guest"})
    await _settle()
    await _press("Plugin_" + GUEST.validate_node_name())
    var command_id := "AddonAction_" + (GUEST + ":status").validate_node_name()
    var command := _find(command_id) as Button
    var remove_button := _find("RemovePlugin") as Button
    if not command or not remove_button:
        check(false, "Show the guest command and the native remove action together")
        return
    command.grab_focus()
    var guest_hover := command.get_theme_stylebox("hover") as StyleBoxFlat
    for appearance: String in ["light", "dark"]:
        U.apply_theme(appearance)
        await _settle()
        var face := remove_button.get_theme_stylebox("normal") as StyleBoxFlat
        var guest_face := command.get_theme_stylebox("normal") as StyleBoxFlat
        check(face and face.bg_color == U.background(U.DANGER_FILL) and guest_face
            and guest_face.bg_color == U.background("plugins." + GUEST + ".mint"),
            "The native and guest buttons use the theme's Paint roles in " + appearance)
        var native_hover := remove_button.get_theme_stylebox("hover") as StyleBoxFlat
        var accent := U.Palette.resolve("button_focus","border")
        check(guest_hover and command.get_theme_stylebox("hover") == guest_hover
            and guest_hover.border_width_top == U.px(U.RULE) and guest_hover.border_color == accent
            and native_hover and native_hover.border_color == accent,
            "The same hover recipe outlines existing native and third-party commands in " + appearance)
        check(command.has_focus() and _find(command_id) == command and
            command.get_theme_font("font").get_font_name() != _stock_body and
            command.get_theme_font("font").get_font_name() == U.font().get_font_name() and
            remove_button.get_theme_font("font").get_font_name() == U.font().get_font_name() and
            (not status or status.get_theme_font("font").get_font_name() == U.font().get_font_name()),
            "The live command, native action and guest status take the body font and preserve focus in " + appearance)
        var picker := _find("SettingsCategory") as OptionButton
        check(picker and picker.get_theme_font("font").get_font_name() == U.heading_font().get_font_name()
            and U.heading_font().get_font_name() != _stock_heading,
            "A real menu heading uses the supplied heading font in " + appearance)
        var close: String = _manifest.host_theme.interface.icons.close
        var svg := U.Ink.svg("close", Color.WHITE)
        check(U.Interface.icon("close") == close and U.Interface.icon("nonexistent_optional_symbol").is_empty()
            and svg != _stock_icon and svg.contains(close), "Named Ink uses the supplied path and falls back for absent icons")

    var themed_focus: int = _manifest.host_theme.metrics.line_focus
    var themed_fill := U.background(U.DANGER_FILL)
    check(themed_focus != _stock_focus and _focus_width(command) == themed_focus
        and _focus_width(remove_button) == themed_focus,
        "The real native and guest focus rings use the supplied Paint metric")
    var patch := "\n[ui.metrics]\nline_focus = %d\n\n[ui.palette.shared]\ndanger_fill = \"#%s\"\n" % [_stock_focus, LOCAL_PAINT.to_html(false)] + \
        "\n[desktop.windows]\ntitle_height_px = 30.0\n"
    patch += """
[ui.interface.components.button.states.hover]
border = "soft"
"""
    if _write_config(patch):
        await _wait_for_paint(remove_button, _stock_focus, LOCAL_PAINT)
        check(_focus_width(command) == _stock_focus and _focus_width(remove_button) == _stock_focus and
            _button_fill(remove_button) == LOCAL_PAINT and U.Interface.active_id() == THEME,
            "Live local TOML takes priority over the installed metric and color")
        check(WindowAppearance.settings().get("title_height_px") == 30.0,
            "An explicit local title-bar dimension takes priority over the package's physical pixels")
        check(command.get_theme_stylebox("hover") == guest_hover and
            guest_hover.border_color == U.Palette.resolve(U.SOFT,"border") and command.has_focus(),
            "A local component override updates the existing focused command without dispatching it")
    else:
        check(false, "Write the live local override")
    if _write_config():
        await _wait_for_paint(remove_button, themed_focus, themed_fill)
        check(_focus_width(command) == themed_focus and _focus_width(remove_button) == themed_focus and
            _button_fill(remove_button) == themed_fill,
            "Removing local overrides restores the approved theme on the existing controls")
        check(guest_hover.border_color == U.Palette.resolve("button_focus","border"),
            "Removing the local component override restores the packaged hover color")
    else:
        check(false, "Clear the live local override")
    await _suspend_theme(command, remove_button)
    # Let the real command prove it can publish a fresh response under the theme.
    game.plugins._clear_status(GUEST)
    await _press(command_id)
    status = await _status()
    check(status and status.text == "Interface QA", "The shared guest action still runs its Wasm command")


func _suspend_theme(command: Button, native_button: Button) -> void:
    var themed_icon := native_button.icon
    var themed_body := command.get_theme_font("font").get_font_name()
    if not _write_config("\n[ui.interface]\nallow_theme_packages = false\n"):
        check(false, "Save the local theme suspension switch")
        return
    await _wait_for_interface("")
    check(_entry(THEME).enabled and _entry(GUEST).active and _stock_interface()
        and command.has_focus() and command.get_theme_font("font").get_font_name() == _stock_body
        and _focus_width(command) == _stock_focus and native_button.icon != themed_icon and _window_matches(_stock_window),
        "The local switch restores existing controls and keeps approval and guest focus")
    if not _write_config():
        check(false, "Clear the local theme suspension switch")
        return
    await _wait_for_interface(THEME)
    check(_entry(THEME).active and U.Interface.active_id() == THEME and command.has_focus()
        and command.get_theme_font("font").get_font_name() == themed_body and native_button.icon != null
        and U.Ink.svg("close", Color.WHITE) != _stock_icon,
        "Clearing the local switch restores the approved interface on the existing controls")


func _reject_replacements(folder: String) -> void:
    var digest: String = game.plugins.installed_package_digest(THEME)
    var cases := ["schema version", "font path", "missing font", "invalid font contents", "icon markup", "layout mode",
        "unbounded window size", "untyped component metric", "component command", "guest code", "unsupported archive file"]
    var path := folder.path_join("rejected.zip")
    for reason: String in cases:
        var manifest := _manifest.duplicate(true)
        var assets := _archive.duplicate()
        manifest.version = "1.1.1"
        var interface: Dictionary = manifest.host_theme.interface
        match reason:
            "schema version": interface.version = 2
            "font path": interface.fonts.body = "../external.ttf"
            "missing font": interface.fonts.body = "fonts/absent.ttf"
            "invalid font contents": assets[interface.fonts.body] = "Expected font data".to_utf8_buffer()
            "icon markup": interface.icons.close = "<path d='M0 0'/>"
            "layout mode": interface.layout.menu.anchor = "floating"
            "unbounded window size": interface.layout.window = {"title_height_px": 400.0}
            "untyped component metric": interface.components.button.padding_x = "line_focus"
            "component command": interface.components.button.states.hover.action = "quit"
            "guest code":
                manifest.wasm = "guest.wasm"
                assets["guest.wasm"] = GUEST_WASM.hex_decode()
            "unsupported archive file": assets["example.gd"] = "# unexpected file".to_utf8_buffer()
        var written := _write_zip(path, manifest, assets)
        var issue: String = game.plugins.install_package(path) if written else ""
        check(written and not issue.is_empty() and _entry(THEME).active and U.Interface.active_id() == THEME
            and game.plugins.installed_package_digest(THEME) == digest,
            "Reject an invalid replacement with %s and keep the approved package" % reason)


func _restore_stock(package_path: String) -> void:
    game.open("settings", {"category": "integrations"})
    await _press("OpenPlugins")
    await _press(_plugin_button(THEME))
    await _press("TogglePlugin")
    check(not _entry(THEME).active and _stock_interface() and U.px(U.FOCUS) == _stock_focus,
        "Disabling through Plugins restores the stock fonts, glyph and metric")
    await _press("MenuBack")
    var search := _find("DirectorySearch") as LineEdit
    if search:
        search.grab_focus()
        game.ui.shortcuts.rebuild()
        await process_frame
    check(search and search.has_focus(), "A HUD rebuild leaves focus on the plugin search input")
    await _press("MenuBack")
    check(_rect("OptionsPage").is_equal_approx(_stock_sheet) and _shown("MenuRibbon"),
        "Stock position and menu chrome return when the theme is disabled")
    await _press("OpenPlugins")
    await _press(_plugin_button(THEME))
    await _press("TogglePlugin")
    check(U.Interface.active_id() == THEME, "Re-enabling restores the interface")
    await _press("RemovePlugin")
    await _press("ConfirmPluginRemoval")
    check(_entry(THEME).is_empty() and _stock_interface(), "Confirming package removal restores stock again")
    check(game.plugins.install_package(package_path).is_empty() and not _entry(THEME).enabled and _stock_interface(),
        "Installing the removed ZIP again waits for a new approval")

    var paint := Packages.PAINT
    var issue: String = game.plugins.install_package(Packages.PAINT_ZIP)
    if issue.is_empty(): issue = game.plugins.set_enabled(paint, true)
    U.apply_theme("dark")
    check(issue.is_empty() and _entry(paint).active and _stock_interface()
        and U.px(U.CAPTION) == 15 and U.background(U.ACTIVE) == Color("483870"),
        "The metrics fixture supplies Paint colors and metrics with stock fonts and layout")
    if _entry(paint).active: game.plugins.set_enabled(paint, false)
    game.open("settings", {"category": "environment"})
    await _settle()
    var sky := _choice_art("lighting0")
    var weather := _choice_art("weather2")
    check(sky and sky.resource_path.ends_with("/day.svg") and weather and weather.resource_path.ends_with("/snow.svg"),
        "Removing an interface restores the stock island illustrations")


func _choice_art(name: String) -> Texture2D:
    var button := _find(name)
    var art := button.find_child("ChoiceArt", true, false) as TextureRect if button else null
    return art.texture if art else null


func _gnome_ui() -> void:
    var id := SampleAddons.GNOME_UI
    var samples := SampleAddons.new()
    check(samples.attach(game).is_empty(), "Connect the GNOME UI sample to Install from ZIP")
    game.close_all()
    game.open("settings", {"category": "integrations"})
    for control: String in ["OpenPlugins", "InstallPlugin", "InstallGnomeUiZip", _plugin_button(id)]:
        if not await _press(control):
            samples.detach()
            return
    check(_entry(id).get("has_interface", false) and not _entry(id).get("enabled", true),
        "GNOME UI installs with its appearance permission pending")
    var badge := _find("PluginBadge") as TextureRect
    check(badge and badge.texture is ImageTexture and badge.texture.get_size() == Vector2(128,128),
        "The host shows the packaged GNOME UI badge before the theme is approved")
    await _press("TogglePlugin")
    check(U.Interface.active_id() == id and U.font().get_font_name() == "Adwaita Sans",
        "Approval applies the original Adwaita Sans to existing Paint controls")
    var close := U.Ink.svg("close", Color.WHITE)
    var island := U.Ink.svg("island", Color.WHITE)
    check(close.contains('viewBox="0 0 16 16"') and close.contains('stroke="none"')
        and island.contains('viewBox="0 0 24 24"') and island.contains('stroke="#ffffff"'),
        "Filled 16-unit symbols coexist with stock stroke fallback")
    game.open("settings", {"category": "graphics"})
    await _settle()
    var sidebar := _rect("MenuSidebar")
    var sheet_rect := _rect("OptionsPage")
    var card := _rect("PreferencesCard")
    check(_shown("SettingsSidebarHeader") and _shown("SettingsPageTitle") and not _shown("SettingsCategory")
        and absf(sidebar.position.y - sheet_rect.position.y) <= 2 * U.px(U.RULE)
        and absf(sidebar.end.y - sheet_rect.end.y) <= 2 * U.px(U.RULE),
        "Wide GNOME Settings has a full-height sidebar and independent headers")
    check(absf(card.size.x - U.px(U.PREFERENCES_WIDTH)) <= 2 * U.px(U.RULE)
        and absf(card.get_center().x - ((sidebar.end.x + sheet_rect.end.x) * .5)) <= 2 * U.px(U.RULE)
        and _shown("QualityPreset"), "Graphics controls use a centered boxed list with a quality dropdown")
    var starts := {"Graphics":"Connectivity", "Environment":"Controls", "System":"Agents"}
    for category: String in starts:
        var divider := "SettingsDivider" + category
        var preceding := _rect("Settings" + starts[category])
        var next := _rect("Settings" + category)
        check(_shown(divider) and preceding.end.y <= _rect(divider).position.y
            and _rect(divider).end.y <= next.position.y, "Settings separates the group starting at " + category)
    await keyboard(KEY_F,true)
    var search := _find("SettingsSearch") as LineEdit
    check(search and search.has_focus(), "Ctrl+F focuses the GNOME Settings sidebar search")
    if search and search.has_focus():
        search.text = "audio"
        search.text_changed.emit(search.text)
        check(_shown("SettingsAudio") and not _shown("SettingsGraphics")
            and starts.keys().all(func(key: String): return not _shown("SettingsDivider" + key)),
            "Search filters categories and hides dividers around an isolated result")
        await keyboard(KEY_ENTER)
        check(_shown("SettingsGraphics") and not _shown("SettingsSearch") and game.args.category == "audio",
            "Enter opens the matching category and clears the sidebar filter")
    await _press("SettingsGraphics")
    await _press("SettingsMenu")
    var sidebar_menu := game.ui.screen.find_child("SettingsMainMenu",true,false) as PopupMenu
    check(sidebar_menu and sidebar_menu.visible and sidebar_menu.item_count == 3, "The sidebar menu opens its Settings actions")
    if sidebar_menu:
        sidebar_menu.hide()
        sidebar_menu.id_pressed.emit(2)
        await _settle()
        var about := game.ui.screen.find_child("AboutPuffinBay",true,false) as PopupPanel
        check(about and about.visible, "About opens the game's version dialog")
        if about: about.hide()
    await _settle()
    var toggle := _find("fps") as Button
    var thumb := toggle.get_node_or_null("Thumb") as Control if toggle else null
    check(toggle and thumb and toggle.text.is_empty() and toggle.accessibility_name == "Show frame rate · Off"
        and toggle.size.is_equal_approx(Vector2(U.px(U.TOGGLE), U.px(U.TOGGLE_HEIGHT)))
        and thumb.size.is_equal_approx(Vector2.ONE * U.px(U.TOGGLE_THUMB)),
        "A compact switch keeps its accessible Off label and the Adwaita track and thumb sizes")
    await _press("fps")
    check(toggle and toggle.text.is_empty() and toggle.accessibility_name == "Show frame rate · On",
        "The compact switch still commits and announces its changed value")
    var window := FlatWindow.new()
    root.add_child(window)
    window.setup_preview(game.monitors)
    window._resize_ok = true
    var area := Rect2(20,80,210,140)
    var region := Rect2i(0,0,210,93)
    var texture := ImageTexture.create_from_image(Image.create_empty(210,93,false,Image.FORMAT_RGBA8))
    window.present_preview(area,texture,region,"App preview",WindowAppearance.settings())
    var close_button := window._close
    var maximize := window._maximize
    check(window._header == 47. and close_button.size == Vector2(34,34) and close_button.scale == Vector2.ONE
        and is_equal_approx(close_button.position.x - maximize.position.x - maximize.size.x,3.)
        and close_button.get_theme_constant("icon_max_width") == 16,
        "The shared title bar preserves Adwaita target size, gap and icon size on narrow windows")
    check(close_button.icon == U.glyph_texture("close",U.color(&"adwaita.ink"))
        and maximize.icon == U.glyph_texture("window_maximize",U.color(&"adwaita.ink"))
        and U.Interface.icon("window_minimize") == "m4 10.0078h8v1.98828h-8z",
        "The title bar uses the original Adwaita window symbols")
    if not window._managed():
        window._restore[window.id] = {}
        window._refresh_maximize_button()
        check(maximize.icon == U.glyph_texture("window_restore",U.color(&"adwaita.ink"))
            and maximize.accessibility_name == "Restore window", "The restored-size action has its own symbol and name")
    for appearance: String in ["light", "dark"]:
        U.apply_theme(appearance)
        await _settle()
        var dropdown := _find("FrameLimit") as OptionButton
        var normal := dropdown.get_theme_stylebox("normal") as StyleBoxFlat if dropdown else null
        var hover := dropdown.get_theme_stylebox("hover") as StyleBoxFlat if dropdown else null
        var sheet := _find("OptionsPage") as PanelContainer
        var surface := sheet.get_theme_stylebox("panel") as StyleBoxFlat if sheet else null
        var card_panel := _find("PreferencesCard") as PanelContainer
        var card_surface := card_panel.get_theme_stylebox("panel") as StyleBoxFlat if card_panel else null
        var divider := card_panel.find_child("PreferencesRowDivider",true,false) as Panel if card_panel else null
        var divider_surface := divider.get_theme_stylebox("panel") as StyleBoxFlat if divider else null
        check(surface and surface.bg_color == Color("fafafb" if appearance == "light" else "222226")
            and sheet.size.is_equal_approx(Vector2(U.px(U.BOOK_WIDE_WIDTH), U.px(U.BOOK_HEIGHT))),
            "Settings uses GNOME's window palette and default dimensions in " + appearance)
        check(card_surface and card_surface.border_blend and is_equal_approx(card_surface.border_color.a,1.)
            and card_surface.shadow_size == U.px(U.XS) and card_surface.shadow_offset.y == U.px(U.HAIR),
            "Preference groups keep a smooth outline and soft shadow in " + appearance)
        check(divider_surface and divider_surface.bg_color == U.color(U.CARD_OUTLINE),
            "The row divider uses the Adwaita card shade in " + appearance)
        check(normal and hover and normal.corner_radius_top_left == 9 and normal.border_width_top == 0
            and normal.bg_color == Color("00000614" if appearance == "light" else "ffffff1a")
            and hover.bg_color == Color("0000061f" if appearance == "light" else "ffffff26"),
            "Dropdown normal and hover fills use the Adwaita overlays in " + appearance)
        var face := close_button.get_theme_stylebox("normal") as StyleBoxFlat
        var highlight := close_button.get_theme_stylebox("hover") as StyleBoxFlat
        var pressed := close_button.get_theme_stylebox("hover_pressed") as StyleBoxFlat
        check(face.corner_radius_top_left == 12 and face.expand_margin_left == -5.
            and face.bg_color == U.color(&"adwaita.button")
            and highlight.bg_color == U.color(&"adwaita.button_hover")
            and pressed.bg_color == U.color(&"adwaita.button_active")
            and close_button.get_theme_constant("icon_max_width") == 16,
            "The close button keeps its circular face and neutral states in " + appearance)
    var full: Vector2 = game.ui.overlay.size
    game.ui.overlay.size = Vector2(U.px(U.PREFERENCES_BREAKPOINT),COMPACT.y)
    await _settle()
    var compact_items := _picker_items(_find("SettingsCategory") as OptionButton)
    check(not _shown("MenuSidebar") and _shown("SettingsCategory")
        and compact_items == ["Connectivity", "Display & graphics", "Audio", "Appearance", "Desktop & HUD",
            "Controls", "Environment", "Integrations", "Agent characters", "System"],
        "The compact category picker keeps the same order as the grouped sidebar")
    game.ui.overlay.size = full
    check(game.plugins.set_enabled(id, false).is_empty() and _stock_interface(),
        "Disabling GNOME UI restores stock typography and symbols")
    await _settle()
    window.present_preview(area,texture,region,"App preview",WindowAppearance.settings())
    var stock_hover := close_button.get_theme_stylebox("hover") as StyleBoxFlat
    check(stock_hover.bg_color == U.color(&"desktop.window_close_hover") and stock_hover.expand_margin_left == -2.,
        "Disabling GNOME UI restores the stock window controls on the existing window")
    window.queue_free()
    toggle = _find("fps") as Button
    check(toggle and toggle.text == "On", "Disabling GNOME UI restores visible switch text and retains its saved state")
    check(game.plugins.remove_plugin(id).is_empty(), "Remove the GNOME UI package from the isolated profile")
    samples.detach()


func _optional_ids(folder: String) -> void:
    var manifest := {"api": Package.API, "min_game_version": "0.1.0-beta", "id": FORWARD, "name": "Optional interface IDs", "version": "1.0.0",
        "host_theme": {"metrics": {"future_tab_inset": 28},
            "interface": {"version": 1, "components": {"future_tool": {"radius": "radius_future"}},
                "layout": {"menus": {"settings": ["future_tools", "system"],
                    "hud_top": ["future_pin", "devices"]}}}}}
    var path := folder.path_join("optional-interface.zip")
    if not _write_zip(path, manifest, {}):
        check(false, "Create an interface ZIP with optional IDs and a future metric")
        return
    var issue: String = game.plugins.install_package(path)
    if issue.is_empty(): issue = game.plugins.set_enabled(FORWARD, true)
    check(issue.is_empty() and U.Interface.active_id() == FORWARD and U.px(U.FOCUS) == _stock_focus,
        "An unknown optional Paint metric leaves stock metrics available. " + issue)
    if not issue.is_empty(): return
    game.close_all()
    game.open("settings", {"category": "environment"})
    await _settle()
    var picker := _find("SettingsCategory") as OptionButton
    check(picker and picker.get_item_text(0) == "System" and picker.item_count == Settings.CATEGORIES.size()
        and picker.get_item_text(picker.selected) == "Environment",
        "A future destination can be absent while known priorities and the active route still work")
    check(U.Interface.ordered("hud_top", ["watch", "bag", "devices"]) == ["devices", "watch", "bag"]
        and U.Interface.ordered("hud_top", ["watch", "bag", "future_pin", "devices"]) == ["future_pin", "devices", "watch", "bag"],
        "An optional HUD ID takes its requested place only when the host supplies it")


func _stock_interface() -> bool:
    return U.Interface.layout("menu").is_empty() and U.Interface.layout("hud").is_empty() and \
        U.Interface.icon("close").is_empty() and U.Ink.svg("close", Color.WHITE) == _stock_icon and \
        U.font().get_font_name() == _stock_body and U.heading_font().get_font_name() == _stock_heading


func _window_matches(expected: Dictionary) -> bool:
    var settings := WindowAppearance.settings()
    return expected.keys().all(func(key): return settings.get(key) == expected[key])


func _focus_width(button: Button) -> int:
    var focus := button.get_theme_stylebox("focus") as StyleBoxFlat
    return focus.border_width_top if focus else 0


func _button_fill(button: Button) -> Color:
    var face := button.get_theme_stylebox("normal") as StyleBoxFlat
    return face.bg_color if face else Color.TRANSPARENT


func _wait_for_paint(button: Button, width: int, fill: Color) -> void:
    var deadline := Time.get_ticks_msec() + 6000
    while is_instance_valid(button) and (_focus_width(button) != width or _button_fill(button) != fill) \
            and Time.get_ticks_msec() < deadline:
        await create_timer(.05).timeout


func _wait_for_interface(id: String) -> void:
    var deadline := Time.get_ticks_msec() + 6000
    while U.Interface.active_id() != id and Time.get_ticks_msec() < deadline:
        await create_timer(.05).timeout


func _status() -> Label:
    var deadline := Time.get_ticks_msec() + 3000
    while not game.plugins._status_labels.has(GUEST) and Time.get_ticks_msec() < deadline:
        await process_frame
    return game.plugins._status_labels.get(GUEST)


func _entry(id: String) -> Dictionary:
    for entry: Dictionary in game.plugins.list_plugins():
        if entry.id == id: return entry
    return {}


func _plugin_button(id: String) -> String:
    return "Plugin_" + id.validate_node_name()


func _find(id: String) -> Control:
    return game.ui.screen.find_child(id, true, false) as Control


func _shown(id: String) -> bool:
    var node := _find(id)
    return node != null and node.is_visible_in_tree()


func _rect(id: String) -> Rect2:
    var node := _find(id)
    return node.get_global_rect() if node else Rect2()


func _picker_items(picker: OptionButton) -> Array:
    var items := []
    if picker:
        for i in picker.item_count: items.append(picker.get_item_text(i))
    return items


func _prioritized(wanted: Array, available: Array) -> Array:
    return wanted.filter(func(id): return id in available) + available.filter(func(id): return id not in wanted)


func _press(id: String) -> bool:
    await _settle()
    var node := _find(id)
    if not node or not node.is_visible_in_tree():
        check(false, "Show " + id)
        return false
    var target := node
    var ancestor := node.get_parent()
    while ancestor:
        if ancestor is ScrollContainer:
            ancestor.ensure_control_visible(target)
            target = ancestor
        ancestor = ancestor.get_parent()
    await process_frame
    await click(node)
    await _settle()
    return true


func _settle() -> void:
    for frame in 3: await process_frame


func _write_config(extra := "") -> bool:
    var file := FileAccess.open(_config_path, FileAccess.WRITE)
    return file != null and file.store_string(QA_CONFIG + extra)


func _write_sample(package_path: String) -> bool:
    var zip := ZIPReader.new()
    if zip.open(SampleAddons.ARCHIVES[SampleAddons.NEUTRAL_UI].path) != OK: return false
    var decoded: Variant = JSON.parse_string(zip.read_file("plugin.json").get_string_from_utf8())
    for path: String in zip.get_files():
        if path != "plugin.json" and not path.ends_with("/"): _archive[path] = zip.read_file(path)
    zip.close()
    if not decoded is Dictionary or not decoded.has("host_theme") or not decoded.host_theme.has("interface"):
        return false
    _manifest = decoded
    _manifest.id = THEME
    _manifest.name = "Interface QA theme"
    var interface: Dictionary = _manifest.host_theme.interface
    interface.layout.menus = {"settings": ["appearance", "environment", "hud", "desktop", "system"]}
    interface.layout.hud.top_anchor = "top_left"
    interface.layout.hud.labels = true
    interface.icons.close = "M5 6L19 18M19 6L5 18"
    interface.icons.trash = "M4 7h16M9 4h6m-9 3 1 13h10l1-13"
    interface.components.button = {"states": {"hover": {"border": "button_focus", "border_width": "line_rule"}}}
    interface.components["button.primary"].states.hover.erase("border")
    interface.components["button.danger"].states.hover.erase("border")
    return _write_zip(package_path, _manifest, _archive)


func _write_zip(path: String, manifest: Dictionary, assets: Dictionary) -> bool:
    var zip := ZIPPacker.new()
    if zip.open(path) != OK: return false
    var files := assets.duplicate()
    files["plugin.json"] = JSON.stringify(manifest).to_utf8_buffer()
    for name: String in files:
        if zip.start_file(name) != OK or zip.write_file(files[name]) != OK or zip.close_file() != OK:
            zip.close()
            return false
    return zip.close() == OK
