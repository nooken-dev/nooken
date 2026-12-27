extends "res://qa/ui_test.gd"
## Real workspace, native layout and feed publication, with two local RGBA
## sources in place of a Wayland socket. This also runs on the Windows player.
const BACK := Vector2i(240, 140)
const FRONT := Vector2i(560, 380)
const ORIGIN := Vector2(280, 260)
const COVER := Vector2(160, 150)
var feeds
var space
var lower
var upper
var hidden := []
var acknowledge := true
var frames := {}


func _command(action: String, slot: int, argument: String) -> Dictionary:
    match action:
        "focus": return {"active":slot}
        "list": return {"windows":game.feeds.clients.values()}
        "info": return {"active":game.feeds.active,"monitors":game.feeds.clients.values()}
        "pump":
            hidden = JSON.parse_string(argument).map(func(id): return int(id)) if argument and acknowledge else []
            return {"count":game.feeds.clients.size(),"covered":hidden}
    return {}


func desktop_frame(slot: int) -> Array:
    if slot in hidden: return []
    var packet: Array = frames.get(slot, [])
    frames.erase(slot)
    return packet


func _packet(pixels: Vector2i, color: Color, serial: int) -> Array:
    var image := Image.create_empty(pixels.x, pixels.y, false, Image.FORMAT_RGBA8)
    image.fill(color)
    return [pixels, image.get_data(), serial, 0, 0]


func _client(id: int, pixels: Vector2i, color: Color) -> void:
    feeds.clients[id] = {"id":id, "token":"window-%d" % id, "kind":"editor", "instance":id,
        "computer":"", "state":"live", "mapped":true, "title":"Client %d" % id, "frames":1,
        "width":pixels.x, "height":pixels.y, "resizable":false}
    feeds.images[id] = feeds.frame_texture(_packet(pixels, color, 1), null)
    game.monitors.screens[id].present(feeds.info(id), feeds.texture(id))
    space.pages.bind(id, "")


func _gates() -> void:
    upper.place_floating(Vector2(ORIGIN.x + 1., COVER.y), Vector2i.ZERO)
    check(0 not in space.covered_slots(), "One exposed column stays live")
    upper.place_floating(ORIGIN, Vector2i.ZERO)
    check(0 not in space.covered_slots(), "Touching the rounded mask is insufficient")
    upper.place_floating(ORIGIN - Vector2.ONE * upper._radius, Vector2i.ZERO)
    check(0 not in space.covered_slots(), "Coverage leaves clearance for mask antialiasing")
    upper.place_floating(COVER, Vector2i.ZERO)
    var fill: Color = upper._plate.bg_color
    upper._plate.bg_color = Color(fill, .999)
    check(0 not in space.covered_slots(), "A translucent theme cannot cover a client")
    upper._plate.bg_color = fill
    for item in [space, space.stack_clip, space.stack, upper, upper._visual, upper._surface]:
        item.modulate.a = .8
        check(0 not in space.covered_slots(), "Respect opacity on " + str(item.get_path()))
        item.modulate.a = 1.
    upper._surface.self_modulate.a = .8
    check(0 not in space.covered_slots(), "Respect surface opacity")
    upper._surface.self_modulate.a = 1.
    var capture: SubViewport = upper.begin_capture()
    check(0 not in space.covered_slots(), "A panel capture renders outside the window stack")
    upper.end_capture(capture)
    var layer: CanvasLayer = game.monitors.controls
    layer.scale = Vector2(.7, .7)
    check(0 not in space.covered_slots(), "A scaled canvas invalidates the physical mask margin")
    layer.scale = Vector2.ONE
    upper._surface.visibility_layer = 2
    check(0 not in space.covered_slots(), "A separately masked surface cannot be trusted to cover a client")
    upper._surface.visibility_layer = 1
    upper._visual.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
    check(0 not in space.covered_slots(), "A masked drawing group can leave holes in the frame")
    upper._visual.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
    upper._surface.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
    check(0 not in space.covered_slots(), "A mask-only surface draws no fill")
    upper._surface.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
    for view in [lower, upper]:
        view.rotation = .01
        check(0 not in space.covered_slots(), "Transformed windows stay live")
        view.rotation = 0.
        view.position.x += 1.
        check(0 not in space.covered_slots(), "A displaced surface invalidates the frame bounds")
        view.position.x -= 1.
        feeds.pending_resizes[view.id] = {"pixels":BACK,"until":Time.get_ticks_msec()+1800}
        check(0 not in space.covered_slots(), "A pending configure keeps both windows live")
        feeds.pending_resizes.erase(view.id)
        feeds._queued_uploads[view.id] = {}
        check(0 not in space.covered_slots(), "Finish a queued upload before hiding a client")
        feeds._queued_uploads.erase(view.id)
        var image: Texture2D = feeds.images[view.id]
        feeds.images.erase(view.id)
        check(0 not in space.covered_slots(), "Never suppress the first image of a binding")
        feeds.images[view.id] = image
    var width: int = feeds.info(0).width
    feeds.info(0).width += 20
    check(0 not in space.covered_slots(), "Published dimensions must match the displayed texture")
    feeds.info(0).width = width
    feeds.info(0).frames = 0
    check(0 not in space.covered_slots(), "A new client must publish before its slot can be hidden")
    feeds.info(0).frames = 1
    feeds.info(1).erase("mapped")
    check(0 not in space.covered_slots(), "A missing mapping status cannot certify an opaque surface")
    feeds.info(1).mapped = true
    space.views[0] = upper
    check(0 not in space.covered_slots(), "A reused slot must match its bound view")
    space.views[0] = lower
    lower.z_index = 1
    check(0 not in space.covered_slots(), "Explicit Z can put an earlier sibling on top")
    lower.z_index = 0
    space.stack.z_index = -1
    lower.z_as_relative = false
    check(0 not in space.covered_slots(), "Absolute Z can escape an ancestor's stacking order")
    lower.z_as_relative = true
    space.stack.z_index = 0
    feeds.active = 0
    check(0 not in space.covered_slots(), "Never cover the active client during focus handoff")
    feeds.active = 1
    space.layout_name = "tiled"
    check(0 not in space.covered_slots(), "Tiled layouts bypass floating coverage")
    space.layout_name = "floating"
    game.work_focus.active = false
    check(0 not in space.covered_slots(), "Normal island rendering keeps visible windows live")
    game.work_focus.active = true
    root.disable_3d = false
    check(0 not in space.covered_slots(), "An active world camera can still see the clients")
    root.disable_3d = true
    game.monitors._spatial_view = true
    check(0 not in space.covered_slots(), "Visor views stay live")
    game.monitors._spatial_view = false
    space.native_windows.pictures[0] = root
    check(0 not in space.covered_slots(), "Native picture windows stay live")
    space.native_windows.pictures.erase(0)
    game.companions._apps[1] = "other"
    check(0 not in space.covered_slots(), "A window on another output cannot cover a local client")
    game.companions._apps.erase(1)
    game.companions._docks.test = null
    check(0 not in space.covered_slots(), "A companion camera keeps its sources live")
    game.companions._docks.erase("test")
    game.modules.conference_tv._shares.test = {"slot":0}
    check(0 not in space.covered_slots(), "Projected textures stay live")
    game.modules.conference_tv._shares.erase("test")
    game.modules.media.pip_visible = true
    check(0 not in space.covered_slots(), "A media picture can still use a client")
    game.modules.media.pip_visible = false
    game.modules.crew.workers.test = {"browser_token":"window-0"}
    check(0 not in space.covered_slots(), "A worker can still use its browser")
    game.modules.crew.workers.erase("test")
    game.share_picker = upper
    check(0 not in space.covered_slots(), "Sharing keeps the live client available")
    game.share_picker = null
    upper.place_floating(COVER + Vector2(10, 10), Vector2i.ZERO, true)
    check(upper.in_transition() and 0 not in space.covered_slots(), "A tween wakes the client at its first sample")
    upper._finish_settle()
    check(space.covered_slots() == [0], "Occlusion resumes once the tween settles")


func _drag() -> void:
    var at: Vector2 = upper.bounds.get_center()
    upper.begin_drag(at, Vector2.ZERO, MOUSE_BUTTON_LEFT)
    check(0 not in space.covered_slots(), "The initial press wakes the client before any motion")
    upper._motion(at + Vector2(290, 0))


func _first_draw(serial: int, color: Color, label: String) -> void:
    var rendered := DisplayServer.get_name() != "headless"
    if rendered: await RenderingServer.frame_post_draw
    else: await process_frame
    check(feeds.info(0).frames == serial, label + " publishes the newest commit before drawing")
    if rendered:
        var point := Vector2i(lower.display_rect.get_center())
        var shown := root.get_texture().get_image().get_pixelv(point)
        check(shown.to_html(false) == color.to_html(false), label + " shows current pixels on the first draw")


func _after_pump() -> void:
    # Idle timers run after every node's _process, including the feed pump.
    await create_timer(0.).timeout
    check(feeds._process_frame == Engine.get_process_frames() and 0 in hidden and frames.has(0),
        "Reveal starts after a covered poll in the very same frame")


func _steady_cover() -> void:
    # A scene timer can include time spent painting the previous frame.
    # Wait on the actual coverage decision, bounded by the monotonic clock.
    var deadline := Time.get_ticks_msec() + 1000
    while space.covered_slots() != [0] and Time.get_ticks_msec() < deadline:
        await process_frame
    check(space.covered_slots() == [0], "Only the stationary cover can reduce polling")


func _reveals() -> void:
    lower.move_to_front()
    check(0 not in space.covered_slots(), "Restacking takes effect even before keyboard focus changes")
    upper.move_to_front()
    check(0 not in space.covered_slots(), "Restacking back immediately keeps both clients live")
    await _steady_cover()
    feeds._has_apps = true
    feeds.set_process(true)
    frames[0] = _packet(BACK, Color.GREEN, 2)
    await process_frame
    await process_frame
    check(feeds.info(0).frames == 1, "The covered client keeps its last published texture")
    game.monitors.focus_screen(0)
    check(0 not in space.covered_slots() and feeds.active == 0, "Raising immediately restores normal polling")
    await _first_draw(2, Color.GREEN, "Raise")
    for id in [1,0,1,0,1]:
        game.monitors.focus_screen(id)
        check(feeds.active == id and space.covered_slots().is_empty(), "Rapid raises keep both clients live")
        await process_frame
    await _steady_cover()
    frames[0] = _packet(BACK, Color.BLUE, 3)
    await process_frame
    check(feeds.info(0).frames == 2, "The next frame is waiting behind the cover")
    # The client can hand a drag to the host after the regular feed pump.
    await _after_pump()
    _drag()
    await _first_draw(3, Color.BLUE, "Late drag")
    upper.cancel()
    await process_frame
    frames[0] = _packet(BACK, Color.RED, 4)
    await process_frame
    check(feeds.info(0).frames == 3, "Cancelling the drag restores coverage")
    await _after_pump()
    game.monitors.focus_screen(0)
    await _first_draw(4, Color.RED, "Late raise")
    game.monitors.focus_screen(1)
    await _steady_cover()
    acknowledge = false
    frames[0] = _packet(BACK, Color.GREEN, 5)
    await process_frame
    await process_frame
    check(feeds.info(0).frames == 5, "A pump that declines coverage still receives full polling")
    acknowledge = true
    var size := BACK + Vector2i(32, 24)
    frames[0] = _packet(size, Color.BLUE, 6)
    await _after_pump()
    game.monitors.focus_screen(0)
    await _first_draw(6, Color.BLUE, "Late raise after a client-initiated resize")
    check(lower.source.size == size, "A resized client reveals its new native size immediately")
    game.monitors.focus_screen(1)
    await _steady_cover()
    frames[0] = _packet(BACK, Color.GREEN, 7)
    await _after_pump()
    lower.move_to_front()
    await _first_draw(7, Color.GREEN, "Restack before focus after a client-initiated resize")
    upper.move_to_front()
    await _steady_cover()
    frames[0] = _packet(size, Color.RED, 8)
    await _after_pump()
    upper.modulate.a = 0.
    await _first_draw(8, Color.RED, "Late opacity change after a client-initiated resize")
    upper.modulate.a = 1.
    frames[0] = _packet(BACK, Color.BLUE, 9)
    await _after_pump()
    _drag()
    await _first_draw(9, Color.BLUE, "Late drag after a client-initiated resize")
    upper.cancel()
    frames[0] = _packet(size, Color.GREEN, 10)
    await _after_pump()
    upper.place_floating(ORIGIN + Vector2(200, 0), Vector2i.ZERO)
    await _first_draw(10, Color.GREEN, "Programmatic move after a client-initiated resize")
    upper.place_floating(COVER, Vector2i.ZERO)
    frames[0] = _packet(BACK, Color.RED, 11)
    await _after_pump()
    upper.hide()
    await _first_draw(11, Color.RED, "Late hide after a client-initiated resize")


func _start_desktop() -> void:
    await boot("", func(app):
        app.feeds.nested = true
        app.feeds.desktop_command_override = _command)
    feeds = game.feeds
    space = game.monitors.workspace
    feeds.native = self
    feeds._patches = false
    feeds._threaded_patches = false
    game.monitors.prepare_screens()


func exercise() -> void:
    await _start_desktop()
    _client(0, BACK, Color.RED)
    # A transparent client depends on the frame fill for opaque coverage.
    _client(1, FRONT, Color.TRANSPARENT)
    space.set_layout("floating")
    game.monitors.focus_screen(0)
    game.monitors.focus_screen(1)
    space.set_focus(true)
    lower = space.views[0]
    upper = space.views[1]
    lower.place_floating(ORIGIN, Vector2i.ZERO)
    upper.place_floating(COVER, Vector2i.ZERO)
    await create_timer(.4).timeout
    check(upper.visible and lower.visible and upper.bounds.grow(-32.).encloses(lower.bounds),
        "Two visible floating windows, %s enclosing %s" % [upper.bounds, lower.bounds])
    check(feeds.active == 1 and upper.get_index() > lower.get_index(), "The covering window has focus and is on top")
    check(space.covered_slots() == [0], "Only the enclosed client requests covered polling")
    _gates()
    await _reveals()
    await done()
