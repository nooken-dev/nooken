extends "res://qa/ui_test.gd"
## Exercise the real desktop, visitor routes and effects with a local app buffer.

const Attention := preload("res://world/worker_attention.gd")
const Knock := preload("res://world/people/attention_knock.gd")
const Umbrella := preload("res://world/people/attention_umbrella.gd")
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
        stage.weather.mode, stage.current_pitch, work.attention_air]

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

func _balloon_signal(view, size: Vector2) -> void:
    var start := _at()
    var walked := false
    var deadline := Time.get_ticks_msec() + 24000
    while not _showing("balloon_attention") and Time.get_ticks_msec() < deadline:
        if _at().distance_to(start) > .28 and actor._gait.move > .2 and actor.attention_offset.is_zero_approx():
            walked = true
        await process_frame
    if not _showing("balloon_attention"):
        check(false, "An open strip of sky gives the worker room to take off. " + _describe())
        await _snapshot("balloons-missed")
        return
    var rig: Attention.Balloons = actor._field.balloons
    var air: Vector3 = work.attention_air
    var ground := _at()
    check(walked and Vector2(air.x, air.z).is_equal_approx(ground),
        "The worker walks to the launch point before picking up the balloons (%s to %s under %s)" % [start, ground, air])
    var clicks := [0]
    var click := func(): clicks[0] += 1
    rig.clicked.connect(click)
    var fixed := true
    var equipped := false
    var rising := false
    var aimed := true
    var captured := false
    var low := INF
    var high := -INF
    var pulses := 0
    var offs := 0
    var was_on := false
    deadline = Time.get_ticks_msec() + 30000
    while _showing("balloon_attention") and clicks[0] < 10 and Time.get_ticks_msec() < deadline:
        fixed = fixed and _at().is_equal_approx(ground) and actor.attention_offset == Vector3.UP * rig.lift
        if rig.phase == Attention.Balloons.Phase.EQUIP and rig.time > .76:
            equipped = equipped or (rig.lift == .0 and rig._cluster.visible and rig._harness.visible and actor._field.amount.y > .5)
        if rig.phase == Attention.Balloons.Phase.RISE and rig.lift > .36:
            rising = rising or (equipped and actor._field.dangle > .8)
        if rig.phase == Attention.Balloons.Phase.HOVER:
            low = minf(low, actor._palms[1].x)
            high = maxf(high, actor._palms[1].x)
        var light_on := rig._beam.visible and rig.is_visible_in_tree()
        pulses += int(light_on and not was_on)
        offs += int(was_on and not light_on)
        if light_on:
            var toward: Vector3 = stage.camera.global_position - rig._torch.global_position
            aimed = aimed and rig._torch.global_basis.z.dot(toward.normalized()) > .995
            if not captured and rig.brightness > .75:
                captured = true
                # At the first bright SOS pulse, check each visible cord against
                # the clip and balloon meshes in their own moving coordinates.
                var clip := rig._cluster.get_node("TetherClip") as MeshInstance3D
                for i in 3:
                    var cord := rig._tethers[i]
                    var balloon := rig._envelopes[i].get_node("HeliumEnvelope") as MeshInstance3D
                    var span := cord.get_aabb()
                    var start_point := clip.to_local(cord.to_global(Vector3.UP * span.position.y))
                    var end_point := balloon.to_local(cord.to_global(Vector3.UP * span.end.y))
                    var envelope := balloon.get_aabb()
                    check(cord.is_visible_in_tree() and clip.get_aabb().has_point(start_point)
                        and envelope.has_point(end_point) and end_point.distance_to(Vector3.UP * envelope.position.y) < .02,
                        "Cord %d reaches from the shared clip to the balloon knot" % (i + 1))
                await _snapshot("balloons")
        was_on = light_on
        await process_frame
    rig.clicked.disconnect(click)
    var geometry := Attention.new(stage.camera, root.get_visible_rect(), desk.island_window_rects())
    check(equipped and rising and fixed and high - low > .10, "The worker clips in, rises straight up and waves the free paw while hovering")
    check(clicks[0] == 10 and pulses >= 9 and offs >= 9 and aimed and captured,
        "Nine distinct SOS flashes click toward the viewer before repeating (%d on, %d off)" % [pulses, offs])
    for i in 9:
        var mark: Vector2i = Attention.Balloons.SOS[i]
        var length := 3 if i in [3, 4, 5] else 1
        var unit := Attention.Balloons.DOT
        check(Attention.Balloons._symbol((mark.x + length - .25) * unit) == i
            and Attention.Balloons._symbol((mark.x + length + .25) * unit) == -1, "SOS mark %d lasts %d units" % [i + 1, length])
    var head: Vector3 = actor.head_center()
    var width: float = stage.camera.unproject_position(head).distance_to(stage.camera.unproject_position(head + stage.camera.global_basis.x * .69))
    check(geometry.balloon_fits(actor, air) and work.attention_air.is_equal_approx(air)
        and actor.attention_offset.length() > 1. and width > size.y * .073,
        "The face and lantern fill the exposed strip even when the rest of the rig is cropped")
    view.assign(Rect2(Vector2(0., size.y * .31), size * Vector2(1., .69)))
    var previous := rig.lift
    var descended := false
    deadline = Time.get_ticks_msec() + 12000
    while rig.lift > .0 and Time.get_ticks_msec() < deadline:
        await process_frame
        if rig.phase == Attention.Balloons.Phase.DESCEND:
            descended = true
            fixed = fixed and rig.lift <= previous and not rig._beam.visible
        fixed = fixed and _at().is_equal_approx(ground) and actor.attention_offset == Vector3.UP * rig.lift
        previous = rig.lift
    check(descended and fixed and actor.attention_offset.is_zero_approx(), "Moving the window turns off the light and lands vertically before the next route")
    check(await _wait(func(): return _showing("balloon_attention") and rig.phase == Attention.Balloons.Phase.HOVER, 22.),
        "An unobstructed sky allows another launch after landing")
    await _snapshot("sky")
    stage.frame_screens(.28, stage.look, stage.distance, 14.)
    check(await _wait(func(): return rig.phase == Attention.Balloons.Phase.DESCEND, 2.),
        "Moving the camera also starts a descent")

func _rain_umbrella() -> void:
    if not await _wait(_showing.bind("rain_umbrella")):
        check(false, "In rain the worker chooses an umbrella with room to open and throw it. " + _describe())
        await _snapshot("umbrella-missed")
        return
    var umbrella: Umbrella = actor._field.umbrella
    var strikes := [0]
    var audible := [false]
    var count_strike := func():
        strikes[0] += 1
        audible[0] = audible[0] or game.sound._voices.any(func(voice):
            return voice.playing and voice.stream == game.sound._FX.attention_thunder)
    umbrella.struck.connect(count_strike)
    var bolt_seen := false
    var flames_seen := false
    var ribs_seen := false
    var throw_seen := false
    var replacement_seen := false
    var captured := false
    var start := _at()
    var smoke_seen := false
    var ignition := false
    var first_bolt := umbrella._bolt.mesh
    var eye := Vector2(stage.camera.global_position.x, stage.camera.global_position.z)
    var first_delay := umbrella.delay
    var jumped := false
    var ran := false
    var low := INF
    var high := -INF
    var deadline := Time.get_ticks_msec() + 44000
    while work.seeking and strikes[0] < 2 and Time.get_ticks_msec() < deadline:
        if actor.assignment == "startled_run" and actor._gait.move > .3:
            if not ran and _at().distance_to(eye) < start.distance_to(eye) - .35:
                ran = true
                await _snapshot("run")
        if not _showing("rain_umbrella"):
            await process_frame
            continue
        if umbrella.wave > .96:
            var paw: Vector3 = actor._palms[1 - umbrella.hand]
            if is_inf(low): await _snapshot("wave")
            low = minf(low, paw.x)
            high = maxf(high, paw.x)
        if not bolt_seen and umbrella._bolt.visible and umbrella.age >= .0:
            bolt_seen = umbrella._bolt.global_position.distance_to(umbrella._umbrella.to_global(Umbrella.TIP)) < .006
            await _snapshot("strike")
        jumped = jumped or (umbrella.fear > .7 and actor.attention_offset.y > .18)
        var burning := umbrella._flames.any(func(flame: MeshInstance3D): return flame.visible)
        flames_seen = flames_seen or burning
        if burning and umbrella.age > .26 and not ignition:
            ignition = true
            await _snapshot("ignition")
        if burning and umbrella.age > .59 and not captured:
            captured = true
            await _snapshot("umbrella")
        if umbrella._smoke.visible and umbrella.age > 1.04 and not smoke_seen:
            smoke_seen = true
            await _snapshot("smoke")
        if not ribs_seen and flames_seen and umbrella._umbrella.visible and not umbrella._canopy.visible:
            ribs_seen = true
            await _snapshot("ribs")
        throw_seen = throw_seen or (umbrella._released and umbrella._umbrella.visible
            and umbrella._umbrella.global_position.distance_to(umbrella._release.origin) > .30)
        replacement_seen = replacement_seen or (throw_seen and umbrella._canopy.visible and umbrella._umbrella.visible)
        await process_frame
    check(high - low > .10 and jumped and ran, "A waving worker jumps and runs toward the viewer on foot after the strike (wave=%.2f, jump=%s, ran=%s)" % [high-low, jumped, ran])
    check(bolt_seen and audible[0], "Thunder sounds when the bolt reaches the umbrella tip")
    check(flames_seen and smoke_seen and ribs_seen, "Fire consumes the cloth and leaves smoking ribs")
    check(umbrella._bolt.mesh != first_bolt, "Each strike follows a new branching channel")
    check(throw_seen and replacement_seen and strikes[0] == 2 and umbrella.delay != first_delay,
        "The worker tosses the frame and opens a new umbrella with a fresh strike delay")
    umbrella.struck.disconnect(count_strike)

    db.settings.reduced_motion = true
    check(await _wait(func(): return (_showing("rain_umbrella") and umbrella.visible and umbrella._canopy.visible
        and not umbrella._bolt.visible and not umbrella._smoke.visible and not umbrella._flames.any(func(flame: MeshInstance3D): return flame.visible))),
        "Reduced motion keeps the umbrella intact and still")
    _weather("Snow")
    check(await _wait(_showing.bind("attention_still")) and not umbrella.visible,
        "Snow cancels the umbrella routine and reduced motion uses a steady raised paw")
    db.settings.reduced_motion = false

func _intersects_head(part: MeshInstance3D, vertices: PackedVector3Array, head: MeshInstance3D) -> bool:
    # Approximate the rounded head in its own pose space so the check follows
    # the character's tilt. A box also includes empty space under the cheeks.
    var bounds := head.get_aabb()
    var to_head := head.global_transform.affine_inverse() * part.global_transform
    var center := bounds.get_center()
    var radii := bounds.size * .5
    for vertex in vertices:
        if ((to_head * vertex - center) / radii).length_squared() < 1.:
            return true
    return false

func _fairy_bottle(agent: Dictionary, view, left: Rect2) -> void:
    var start := _at()
    var walked := false
    var deadline := Time.get_ticks_msec() + 18000
    while not _showing("fairy_bottle") and Time.get_ticks_msec() < deadline:
        if actor._gait.move > .1 and _at().distance_to(start) > .12: walked = true
        await process_frame
    if not _showing("fairy_bottle"):
        check(false, "The fairy has room to fly. " + _describe())
        await _snapshot("fairy-missed")
        return
    var fairy: Attention.Fairy = actor._field.fairy
    var spot := _at()
    print("TAKE fairy ", Engine.get_process_frames(), " ", stage.camera.unproject_position(actor.global_position), " ", fairy.hand)
    check(walked or spot.distance_to(start) < .28, "The agent reaches its mark on foot before opening the bottle")
    var calls: Array[float] = []
    fairy.released.connect(func(): calls.append(fairy.time))
    var still := true
    var in_frame := true
    var cap_off := false
    var emerged := false
    var returned := false
    var playing := false
    var captured := false
    var head: MeshInstance3D = actor._part.Head
    var paw := actor._rig_sides[1 - fairy.hand].hand as MeshInstance3D
    var cork := fairy.stopper.get_node("Cork") as MeshInstance3D
    var paw_vertices: PackedVector3Array = paw.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
    var cork_vertices: PackedVector3Array = cork.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
    var face_clear := true
    deadline = Time.get_ticks_msec() + 36000
    while fairy.age < 2. * Attention.Fairy.PERIOD and Time.get_ticks_msec() < deadline:
        if not _showing("fairy_bottle"): break
        var t := fairy.time
        var lip := fairy.bottle.to_global(Vector3.UP * .24)
        var gap := fairy.stopper.global_position.distance_to(lip)
        still = still and _at().distance_to(spot) < .11
        face_clear = face_clear and not _intersects_head(paw, paw_vertices, head) \
            and not _intersects_head(cork, cork_vertices, head)
        if t > 1.58 and t < 1.76: cap_off = cap_off or gap > .28
        if t >= Attention.Fairy.EXIT - .083 and t <= Attention.Fairy.EXIT + .024:
            emerged = emerged or fairy.sprite.global_position.distance_to(lip) < .10
        if t > 6.62 and t < 7.46:
            returned = returned or (gap < .045 and fairy.sprite.global_position.distance_to(fairy.bottle.global_position) < .05)
        if t > 1.7 and t < 5.91:
            var screen: Vector2 = stage.camera.unproject_position(fairy.sprite.global_position)
            in_frame = in_frame and root.get_visible_rect().has_point(screen)
            for frame: Rect2 in desk.island_window_rects(): in_frame = in_frame and not frame.has_point(screen)
        if t > 1.83 and t < 2.4:
            for voice in game.sound._voices:
                if voice.playing and voice.stream == game.sound._FX.attention_fairy and is_equal_approx(voice.pitch_scale, 1.):
                    playing = true
        if t > 2.61 and not captured:
            captured = true
            await _snapshot("fairy")
        await process_frame
    print("CUT fairy ", Engine.get_process_frames(), " ", calls)
    check(calls.size() == 2 and calls.all(func(t): return absf(t - Attention.Fairy.PLAY) < .11),
        "One voice cue per release, timed to the recording's lead-in")
    check(playing, "The effects mixer plays the supplied MP3 at its recorded pitch")
    check(emerged, "The sprite actually crosses the lip as the first word starts")
    check(cap_off and returned, "The cork comes free and is replaced after the fairy returns")
    check(face_clear, "The cork and paw clear the face during the pull, wave and return")
    check(still and in_frame and fairy.age >= 2. * Attention.Fairy.PERIOD, "The fairy stays clear of windows for two full cycles")
    view.assign(Rect2(.0, .0, root.size.x - .20 * root.size.y, root.size.y))
    check(await _wait(func(): return not fairy.is_visible_in_tree()), "Covering the flight path puts the bottle away")
    view.assign(left)
    db.settings.reduced_motion = true
    check(await _wait(_showing.bind("attention_still")), "Reduced motion replaces the fairy with a quiet paw")
    check(calls.size() == 2, "No calls after the bottle is put away")
    crew.external(agent, "command")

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
    var rain_study := "--rain-study" in OS.get_cmdline_user_args()
    var fairy_study := "--fairy-study" in OS.get_cmdline_user_args()
    if rain_study or fairy_study or U.theme_mode(db.settings) == "dark":
        db.settings.agent_characters = [{"app":"t3","characters":["axolotl"]}]
    _weather("Rain" if rain_study else "Clear")
    stage.arrive("bay", Vector2(4.1, 8.5) if fairy_study else Vector2(0., 7.4), 0.)
    if fairy_study:
        stage.frame_screens(PI, Vector3(.0, 1.15, 10.7), 7.16, 12.)
        crew._ground_turn = 1 # The regular study covers the opening knock.
    if rain_study: stage.frame_screens(0., stage.look, stage.distance, 19.)
    desk.prepare_screens()
    desk.set_process(false)
    game.feeds.set_process(false)
    var client := {"token":"attention-window", "kind":"chrome", "state":"live", "instance":0,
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
    # A real snap survives desktop reflow while the worker walks. A temporary
    # allocation can revert to the client buffer size before the first tap.
    var room: Rect2 = space.room()
    space.drop_title(0, Vector2(room.position.x, room.get_center().y), false, view.bounds.position)
    var left: Rect2 = view.allocated
    check(left.has_area() and await _wait(func(): return view.presented_frame() == left),
        "Snap the test app to the left before the worker arrives")
    var agent := {"token":"attention-agent", "kind":"t3", "state":"live", "instance":0, "computer":space.computer}
    check(crew.external(agent, "question"), "Report a question while another app has focus")
    if not await _wait(func(): return not crew.for_app(agent.token).is_empty()):
        check(false, "The worker arrives for the question")
        await done()
        return
    work = crew.by_visitor[crew.for_app(agent.token)]
    actor = stage.visitors[work.name].actor
    if fairy_study:
        await _fairy_bottle(agent, view, left)
        await done()
        return
    if rain_study:
        await _rain_umbrella()
        await done()
        return
    await _foreground_knock()
    _weather("Rain")
    await process_frame
    check(view.allocated == left and _showing("screen_knock"), "Changing to rain leaves a clear knock routine in place")
    _weather("Clear")

    var first := _at()
    # Leave walkable ground beside the chest for another knock on the left.
    space.unsnap(0)
    view.assign(Rect2(Vector2(size.x * .55, 0.), size * Vector2(.45, 1.)))
    var covered := stage.camera.unproject_position(actor.global_position) as Vector2
    check(desk.island_window_rects().any(func(rect: Rect2): return rect.has_point(covered)),
        "The moved app window covers the original knock position")
    check(await _wait(func(): return _showing("screen_knock") and _at().distance_to(first) > .30),
        "Covering the current spot moves the knock to another available gap")

    stage.frame_screens(0., stage.look, stage.distance, 12.)
    view.assign(Rect2(Vector2(0., size.y * .145), size * Vector2(1., .855)))
    await _balloon_signal(view, size)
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
