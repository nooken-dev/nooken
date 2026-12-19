extends "res://qa/ui_test.gd"
## Supply an app buffer and agent status locally. The workspace, projection,
## visitor route, collision checks and animation all run in the game scene.

const Attention := preload("res://world/worker_attention.gd")
const Lantern := preload("res://people/attention_lantern.gd")
const Knock := preload("res://people/attention_knock.gd")
var crew
var stage
var work
var actor
var desk
var space

func _wait(condition: Callable, seconds := 7.) -> bool:
    var deadline := Time.get_ticks_msec() + roundi(seconds * 1000.)
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    return condition.call()

func _at() -> Vector2:
    return Vector2(actor.position.x, actor.position.z)

func _holding_lantern() -> bool:
    return work.waving_for_attention and actor.assignment == "attention" and actor._field.lantern.is_visible_in_tree()

func _in_view() -> bool:
    var visibility := Attention.new(stage.camera, root.get_visible_rect(), desk.island_window_rects())
    return visibility.fits(stage, actor, _at(), 0., true, work.attention_hand) \
        and visibility.clear_sight(stage, actor, _at(), true, work.attention_hand)

func _picture(frame: Rect2, slot: int) -> Window:
    var picture := Window.new()
    picture.hide()
    picture.borderless = true
    space.add_child(picture)
    picture.size = Vector2i(frame.size)
    picture.position = Vector2i(frame.position)
    space.native_windows.pictures[slot] = picture
    picture.show()
    return picture

func _presentation() -> void:
    var lantern: Lantern = actor._field.lantern
    var opened := .0
    var spark_seen := false
    var bolt_seen := false
    var bolt_attached := true
    var ripple_seen := false
    var strikes := [0]
    var count_strike := func(): strikes[0] += 1
    lantern.struck.connect(count_strike)
    var clear := true
    while lantern.visible and actor._field.elapsed < 1.66:
        opened = maxf(opened, lantern._shutters[0].rotation.x)
        spark_seen = spark_seen or lantern._motes.any(func(mote: MeshInstance3D): return mote.visible)
        ripple_seen = ripple_seen or (lantern._ripple.visible and lantern._strike_light.visible)
        if lantern._bolt.visible:
            bolt_seen = true
            bolt_attached = bolt_attached and lantern._bolt.global_position.distance_to(lantern.to_global(Lantern.FINIAL)) < .002
        var clearance := Lantern.sweep_bounds(stage.camera, actor.global_position, actor.pick_height(), lantern.hand)
        clear = clear and clearance.grow(2.).encloses(lantern.bounds(stage.camera))
        await process_frame
    check(opened > 1.05 and spark_seen and bolt_seen and clear,
        "Lightning and sparks stay inside the space reserved beside the open window")
    check(bolt_seen and bolt_attached, "Lightning lands on the lantern's finial as the paw moves")
    check(ripple_seen and not lantern._ripple.visible, "The short impact flash and refraction fade before the next pulse")
    check(await _wait(func(): return actor._wave > .45 and lantern.visible),
        "The worker holds the lantern while waving with its other paw")
    var lettering := lantern.find_children("*", "Label3D", true, false)
    var text_meshes := lantern.find_children("*", "MeshInstance3D", true, false).filter(
        func(piece: MeshInstance3D): return piece.mesh is TextMesh)
    check(lettering.is_empty() and text_meshes.is_empty(), "The attention cue is made of light and motion")
    var palm: Vector3 = actor.to_global(actor._model.transform * actor._palms[lantern.hand])
    check(lantern.global_position.distance_to(palm) < .05, "The lantern pivots in the worker's paw")
    check(await _wait(func(): return (lantern.visible and not lantern._bolt.visible
        and actor._field.elapsed > 2. and lantern._light.light_energy > 1.6)),
        "The charged lantern still flashes after the strike")
    check(await _wait(func(): return (lantern.visible and actor._wave < .08 and actor._field.elapsed > 4.
        and is_equal_approx(lantern._light.light_energy, .30))),
        "The lantern returns to a steady glow while the request is waiting")
    check(strikes[0] == 1, "The strike sounds once during the whole charge cycle")
    lantern.struck.disconnect(count_strike)
    game.db.settings.reduced_motion = true
    check(await _wait(func(): return (lantern.visible and actor._wave < .08
        and not lantern._motes.any(func(mote: MeshInstance3D): return mote.visible)
        and not lantern._bolt.visible and not lantern._ripple.visible and not lantern._strike_light.visible
        and is_equal_approx(lantern._light.light_energy, .30)
        and (actor.global_basis.inverse() * lantern.global_basis).is_equal_approx(Lantern.turn(0., true, lantern.hand)))),
        "Reduced motion keeps a steady lantern glow")
    var since: float = actor._field.elapsed
    work.confirmation = {"request":"permit", "native":true, "prompt":"A private example", "label":"Allow", "negative":"Reject"}
    await process_frame
    await process_frame
    check(lantern.visible and actor._field.elapsed > since, "A permission request keeps the same light cue and wait")
    work.confirmation.native = false
    check(await _wait(func(): return _holding_lantern() and actor._field.elapsed >= 5.15)
        and not work.attention_knock, "Reduced motion also skips the foreground reminder")
    game.db.settings.reduced_motion = false

func _foreground_knock() -> void:
    var first := _at()
    var depth: float = -stage.camera.to_local(actor.head_center()).z
    var camera_pose: Transform3D = stage.camera.global_transform
    if not await _wait(func(): return actor.assignment == "screen_knock", 9.):
        check(false, "The waiting worker walks to the foreground and knocks")
        return
    check(_at().distance_to(first) > .4 and -stage.camera.to_local(actor.head_center()).z < depth - .35
        and stage.camera.global_transform.is_equal_approx(camera_pose),
        "The worker walks closer while the camera stays in place")
    var knock: Knock = actor._field.knock
    var taps := [0]
    var count_tap := func(): taps[0] += 1
    knock.tapped.connect(count_tap)
    var clear := true
    var animated := false
    var heard := false
    var start := Vector3.INF
    while actor.assignment == "screen_knock" and actor._field.elapsed < 1.65:
        var word := knock._words[0]
        if word.visible:
            if not start.is_finite(): start = word.global_position
            animated = animated or word.global_position.y > start.y + .19
            var lettering := knock.bounds(stage.camera)
            clear = clear and root.get_visible_rect().encloses(lettering)
            for frame: Rect2 in desk.island_window_rects():
                clear = clear and not frame.intersects(lettering)
        heard = heard or game.sound._voices.any(func(voice):
            return voice.playing and voice.stream == game.sound._FX.screen_knock)
        await process_frame
    check(taps[0] == 3 and heard and knock._impacts.size() == 3,
        "Each of the three contacts plays the knock cue")
    check(animated and clear, "The flying lettering stays in the uncovered foreground")
    knock.tapped.disconnect(count_tap)
    var spot := _at()
    var head: Vector2 = stage.camera.unproject_position(actor.head_center())
    var picture := _picture(Rect2(head - Vector2(118., 135.), Vector2(236., 270.)), 2)
    await process_frame
    await process_frame
    check(picture.is_embedded() and not knock.is_visible_in_tree() and game.feeds.active == 0,
        "Covering the knock interrupts it and leaves the open app focused")
    check(await _wait(func(): return work.waving_for_attention and _at().distance_to(spot) > .3),
        "The worker finds another visible spot for the request")
    space.native_windows.forget(2)

func exercise():
    await boot()
    game.force_input = true
    crew = game.modules.crew
    stage = game.stage
    desk = game.monitors
    space = desk.workspace
    if not space:
        check(false, "Run the window attention test with the Linux desktop")
        await done()
        return
    stage.arrive("bay", Vector2(0., 10.2), 0.)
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
    var left := Rect2(Vector2.ZERO, size * Vector2(.64, 1.))
    var right := Vector2(size.x - left.size.x, 0.)
    view.assign(left)
    var agent := {"token":"attention-agent", "kind":"t3", "state":"live", "computer":space.computer}
    check(crew.external(agent, "question"), "Report a question while another app has focus")
    if not await _wait(func(): return not crew.for_app(agent.token).is_empty()):
        check(false, "A new question brings a worker into a desktop with exposed island")
        await done()
        return
    work = crew.by_visitor[crew.for_app(agent.token)]
    actor = stage.visitors[work.name].actor
    if not await _wait(_holding_lantern):
        check(false, "The new worker finds exposed ground with room for the lantern")
        await done()
        return
    check(_in_view(), "The worker and the lantern's glow clear the app window")
    await _presentation()
    await _foreground_knock()
    game.db.settings.reduced_motion = true
    check(await _wait(_holding_lantern), "A steady lantern is available again after the knock")
    var first := _at()
    for position: Vector2 in [right, Vector2.ZERO]:
        view.move_frame(position)
        await process_frame
        await process_frame
        check(not work.waving_for_attention, "Covering the worker interrupts the wave")
        check(await _wait(_holding_lantern) and _in_view() and _at().distance_to(first) > .7,
            "The worker runs to a different spot and raises the lantern again")
        first = _at()
    var lantern: Lantern = actor._field.lantern
    check(await _wait(func(): return lantern.visible and actor._field.elapsed > 1.47),
        "The lightning strike clears before the picture-in-picture check")
    var face: Rect2 = lantern.bounds(stage.camera)
    var edge := Rect2(face.position, face.size * Vector2(.22, .65))
    if lantern.hand == 1: edge.position.x = face.end.x - edge.size.x
    var picture := _picture(edge, 1)
    var blocked := Attention.new(stage.camera, root.get_visible_rect(), desk.island_window_rects())
    check(picture.is_embedded() and blocked.fits(stage, actor, first)
        and not blocked.fits(stage, actor, first, 0., true, lantern.hand),
        "A picture-in-picture can cover the lantern while the worker's face stays visible")
    await process_frame
    await process_frame
    check(not lantern.visible, "Covering the lantern alone puts it away for the run")
    check(await _wait(_holding_lantern) and _in_view() and _at().distance_to(first) > .25,
        "The worker relocates when just the lantern gets covered")
    space.native_windows.forget(1)
    first = _at()
    var to_eye: Vector3 = stage.camera.global_position - actor.global_position
    to_eye.y = 0.
    check(actor.global_basis.z.dot(to_eye.normalized()) > .9, "The wave faces the viewer")
    check(game.feeds.active == 0 and desk.selected == 0 and space.showing, "The other app keeps its focus")
    check(db.native.can_stand(db.area, _at(), .315) and stage.bay.can_walk(_at()),
        "The worker stays on walkable ground")

    space.toggle_fullscreen(0)
    await create_timer(.8).timeout
    check(root.disable_3d and work.seeking and not lantern.visible and _at().distance_to(first) < .4,
        "With the whole island covered, the worker waits without losing its question")
    space.toggle_fullscreen(0)
    view.assign(left)
    check(await _wait(_holding_lantern) and _in_view(), "The worker raises the lantern again when the island reappears")
    desk.leave()
    check(await _wait(func(): return not work.window_attention and work._reached and actor.assignment == "confirm") and not lantern.visible,
        "Closing the desktop restores the normal confirmation by the player")
    picture = _picture(Rect2(stage.camera.unproject_position(actor.head_center()) - Vector2(195., 170.),
        Vector2(390., 340.)), 1)
    first = _at()
    check(picture.is_embedded() and await _wait(_holding_lantern) and _in_view() and _at().distance_to(first) > .5,
        "An embedded picture-in-picture also sends the worker somewhere visible")
    space.native_windows.forget(1)
    crew.external(agent, "command")
    check(await _wait(func(): return not work.seeking and not lantern.visible),
        "The lantern goes away as soon as the request is cleared")
    await done()
