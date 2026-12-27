extends "res://qa/window_occlusion_test.gd"
## Eight independent clients, one active cover and a real Work Focus canvas.
const TOP := 8
const SMALL := Vector2i(158, 94)
const LARGE := Vector2i(848, 448)
const AT := Vector2(64, 92)
var wakeups := 0
var reads := {}
var declined := -1


func _command(action: String, slot: int, argument: String) -> Dictionary:
    if action == "resize": return {"requested":true}
    var result := super._command(action, slot, argument)
    if action == "pump":
        if slot < 0: wakeups += 1
        hidden.erase(declined)
    return result


func desktop_frame(slot: int) -> Array:
    reads[slot] = reads.get(slot, 0) + 1
    return super.desktop_frame(slot)


func _position(id: int) -> Vector2:
    return AT + Vector2(46 + id % 4 * 198, 72 + floori(id / 4.) * 178)


func _covered() -> Array[int]:
    var ids: Array[int] = space.covered_slots()
    ids.sort()
    return ids


func _stack_gates() -> void:
    # Keep testing the other clients when one is at risk.
    var partial = space.views[7]
    partial.place_floating(AT + Vector2(-1, 80), Vector2i.ZERO)
    var capture: SubViewport = space.views[3].begin_capture()
    space.views[2].z_index = 1
    space.views[4].rotation = .02
    feeds.pending_resizes[5] = {"pixels":SMALL, "until":Time.get_ticks_msec()+1800}
    game.modules.crew.workers.test = {"browser_token":"window-6"}
    check(_covered() == [0, 1], "Isolate partial, captured, transformed, configuring and worker-owned siblings")
    game.modules.crew.workers.erase("test")
    feeds.pending_resizes.erase(5)
    space.views[4].rotation = 0.
    space.views[2].z_index = 0
    space.views[3].end_capture(capture)
    partial.place_floating(_position(7), Vector2i.ZERO)
    upper.place_floating(AT + Vector2(100, 0), Vector2i.ZERO)
    check(_covered() == [1, 2, 3, 5, 6, 7], "Two partly exposed clients stay live below the same foreground")
    space.views[1].place_floating(AT + Vector2(0, 72), Vector2i.ZERO)
    check(0 not in _covered(), "Two partially covering siblings cannot jointly suppress a client")
    space.views[1].place_floating(_position(1), Vector2i.ZERO)
    upper.place_floating(AT, Vector2i.ZERO)
    upper.modulate.a = .99
    check(_covered().is_empty(), "No sibling can substitute for a translucent foreground")
    upper.modulate.a = 1.
    root.disable_3d = false
    check(_covered().is_empty(), "Leave the entire stack live with the main camera running")
    root.disable_3d = true
    space.layout_name = "dwindle"
    check(_covered().is_empty(), "Tiled mode bypasses all floating coverage")
    space.layout_name = "floating"


func _companion_gates() -> void:
    # Attach the real companion canvas and its world camera without opening
    # another native window. Probe the scene used by a camera-only output.
    var dock := preload("res://desktop/companion_dock.gd").new()
    dock.hide()
    dock.world_3d = root.find_world_3d()
    for item in [dock.apps, dock.menu_canvas, dock._backdrop, dock._picture]: dock.add_child(item)
    game.companions.add_child(dock)
    game.companions._docks.test = dock
    check(_covered().is_empty(), "Unknown companion state keeps the stack live")
    dock.camera = preload("res://desktop/companion_camera.gd").new()
    dock.add_child(dock.camera)
    check(_covered() == range(TOP), "A world-only camera has no visible app surfaces in Work Focus")
    game.monitors.screens[3].show()
    game.stage.screen_source.test = feeds.texture(5)
    check(3 not in _covered() and 5 not in _covered(), "World monitors and projected textures stay live")
    game.stage.screen_source.erase("test")
    game.monitors.screens[3].hide()
    game.companions._drag_preview = upper
    check(_covered().is_empty(), "A live display drag preview can borrow a client texture")
    game.companions._drag_preview = null
    game.companions._moving = true
    check(_covered().is_empty(), "Moving the game between outputs keeps every source live")
    game.companions._moving = false
    dock.apps.views[4] = space.views[4]
    check(_covered().is_empty(), "An attached companion view blocks the camera-only path")
    dock.apps.views.clear()
    game.companions._docks.erase("test")
    dock.free()


func _color(id: int, serial: int) -> Color:
    return Color8(40 + id * 24, 32 + serial * 20, 230 - id * 20)


func _queue(serial: int, pixels: Vector2i) -> void:
    for id in TOP:
        frames[id] = _packet(pixels, _color(id, serial), serial)


func _first_stack_draw(serial: int, pixels: Vector2i) -> void:
    var rendered := DisplayServer.get_name() != "headless"
    if rendered: await RenderingServer.frame_post_draw
    else: await process_frame
    var canvas := root.get_texture().get_image() if rendered else null
    check(wakeups == 1, "One late pump for every newly exposed client together")
    for id in TOP:
        var view = space.views[id]
        check(feeds.info(id).frames == serial and view.source.size == pixels and view._texture == feeds.texture(id),
            "Exposed client %d publishes and refits on the first draw" % id)
        if rendered:
            var shown := canvas.get_pixelv(Vector2i(view.display_rect.get_center()))
            check(shown.to_html(false) == _color(id, serial).to_html(false), "Current pixels for client %d" % id)


func _live_resize() -> void:
    feeds.info(TOP).resizable = true
    await process_frame
    await process_frame
    _queue(6, SMALL)
    await _after_pump()
    wakeups = 0
    var at: Vector2 = upper.bounds.end
    upper.begin_drag(at, Vector2.ONE, MOUSE_BUTTON_LEFT)
    at -= Vector2(236, 12)
    upper._motion(at)
    check(upper._wayland_drag() and upper.resizing() and _covered().is_empty(), "The first resize sample wakes the stack")
    if DisplayServer.get_name() == "headless": await process_frame
    else:
        await RenderingServer.frame_post_draw
        var canvas := root.get_texture().get_image()
        for id in [3, 7]:
            var shown := canvas.get_pixelv(Vector2i(space.views[id].display_rect.get_center()))
            check(shown.to_html(false) == _color(id, 6).to_html(false), "First resize draw shows client %d" % id)
    check(wakeups == 1 and frames.is_empty(), "A late edge drag publishes all eight buffers together")
    for step in 2:
        var size: Vector2i = upper._requested
        frames[TOP] = _packet(size, Color.TRANSPARENT, step + 2)
        _queue(7 + step, SMALL)
        await create_timer(.06).timeout
        check(upper.source.size == size and not upper.resizing() and frames.is_empty() and _covered().is_empty(),
            "Keep all sources live across configure replies during a drag")
        at += Vector2(34, 4)
        upper._motion(at)
    upper._release_drag(at)
    check(feeds.pending_resizes.has(TOP) and _covered().is_empty(), "Release waits for the last configure reply")
    frames[TOP] = _packet(upper._requested, Color.TRANSPARENT, 4)
    await process_frame
    await process_frame
    check(_covered() == [0, 1, 2, 4, 5, 6], "After resize only the contained subset resumes covered polling")
    upper.place_floating(AT, LARGE)
    frames[TOP] = _packet(LARGE, Color.TRANSPARENT, 5)
    await process_frame
    await process_frame
    check(_covered() == range(TOP), "The restored buffer covers all eight clients again")


func _stack_reveals() -> void:
    feeds._has_apps = true
    feeds.set_process(true)
    _queue(2, SMALL)
    declined = 4
    await process_frame
    await process_frame
    check(feeds.info(4).frames == 2 and frames.size() == TOP - 1,
        "Native coverage can decline just one shared source")
    declined = -1
    _queue(3, SMALL + Vector2i(12, 14))
    reads.clear()
    await process_frame
    await process_frame
    check(reads.keys() == [TOP] and wakeups == 0, "A stable cover only polls the active source")
    await _after_pump()
    upper.hide()
    await _first_stack_draw(3, SMALL + Vector2i(12, 14))
    upper.show()
    _queue(4, SMALL)
    await _after_pump()
    wakeups = 0
    upper.modulate.a = 0.
    await _first_stack_draw(4, SMALL)
    upper.modulate.a = 1.
    _queue(5, SMALL)
    await _after_pump()
    wakeups = 0
    upper.place_floating(AT + Vector2(100, 0), Vector2i.ZERO)
    await process_frame
    check(wakeups == 1 and frames.size() == 6 and not frames.has(0) and not frames.has(4),
        "One batch wakes only the newly visible subset")
    upper.place_floating(AT, Vector2i.ZERO)
    await _live_resize()
    _queue(9, SMALL)
    await _after_pump()
    wakeups = 0
    game.monitors.focus_screen(2)
    await process_frame
    check(wakeups == 1 and frames.is_empty() and feeds.active == 2, "Restacking refreshes every covered client at once")
    game.monitors.focus_screen(TOP)
    await create_timer(.2).timeout
    _queue(10, SMALL)
    await _after_pump()
    reads.clear()
    _client(3, SMALL, Color.GREEN)
    feeds.info(3).token = "replacement"
    upper.hide()
    await process_frame
    check(not reads.has(3) and feeds.info(3).frames == 1 and frames.keys() == [3],
        "The late batch skips a recycled slot without blocking other clients")
    frames.clear()


func exercise() -> void:
    await _start_desktop()
    for id in TOP + 1:
        if not game.monitors.screens.has(id): game.monitors.add_screen()
        _client(id, LARGE if id == TOP else SMALL, Color.TRANSPARENT if id == TOP else Color.BLACK)
    space.set_layout("floating")
    game.monitors.focus_screen(0)
    game.monitors.focus_screen(TOP)
    space.set_focus(true)
    upper = space.views[TOP]
    upper.place_floating(AT, Vector2i.ZERO)
    for id in TOP:
        space.views[id].place_floating(_position(id), Vector2i.ZERO)
    await create_timer(.5).timeout
    check(space.stack.get_child(-1) == upper and upper.id == feeds.active, "The active cover draws last")
    check(_covered() == range(TOP), "The front window covers eight clients in one pass")
    _stack_gates()
    _companion_gates()
    await _stack_reveals()
    await done()
