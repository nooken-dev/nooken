extends "res://qa/ui_test.gd"
## Supply an app buffer and agent status locally. The workspace, projection,
## visitor route, collision checks and animation all run in the game scene.

const Attention := preload("res://world/worker_attention.gd")
const Sign := preload("res://people/attention_sign.gd")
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

func _holding_sign() -> bool:
    return work.waving_for_attention and actor.assignment == "attention" and actor._field.sign.is_visible_in_tree()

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
    var sign = actor._field.sign
    var initial: Vector3 = (actor.global_basis.inverse() * sign.global_basis).z
    var spun := 1.
    var clear := true
    while sign.visible and actor._field.elapsed < 1.46:
        var normal: Vector3 = (actor.global_basis.inverse() * sign.global_basis).z
        spun = minf(spun, initial.dot(normal))
        var clearance := Sign.sweep_bounds(stage.camera, actor.global_position, actor.pick_height(), sign.hand)
        clear = clear and clearance.grow(2.).encloses(sign.bounds(stage.camera))
        await process_frame
    check(spun < .65 and clear, "The rigid paddle turns through a wide arc within its reserved window space")
    check(await _wait(func(): return actor._wave > .45 and sign.visible),
        "The worker holds the paddle while waving with its other paw")
    var bounds: Rect2 = sign.bounds(stage.camera)
    check(bounds.size.x >= 57. and sign._lettering.text == "INPUT" and sign._lettering.depth > .01
        and is_equal_approx(sign.global_basis.determinant(), 1.),
        "The paddle has raised lettering and keeps its physical scale")
    var palm: Vector3 = actor.to_global(actor._model.transform * actor._palms[sign.hand])
    check(sign.global_position.distance_to(palm) < .05, "The handle pivots in the worker's paw")
    check(await _wait(func(): return sign.visible and actor._wave < .08 and actor._field.elapsed > 2.),
        "The sign stays up through a quiet reading pause")
    check(await _wait(func(): return sign.visible and actor._wave > .45),
        "A brief reminder wave follows the reading pause")
    game.db.settings.reduced_motion = true
    check(await _wait(func(): return (sign.visible and actor._wave < .08
        and (actor.global_basis.inverse() * sign.global_basis).is_equal_approx(Sign.turn(0., true, sign.hand)))),
        "Reduced motion keeps the paddle steady in the paw")
    var since: float = actor._field.elapsed
    work.confirmation = {"request":"permit", "native":true, "prompt":"A private example", "label":"Allow", "negative":"Reject"}
    check(await _wait(func(): return sign._lettering.text == "PERMISSION") and actor._field.elapsed > since,
        "Permission lettering updates in place without showing the prompt or restarting the animation")
    work.confirmation.native = false
    check(await _wait(func(): return sign._lettering.text == "REVIEW"),
        "A review request gets its own neutral wording")
    game.db.settings.reduced_motion = false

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
    if not await _wait(_holding_sign):
        check(false, "The new worker finds exposed ground with room for the sign")
        await done()
        return
    check(_in_view(), "The worker and the paddle's swing clear the app window")
    await _presentation()
    var first := _at()
    for position: Vector2 in [right, Vector2.ZERO]:
        view.move_frame(position)
        await process_frame
        await process_frame
        check(not work.waving_for_attention, "Covering the worker interrupts the wave")
        check(await _wait(_holding_sign) and _in_view() and _at().distance_to(first) > .7,
            "The worker runs to a different spot and raises the sign again")
        first = _at()
    var sign = actor._field.sign
    check(await _wait(func(): return sign.visible and actor._field.elapsed > 1.47),
        "The paddle settles before the picture-in-picture check")
    var face: Rect2 = sign.bounds(stage.camera)
    var edge := Rect2(face.position, face.size * Vector2(.22, .65))
    if sign.hand == 1: edge.position.x = face.end.x - edge.size.x
    var picture := _picture(edge, 1)
    var blocked := Attention.new(stage.camera, root.get_visible_rect(), desk.island_window_rects())
    check(picture.is_embedded() and blocked.fits(stage, actor, first)
        and not blocked.fits(stage, actor, first, 0., true, sign.hand),
        "A picture-in-picture can cover the sign while the worker's face stays visible")
    await process_frame
    await process_frame
    check(not sign.visible, "Covering the sign alone puts it away for the run")
    check(await _wait(_holding_sign) and _in_view() and _at().distance_to(first) > .25,
        "The worker relocates when just the sign gets covered")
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
    check(root.disable_3d and work.seeking and not sign.visible and _at().distance_to(first) < .4,
        "With the whole island covered, the worker waits without losing its question")
    space.toggle_fullscreen(0)
    view.assign(left)
    check(await _wait(_holding_sign) and _in_view(), "The worker raises the sign again when the island reappears")
    desk.leave()
    check(await _wait(func(): return not work.window_attention and work._reached and actor.assignment == "confirm") and not sign.visible,
        "Closing the desktop restores the normal confirmation by the player")
    picture = _picture(Rect2(stage.camera.unproject_position(actor.head_center()) - Vector2(195., 170.),
        Vector2(390., 340.)), 1)
    first = _at()
    check(picture.is_embedded() and await _wait(_holding_sign) and _in_view() and _at().distance_to(first) > .5,
        "An embedded picture-in-picture also sends the worker somewhere visible")
    space.native_windows.forget(1)
    crew.external(agent, "command")
    check(await _wait(func(): return not work.seeking and not sign.visible),
        "The sign goes away as soon as the request is cleared")
    await done()
