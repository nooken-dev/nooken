extends "res://qa/ui_test.gd"
## Check the shelf with real island audio, independent of the Linux apps.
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

func exercise():
    await boot()
    dock = game.monitors.workspace.dock
    var radio = game.sound.deck
    check(await until(func(): return radio.ready() and not radio.quiet()), "Island radio is playing")
    if not await tap("SoundSources"):
        await done()
        return
    check(dock.menu and dock.menu.name=="SoundMenu", "Open the sound list from the clock")
    if DisplayServer.get_name()!="headless": await capture("sound-radio")
    if await tap("SoundPause"):
        check(radio.paused and db.settings.radio_paused, "Pause the radio and save the preference")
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
