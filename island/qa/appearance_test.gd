extends "res://qa/ui_test.gd"
## Use an isolated profile, then run again with --verify-light to check startup.
const U := preload("res://ui/paint.gd")
const Actions := preload("res://desktop/agent_game.gd")


func _background(control: Control, item := "panel") -> Color:
    return control.get_theme_stylebox(item).bg_color


func _check_work_hover(dark: bool) -> void:
    var work: Button = game.ui.corner_btn
    var style: StyleBoxFlat = work.get_theme_stylebox("hover")
    var fill := style.bg_color
    var label: Label = game.ui.corner
    var ink := label.get_theme_color("font_color").srgb_to_linear().get_luminance()
    var luminance := fill.srgb_to_linear().get_luminance()
    var contrast := (maxf(ink,luminance)+.05)/(minf(ink,luminance)+.05)
    check(fill != _background(work,"normal") and contrast >= 4.5,"Work hover keeps its label readable")
    if not dark:
        check(fill == U.background(U.Palette.SHORTCUT_HOVER),"Light keeps the warm Work hover")
        return
    var edge := style.border_color.srgb_to_linear().get_luminance()
    check(fill.b > fill.r and fill.g > fill.r and (edge+.05)/(luminance+.05) >= 3.,
        "Dark Work hover has a cool fill and a visible outline")


func _check_config(patch: String) -> void:
    var config := FileAccess.open(patch,FileAccess.WRITE)
    if not config:
        check(false,"Write the isolated appearance override")
        return
    config.store_string('[profile]\noverride_saved_preferences = true\n[preferences.display]\napp_theme = "dark"\n[ui.palette]\npaper = "#263852"\n')
    config.close()
    var paper := Color("263852")
    for i in 80:
        if U.Palette.dark and U.background(U.PAPER) == paper: break
        await create_timer(.05).timeout
    var page: PanelContainer = game.ui.overlay.find_child("OptionsPage",true,false)
    check(U.Palette.dark and _background(page) == paper and db.settings.get("app_theme") == "light",
        "The file override sets the live mode and custom color while preserving the saved choice")
    DirAccess.remove_absolute(patch)
    for i in 80:
        if not U.Palette.dark: break
        await create_timer(.05).timeout
    check(not U.Palette.dark and _background(page) == U.background(U.PAPER),
        "Removing the file override restores the saved appearance on the open panel")


func exercise() -> void:
    var directory := OS.get_environment("PUFFIN_QA_PROFILES")
    if not directory.is_absolute_path():
        quit(2)
        return
    OUT = directory + "/"
    var patch := directory.path_join("appearance.local.toml")
    OS.set_environment("PUFFIN_GAME_CONFIG",patch)
    await boot(directory.path_join("appearance"))
    var restored := "--verify-light" in OS.get_cmdline_user_args()
    var hud: Button = game.ui.phone_btn
    check(U.Palette.dark != restored and _background(hud,"normal") == U.background(U.PAPER),
        "The HUD uses the saved appearance on its first frame")
    if restored:
        check(db.settings.get("app_theme") == "light","Light survives a restart")
        await done()
        return

    _check_work_hover(true)
    if DisplayServer.get_name() != "headless":
        var motion := InputEventMouseMotion.new()
        motion.position = game.ui.corner_btn.get_global_rect().get_center()
        motion.global_position = motion.position
        root.push_input(motion,true)
        await capture("work-hover-dark")
    var island_light: String = game.wall_clock_mode
    game.open("settings",{"category":"appearance"})
    await process_frame
    var page: PanelContainer = game.ui.overlay.find_child("OptionsPage",true,false)
    var light: Button = page.find_child("app_theme1",true,false)
    var dark: Button = page.find_child("app_theme0",true,false)
    var system: Button = page.find_child("app_theme2",true,false)
    if DisplayServer.get_name() != "headless": await capture("settings-dark")

    light.pressed.emit()
    check(_background(page) == U.background(U.PAPER) and _background(hud,"normal") == U.background(U.PAPER),
        "Light repaints the open Settings panel and the existing HUD")
    _check_work_hover(false)
    var input := U.input(page,"Search","keep this text")
    dark.pressed.emit()
    check(input.text == "keep this text" and input.get_theme_color("font_color") == U.foreground(U.INK),
        "Open controls retain their state and receive new text colors")
    input.queue_free()

    system.pressed.emit()
    check(U.Palette.dark == DisplayServer.is_dark_mode() and db.settings.get("app_theme") == "system",
        "Default uses the desktop preference")
    var result := Actions.call_tool(game,"puffin_set_graphics",{"app_theme":"Light"})
    check(result.get("app_theme") == "Light" and not U.Palette.dark and db.prefs("settings").get("app_theme") == "light",
        "The existing graphics command applies and saves the same theme")
    check(game.wall_clock_mode == island_light,"Appearance switches independently of island lighting")
    await _check_config(patch)
    if DisplayServer.get_name() != "headless": await capture("settings-light")
    await done()
