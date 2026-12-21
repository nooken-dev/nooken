extends "res://qa/ui_test.gd"
## Check the shelf with real island audio, independent of the Linux apps.
const U := preload("res://ui/paint.gd")
var dock

func until(condition: Callable) -> bool:
    var deadline := Time.get_ticks_msec()+6000
    while not condition.call() and Time.get_ticks_msec()<deadline:
        await process_frame
    return condition.call()

func control(which: String) -> Button:
    return dock.find_child(which,true,false) as Button

func tap(which: String) -> bool:
    var found := await until(func(): return dock.bar and dock.bar.phase == 0. and control(which) and control(which).is_visible_in_tree())
    check(found, "Visible "+which)
    if found:
        await process_frame
        await click(control(which))
        await create_timer(.42).timeout
    return found

func _contrast(first: Color, second: Color) -> float:
    var a := first.srgb_to_linear().get_luminance()
    var b := second.srgb_to_linear().get_luminance()
    return (maxf(a,b)+.05)/(minf(a,b)+.05)

func _check_sound_colors(active: bool, theme: String) -> void:
    var button := control("SoundSources")
    if not button:
        check(false,"Visible sound indicator in " + theme)
        return
    var shelf: Color = dock.bar.get_theme_stylebox("panel").bg_color
    var ink := button.get_theme_color("font_color")
    var lowest := INF
    for state in ["normal","hover","pressed","hover_pressed"]:
        var fill: Color = button.get_theme_stylebox(state).bg_color
        lowest = minf(lowest,_contrast(ink,shelf.blend(fill)))
    var status := "Playing" if active else "Paused"
    check(lowest >= 4.5,"%s equalizer stays legible in %s at %.1f to 1 contrast" % [status,theme,lowest])
    if active:
        var fill: Color = button.get_theme_stylebox("normal").bg_color
        check(_contrast(shelf,fill) >= 3.,"The active gold control stands out against the " + theme + " dock")

func _check_palette_reload() -> void:
    var config = game.game_config
    var path: String = game.qa_path.path_join("dock-colors.toml")
    var file := FileAccess.open(path,FileAccess.WRITE)
    if not file:
        check(false,"Write the isolated dock palette")
        return
    file.store_string('[ui.palette]\ngold = "#e6aa63"\ngold_ink = "#292018"\n')
    file.close()
    config.paths.append(path)
    var button := control("SoundSources")
    check(await until(func():
        return (button.get_theme_stylebox("normal").bg_color == Color("e6aa63") and
            button.get_theme_color("font_color") == Color("292018"))),"The open equalizer follows live palette overrides")
    DirAccess.remove_absolute(path)
    check(await until(func(): return button.get_theme_stylebox("normal").bg_color == U.background(U.GOLD)),
        "Removing the override restores the Dark gold fill")

func exercise():
    await boot()
    dock = game.monitors.workspace.dock
    var radio = game.plugins.plugin("puffin.phone").radio.deck
    check(await until(func(): return radio.ready() and not radio.quiet()), "Island radio is playing")
    if not await tap("SoundSources"):
        await done()
        return
    check(dock.menu and dock.menu.name=="SoundMenu", "Open the sound list from the clock")
    var options = game.modules.options
    options.set_theme_index(1)
    _check_sound_colors(true,"Light")
    options.set_theme_index(0)
    _check_sound_colors(true,"Dark")
    await _check_palette_reload()
    if DisplayServer.get_name()!="headless": await capture("sound-radio")
    if await tap("SoundPause"):
        check(radio.paused and db.settings.radio_paused, "Pause the radio and save the preference")
        _check_sound_colors(false,"Dark")
        options.set_theme_index(1)
        _check_sound_colors(false,"Light")
        options.set_theme_index(0)
    if await tap("SoundPause"):
        check(not radio.quiet(), "Resume without dismissing the sound list")
    if await tap("SoundJump"):
        check(game.mode=="tuner", "Jump to the radio")
    game.close_all()
    radio.paused = true
    check(await until(func(): return not dock.visible), "Quiet island has no sound indicator")
    var media = game.modules.media
    game.equip("gift_record")
    game.use("wireless")
    check(await until(func(): return media.ready() and not media.waiting()), "Record starts")
    game.close_all()
    if await tap("SoundSources"):
        if await tap("SoundPause"):
            check(await until(func(): return media.native("status").get("paused",false)), "Record pauses at the decoder")
        if await tap("SoundJump"):
            check(game.mode=="media" and media.waiting(), "Opening a paused record preserves its place")
    media.stop()
    game.close_all()
    check(await until(func(): return not dock.visible), "Stopping the last source clears the indicator")
    await done()
