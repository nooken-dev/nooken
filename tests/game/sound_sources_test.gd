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

# The shelf is transparent. Each group paints the surface behind its controls.
func _sound_plate(button: Button) -> StyleBoxFlat:
    var group := button.find_parent("DockGroup*") as PanelContainer if button else null
    var plate := group.get_theme_stylebox("panel") as StyleBoxFlat if group else null
    if not plate: check(false,"Sound indicator has a painted dock group")
    return plate

func _check_sound_colors(active: bool, theme: String) -> void:
    var button := control("SoundSources")
    var plate := _sound_plate(button)
    if not plate: return
    var shelf := plate.bg_color
    var ink := button.get_theme_color("font_color")
    var lowest := INF
    for state in ["normal","hover","pressed","hover_pressed"]:
        var fill: Color = button.get_theme_stylebox(state).bg_color
        # Paint tints both the custom waveform and its background on press.
        var tint := U.color(&"button_down_modulate" if state in ["pressed","hover_pressed"] else &"button_up_modulate")
        lowest = minf(lowest,_contrast(ink,shelf.blend(fill)))
        lowest = minf(lowest,_contrast(ink*tint,shelf.blend(fill*tint)))
    var status := "Playing" if active else "Paused"
    check(lowest >= 4.5,"%s equalizer stays legible in %s at %.1f to 1 contrast" % [status,theme,lowest])
    var playing := U.foreground(&"desktop.dock_playing_ink")
    var paused := U.foreground(U.INK)
    check(playing != paused and ink == (playing if active else paused) and _contrast(shelf,ink) >= 3.,
        status + " equalizer uses distinct ink against the " + theme + " dock")

func _check_appearances(active: bool) -> void:
    for mode in ["light","dark"]:
        check(game.modules.options.set_theme_index(U.Palette.MODES.find(mode)), "Apply " + mode + " appearance")
        _check_sound_colors(active,mode.capitalize())

func _check_palette_reload() -> void:
    var button := control("SoundSources")
    var plate := _sound_plate(button)
    if not plate: return
    var ink := button.get_theme_color("font_color")
    var background := plate.bg_color
    var config = game.game_config
    var path: String = game.qa_path.path_join("dock-colors.toml")
    var file := FileAccess.open(path,FileAccess.WRITE)
    if not file:
        check(false,"Write the isolated dock palette")
        return
    file.store_string('[ui.palette.dark.desktop]\ndock_playing_ink = "#e6aa63"\ndock_background = "#292018"\n')
    file.close()
    config.paths.append(path)
    check(await until(func():
        return plate.bg_color == Color("292018") and button.get_theme_color("font_color") == Color("e6aa63")),
        "The open equalizer follows live palette overrides")
    DirAccess.remove_absolute(path)
    check(await until(func(): return plate.bg_color == background and button.get_theme_color("font_color") == ink),
        "Removing the override restores the Dark equalizer and dock background")

func exercise():
    await boot()
    prepare_pockets(["gift_record"])
    dock = game.monitors.workspace.dock
    var media = game.modules.media
    game.equip("gift_record")
    game.use("wireless")
    check(await until(func(): return media.ready() and not media.waiting()), "Record starts")
    game.close_all()
    if await tap("SoundSources"):
        _check_appearances(true)
        await _check_palette_reload()
        if await tap("SoundPause"):
            check(await until(func(): return media.native("status").get("paused",false)), "Record pauses at the decoder")
            _check_appearances(false)
        if await tap("SoundJump"):
            check(game.mode=="media" and media.waiting(), "Opening a paused record preserves its place")
    media.stop()
    game.close_all()
    check(await until(func(): return dock.audio.sources.is_empty() and not control("SoundSources")),
        "Stopping the last source clears the indicator")
    await done()
