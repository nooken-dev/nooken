extends "res://qa/managed_windows.gd"
## Reuse the disposable Wayland launcher and the real island's media devices.
## No user files, side effects on the host mixer or external app windows.
var _before: Array
var _reactivated_pip := false


func _engine() -> Array:
    return [Engine.physics_ticks_per_second,OS.low_processor_usage_mode,
        OS.low_processor_usage_mode_sleep_usec,Input.mouse_mode,
        AudioServer.is_bus_mute(0),root.disable_3d,root.scaling_3d_scale]


func _until(ready: Callable, timeout := 4.) -> bool:
    var until := Time.get_ticks_msec()+int(timeout*1000.)
    while Time.get_ticks_msec()<until:
        if ready.call(): return true
        await pause(.04)
    return false


func run_desks():
    db.settings.weather = "Rain"
    game.apply_settings()
    var deck = game.plugins.plugin("puffin.phone").radio.deck
    var rain = game.stage.weather._audio
    # Changing the weather retunes the island station asynchronously. Wait for
    # the incoming track, since the outgoing track can still be playing.
    check(await _until(func(): return rain.playing and deck.ready() and deck._players[deck._active].playing),"Rain and radio play before Focus")
    var radio = deck._players[deck._active]
    var camera := root.get_camera_3d()
    var clock: float = game.stage.clock
    var age: float = game.ui.age
    _before = _engine()
    var mode = game.work_focus
    mode.enter()
    mode.enter()
    var radio_at: float = radio.get_playback_position()
    var rain_at: float = rain.get_playback_position()
    await pause(.36)
    check(game.stage.clock==clock and game.ui.age>age,"Simulation stops while the desktop keeps ticking")
    check(not game.stage.weather.can_process() and not game.stage.ecology.can_process() and not game.sound.can_process(),"Weather, wildlife and the game mixer pause")
    check(radio.stream_paused and absf(radio_at-radio.get_playback_position())<.04,"Radio playhead stops")
    check(rain.stream_paused and absf(rain_at-rain.get_playback_position())<.04,"Weather playhead stops")
    for voice in game.sound._voices: voice.stop()
    game.sound.cue("click")
    check(game.sound._voices.all(func(v): return not v.has_stream_playback()),"No click waits to play after resume")
    mode.leave()
    mode.leave()
    check(_engine()==_before and root.get_camera_3d()==camera,"Repeated calls restore the original camera and engine settings")
    check(await _until(func(): return game.stage.clock>clock and radio.playing and rain.playing),"Weather, radio and island resume")
    game.plugins.plugin("puffin.phone").radio._toggle()
    AudioServer.set_bus_mute(0,true)
    check(await _until(func(): return radio.stream_paused),"Manual radio pause is active")
    for i in 8:
        mode.enter()
        await process_frame
        mode.leave()
        await process_frame
    check(radio.stream_paused and deck.paused and db.settings.radio_paused and AudioServer.is_bus_mute(0),"Repeated toggles preserve manual pauses and mute")
    AudioServer.set_bus_mute(0,_before[4])
    game.plugins.plugin("puffin.phone").radio._toggle()
    await _media(false)
    await _media(true)
    await _reports()
    await _arrivals()


func _media(movie: bool) -> void:
    var focus = game.work_focus
    var media = game.modules.media
    game.equip("gift_tape" if movie else "gift_record")
    game.use("telly" if movie else "wireless")
    var ready := await _until(func(): return media.ready() and not media.waiting() and media.position()>.1)
    var label := "TV" if movie else "Record"
    check(ready,label+" starts playing")
    if not ready:
        media.stop()
        game.close_all()
        return
    if movie:
        media._floating()
        await process_frame
        check(media.pip_visible and media.pip_window.visible,"The floating TV is visible")
    game.close_all()
    var point: float = media.native("status").get("position",-1.)
    focus.enter()
    if movie:
        check(media.pip_window.visible and media.pip_window.is_embedded() and media.pip_window.always_on_top,
            "Focus keeps the floating TV on top of the game")
        check(await _until(func(): return not media.waiting() and media.position()>point+.1), "The floating TV keeps playing in Focus")
    else:
        check(await _until(func(): return media.native("status").get("paused",false) and media.waiting()),label+" pauses at the decoder")
        point = media.native("status").get("position",-1.)
        await pause(.24)
        check(point>=0. and absf(float(media.native("status").get("position",-2.))-point)<.02,label+" keeps its place")
    focus.leave()
    check(await _until(func(): return not media.waiting() and media.position()>point+.05),label+" continues from the paused position")
    if movie: check(media.pip_window.visible,"The same floating TV stays visible after leaving Focus")
    media.pause()
    check(await _until(func(): return media.native("status").get("paused",false)),"Manual pause reaches the "+label)
    focus.enter()
    await process_frame
    focus.leave()
    check(media.waiting() and media.native("status").get("paused",false),"An existing "+label+" pause is preserved")
    media.pause()
    await _until(func(): return not media.waiting())
    focus.enter()
    if movie:
        media._close_pip()
        await process_frame
        focus.leave()
        check(not media.pip_visible and not media.pip_window,"A closed PiP stays closed")
        media.stop()
    else:
        media.stop()
        focus.leave()
        check(not media.source and not media.device,"A stopped record stays stopped")


func _arrivals() -> void:
    var owner: String = space.computer
    var opened: bool = space.launch("firefox",owner)
    check(opened,"Open the disposable Firefox window")
    if not opened: return
    var slot: int = desk.selected
    var ready := await _until(func(): return feeds.info(slot).get("state")=="live" and feeds.texture(slot)!=null,12.)
    check(ready,"Firefox has a live window to open during the animation")
    desk.leave()
    if not ready:
        feeds.close_app(slot)
        return
    var crew = game.modules.crew
    for focused: bool in [false,true]:
        var view := "Work Focus" if focused else "a browser window"
        var worker = crew._allocate("arrival-"+str(focused))
        worker.model = "rabbit"
        worker.push("think")
        var started := await _until(func(): return worker.passage != null and worker.passage.phase < .95)
        check(started,"The agent is still spawning before opening "+view)
        if not started: continue
        var phase: float = worker.passage.phase
        var actor = game.stage.visitors[worker.name].actor
        desk.focus_screen(slot)
        if focused: space.set_focus(true)
        check(space.showing and desk.selected==slot and game.work_focus.active==focused,
            "Firefox stays open in "+view)
        check(await _until(func(): return worker.passage == null or worker.passage.phase < phase),
            "The spawn animation advances with "+view+" open")
        check(await _until(func(): return worker.passage == null) and actor._model.visible and space.showing,
            "The agent finishes spawning with "+view+" open")
        desk.leave()
        crew._dismiss(worker)
        if focused:
            check(await _until(func(): return worker.passage != null and worker.passage.phase > 0.),
                "The agent starts its departure on the island")
            desk.focus_screen(slot)
            space.set_focus(true)
            check(await _until(func(): return not crew.workers.has(worker.identity)) and space.showing and game.work_focus.active,
                "The agent finishes departing with Work Focus open")
            desk.leave()
    feeds.close_app(slot)
    check(await _until(func(): return feeds.info(slot).get("state","closed")=="closed"),"Close the disposable Firefox window")


func _reports() -> void:
    var crew = game.modules.crew
    var mock := {"token":"disposable","kind":"t3","computer":space.computer,"state":"live"}
    var hud = game.ui
    var phone_at: Vector2 = hud.phone_btn.global_position
    var pockets_at: Vector2 = hud.quickbar.global_position
    space.set_focus(true)
    check(game.mode=="quick_find" and game.work_focus.active,"Focus starts at Launcher when no application is open")
    var slide: Tween = hud._play_tween
    check(slide != null and hud.play.visible and hud.play.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_DISABLED,
        "The departing HUD stays visible and releases pointer input")
    if slide:
        slide.custom_step(hud.Motion.DEFAULTS.exit_ms * .0005)
        check(hud.phone_btn.global_position.y < phone_at.y and hud.quickbar.global_position.y > pockets_at.y,
            "The HUD slides toward the top and bottom edges")
    check(await _until(func(): return not hud.play.visible),"The HUD fully clears the focused desktop")
    var accepted: bool = crew.external(mock,"question",true)
    check(accepted and crew.reported_activity(mock.token)=="question","The dock receives an agent question during Focus")
    if accepted:
        var worker = crew.workers["app:"+mock.token]
        worker.reported_until = Time.get_ticks_msec()+120
        check(await _until(func(): return crew.reported_activity(mock.token)==""),"A disconnected agent no longer requests attention")
        check(not worker.name,"An expired worker never spawns in a frozen scene")
    game.toast("Update ready","agent")
    check(game.ui.notices.get_parent().layer>space.palette.layer and game.ui.notices.mouse_behavior_recursive==Control.MOUSE_BEHAVIOR_DISABLED,
        "Notices remain visible without intercepting app input")
    game.back()
    await process_frame
    check(_engine()==_before and not game.work_focus.active,"Dismissing the empty launcher restores the island")
    check(hud.play.visible and hud.phone_btn.global_position.y < phone_at.y and hud.quickbar.global_position.y > pockets_at.y,
        "The HUD returns from the edges")
    check(await _until(func(): return (
        hud.phone_btn.global_position.is_equal_approx(phone_at)
        and hud.quickbar.global_position.is_equal_approx(pockets_at)
        and hud.play.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_INHERITED)), "The HUD settles and accepts clicks again")


func done():
    # Leave a real TV playing in Focus. Shutdown must tear it down cleanly.
    var media = game.modules.media
    media.play("telly",false)
    if await _until(func(): return media.ready() and not media.waiting()):
        media._floating()
        await process_frame
        space.set_focus(true)
        if is_instance_valid(media.pip_window):
            media.pip_window.visibility_changed.connect(func():
                if is_instance_valid(media.pip_window) and media.pip_window.visible: _reactivated_pip=true)
    check(game.work_focus.active and media.pip_visible and media.pip_window.visible,"Shutdown starts with a floating TV")
    game.quittable=true
    await game.shutdown()
    check(not _reactivated_pip and not game.work_focus.active and _engine()==_before,"Quitting in Focus restores the engine without flashing PiP")
    print("QA checks ",checks," issues ",failures)
    quit(1 if failures else 0)
