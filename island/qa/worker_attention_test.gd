extends "res://qa/ui_test.gd"
## Supply an app buffer and agent status locally. The workspace, projection,
## visitor route, collision checks and animation all run in the game scene.

const Attention := preload("res://world/worker_attention.gd")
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

func _waving() -> bool:
    return work.waving_for_attention and actor.assignment == "question" and actor._wave > .45

func _in_view() -> bool:
    var visibility := Attention.new(stage.camera, root.get_visible_rect(), desk.island_window_rects())
    return visibility.fits(stage, actor, _at()) and visibility.clear_sight(stage, actor, _at())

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
    check(await _wait(_waving) and _in_view(), "The new worker finds exposed ground and waves")
    var first := _at()
    for position: Vector2 in [right, Vector2.ZERO]:
        view.move_frame(position)
        await process_frame
        await process_frame
        check(not work.waving_for_attention, "Covering the worker interrupts the wave")
        check(await _wait(_waving) and _in_view() and _at().distance_to(first) > .7,
            "The worker runs to a different visible spot and starts a new wave")
        first = _at()
    var to_eye: Vector3 = stage.camera.global_position - actor.global_position
    to_eye.y = 0.
    check(actor.global_basis.z.dot(to_eye.normalized()) > .9, "The wave faces the viewer")
    check(game.feeds.active == 0 and desk.selected == 0 and space.showing, "The other app keeps its focus")
    check(db.native.can_stand(db.area, _at(), .315) and stage.bay.can_walk(_at()),
        "The worker stays on walkable ground")

    space.toggle_fullscreen(0)
    await create_timer(.8).timeout
    check(root.disable_3d and work.seeking and not work.waving_for_attention and _at().distance_to(first) < .4,
        "With the whole island covered, the worker waits without losing its question")
    space.toggle_fullscreen(0)
    view.assign(left)
    check(await _wait(_waving) and _in_view(), "The worker waves again when the island reappears")
    desk.leave()
    check(await _wait(func(): return not work.window_attention and work._reached),
        "Closing the desktop restores the usual approach to the player")
    var picture := Window.new()
    picture.hide()
    picture.borderless = true
    space.add_child(picture)
    picture.size = Vector2i(390, 340)
    picture.position = Vector2i(stage.camera.unproject_position(actor.head_center())) - picture.size / 2
    space.native_windows.pictures[1] = picture
    picture.show()
    first = _at()
    check(picture.is_embedded() and await _wait(_waving) and _in_view() and _at().distance_to(first) > .5,
        "An embedded picture-in-picture also sends the worker somewhere visible")
    space.native_windows.forget(1)
    crew.external(agent, "command")
    check(await _wait(func(): return not work.seeking and actor.assignment != "question"),
        "The wave ends as soon as the request is cleared")
    await done()
