extends "res://qa/ui_test.gd"
## Exercise the real desktop, visitor routes and effects with a local app buffer.

const Attention := preload("res://world/worker_attention.gd")
const Knock := preload("res://people/attention_knock.gd")
const Umbrella := preload("res://people/attention_umbrella.gd")
const U := preload("res://ui/paint.gd")
var crew
var stage
var work
var actor
var desk
var space

func _wait(condition: Callable, seconds := 15.) -> bool:
    var deadline := Time.get_ticks_msec() + roundi(seconds * 1000.)
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    return condition.call()

func _at() -> Vector2:
    return Vector2(actor.position.x, actor.position.z)

func _showing(pose: String) -> bool:
    return work.waving_for_attention and actor.assignment == pose

func _weather(value: String) -> void:
    db.settings.weather = value
    game.apply_settings()

func _snapshot(label: String) -> void:
    if "--capture-attention" not in OS.get_cmdline_user_args(): return
    await RenderingServer.frame_post_draw
    var filename := "attention-%s-%d-%s.png" % [label, root.size.x, U.theme_mode(db.settings)]
    root.get_texture().get_image().save_png(OUT + filename)

func _describe() -> String:
    var visibility := Attention.new(stage.camera, root.get_visible_rect(), desk.island_window_rects())
    return "pose=%s routine=%s position=%s goal=%s windows=%s viewport=%s weather=%s pitch=%s sky=%s" % [
        actor.assignment, work.attention_routine, _at(), work.goal, visibility.windows, visibility.viewport,
        stage.weather.mode, stage.current_pitch, visibility.balloon_spot(stage, actor)]

func _foreground_knock() -> void:
    if not await _wait(_showing.bind("screen_knock")):
        check(false, "The worker walks to an uncovered foreground spot to knock. " + _describe())
        await _snapshot("knock-missed")
        return
    var spot := _at()
    var feet: Vector2 = stage.camera.unproject_position(actor.global_position)
    check(feet.y > root.get_visible_rect().size.y * .73, "The worker knocks low in the visible foreground")
    var knock: Knock = actor._field.knock
    var taps := [0]
    var count_tap := func(): taps[0] += 1
    knock.tapped.connect(count_tap)
    var clear := true
    var animated := false
    var heard := false
    var captured := false
    var start := Vector3.INF
    var deadline := Time.get_ticks_msec() + 12500
    while _showing("screen_knock") and taps[0] < 6 and Time.get_ticks_msec() < deadline:
        var word := knock._words[0]
        if word.visible:
            if not start.is_finite(): start = word.global_position
            animated = animated or word.global_position.y > start.y + .17
            var lettering := knock.bounds(stage.camera)
            clear = clear and root.get_visible_rect().encloses(lettering)
            for frame: Rect2 in desk.island_window_rects():
                clear = clear and not frame.intersects(lettering)
        if taps[0] == 3 and not captured:
            captured = true
            await _snapshot("knock")
        heard = heard or game.sound._voices.any(func(voice):
            return voice.playing and voice.stream == game.sound._FX.screen_knock)
        await process_frame
    check(taps[0] == 6 and heard and _at().distance_to(spot) < .20,
        "Two consecutive sets of three knocks sound from the same spot")
    check(animated and clear, "The flying lettering stays outside the open app")
    knock.tapped.disconnect(count_tap)

func _balloon_signal() -> void:
    if not await _wait(_showing.bind("balloon_attention")):
        check(false, "An open strip of sky gives the worker room to take off. " + _describe())
        await _snapshot("balloons-missed")
        return
    var rig: Attention.Balloons = actor._field.balloons
    var air: Vector3 = work.attention_air
    var pulses := 0
    var offs := 0
    var was_on := false
    var aimed := true
    var captured := false
    var deadline := Time.get_ticks_msec() + 30000
    while _showing("balloon_attention") and pulses < 4 and Time.get_ticks_msec() < deadline:
        var light_on := rig._beam.visible and rig.is_visible_in_tree()
        pulses += int(light_on and not was_on)
        offs += int(was_on and not light_on)
        if light_on:
            var toward: Vector3 = stage.camera.global_position - rig._torch.global_position
            aimed = aimed and rig._torch.global_basis.z.dot(toward.normalized()) > .995
            if not captured and rig.brightness > .75:
                captured = true
                await _snapshot("balloons")
        was_on = light_on
        await process_frame
    var geometry := Attention.new(stage.camera, root.get_visible_rect(), desk.island_window_rects())
    check(pulses == 4 and offs >= 3 and aimed,
        "The torch blinks in sets of three toward the viewer (%d on, %d off)" % [pulses, offs])
    check(geometry.balloon_fits(air) and work.attention_air.is_equal_approx(air)
        and actor.attention_offset.length() > 1. and _showing("balloon_attention"),
        "The strapped worker stays in the exposed sky for the next signal")

func _rain_umbrella() -> void:
    if not await _wait(_showing.bind("rain_umbrella")):
        check(false, "In rain the worker chooses an umbrella with room to open and throw it. " + _describe())
        await _snapshot("umbrella-missed")
        return
    var umbrella: Umbrella = actor._field.umbrella
    var strikes := [0]
    var count_strike := func(): strikes[0] += 1
    umbrella.struck.connect(count_strike)
    var bolt_seen := false
    var flames_seen := false
    var ribs_seen := false
    var throw_seen := false
    var replacement_seen := false
    var audible := false
    var captured := false
    var deadline := Time.get_ticks_msec() + 27500
    while _showing("rain_umbrella") and strikes[0] < 2 and Time.get_ticks_msec() < deadline:
        var beat := fposmod(actor._field.elapsed, Umbrella.PERIOD)
        if umbrella._bolt.visible and beat >= Umbrella.IMPACT:
            bolt_seen = bolt_seen or umbrella._bolt.global_position.distance_to(umbrella._umbrella.to_global(Umbrella.TIP)) < .006
        var burning := umbrella._flames.any(func(flame: MeshInstance3D): return flame.visible)
        flames_seen = flames_seen or burning
        if burning and beat > Umbrella.IMPACT + .59 and not captured:
            captured = true
            await _snapshot("umbrella")
        ribs_seen = ribs_seen or (flames_seen and umbrella._umbrella.visible and not umbrella._canopy.visible)
        throw_seen = throw_seen or (umbrella._released and umbrella._umbrella.visible
            and umbrella._umbrella.global_position.distance_to(umbrella._release.origin) > .30)
        replacement_seen = replacement_seen or (throw_seen and umbrella._canopy.visible and umbrella._umbrella.visible)
        audible = audible or game.sound._voices.any(func(voice):
            return voice.playing and voice.stream == game.sound._FX.attention_thunder)
        await process_frame
    check(bolt_seen and audible and flames_seen and ribs_seen, "Lightning strikes the umbrella and burns its fabric down to the ribs")
    check(throw_seen and replacement_seen and strikes[0] == 2, "The worker tosses the frame, opens another umbrella and repeats")
    umbrella.struck.disconnect(count_strike)

    db.settings.reduced_motion = true
    check(await _wait(func(): return (_showing("rain_umbrella") and umbrella.visible and umbrella._canopy.visible
        and not umbrella._bolt.visible and not umbrella._flames.any(func(flame: MeshInstance3D): return flame.visible))),
        "Reduced motion keeps the umbrella intact and still")
    _weather("Snow")
    check(await _wait(_showing.bind("attention_still")) and not umbrella.visible,
        "Snow cancels the umbrella routine and reduced motion uses a steady raised paw")
    db.settings.reduced_motion = false

func exercise():
    await boot()
    game.force_input = true
    crew = game.modules.crew
    stage = game.stage
    desk = game.monitors
    space = desk.workspace
    if not space:
        check(false, "The desktop must be available for the window attention test")
        await done()
        return
    _weather("Clear")
    stage.arrive("bay", Vector2(0., 7.4), 0.)
    desk.prepare_screens()
    desk.set_process(false)
    game.feeds.set_process(false)
    var client := {"token":"attention-window", "kind":"chrome", "state":"live",
        "computer":space.computer, "title":"Test window", "width":320, "height":240}
    var pixels := Image.create_empty(320, 240, false, Image.FORMAT_RGB8)
    pixels.fill(Color(.16, .20, .26))
    var image := ImageTexture.create_from_image(pixels)
    game.feeds.clients[0] = client
    game.feeds.images[0] = image
    desk.screens[0].present(client, image)
    space.pages.bind(0, space.computer)
    space.set_layout("floating")
    space.open_view(0)
    game.feeds.active = 0
    var view = space.views[0]
    var size := Vector2(root.size)
    var left := Rect2(Vector2.ZERO, size * Vector2(.61, 1.))
    view.assign(left)
    var agent := {"token":"attention-agent", "kind":"t3", "state":"live", "computer":space.computer}
    check(crew.external(agent, "question"), "Report a question while another app has focus")
    if not await _wait(func(): return not crew.for_app(agent.token).is_empty()):
        check(false, "The worker arrives for the question")
        await done()
        return
    work = crew.by_visitor[crew.for_app(agent.token)]
    actor = stage.visitors[work.name].actor
    await _foreground_knock()
    _weather("Rain")
    await process_frame
    check(_showing("screen_knock"), "Changing to rain leaves a clear knock routine in place")
    _weather("Clear")

    var first := _at()
    view.move_frame(Vector2(size.x - left.size.x, 0.))
    check(await _wait(func(): return _showing("screen_knock") and _at().distance_to(first) > .30),
        "Covering the current spot moves the knock to another available gap")

    stage.frame_screens(0., stage.look, stage.distance, 12.)
    view.assign(Rect2(Vector2(0., size.y * .145), size * Vector2(1., .855)))
    await _balloon_signal()
    check(game.feeds.active == 0 and desk.selected == 0 and space.showing,
        "The worker's routines keep the open app focused")

    space.toggle_fullscreen(0)
    await create_timer(.8).timeout
    check(root.disable_3d and work.seeking and not work.waving_for_attention,
        "A completely covered island pauses the cue and keeps the request waiting")
    space.toggle_fullscreen(0)
    stage.frame_screens(0., stage.look, stage.distance, 31.)
    view.assign(left)
    crew.external(agent, "command")
    check(await _wait(func(): return not work.seeking and actor.attention_offset.is_zero_approx()),
        "Clearing the request puts the costume away and brings the worker back down")
    _weather("Rain")
    crew.external(agent, "question")
    await _rain_umbrella()

    desk.leave()
    check(await _wait(func(): return not work.window_attention and work._reached and actor.assignment == "confirm"),
        "Closing the desktop restores the normal confirmation by the player")
    await done()
