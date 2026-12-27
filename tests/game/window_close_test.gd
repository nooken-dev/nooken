extends "res://qa/window_occlusion_test.gd"
## The real workspace receives independent close acknowledgements through
## the desktop transport. A Close request alone can leave a document open.
const COUNT := 10
var ended := {}
var detached := false
var pumps := 0


func _command(action: String, slot: int, argument: String) -> Dictionary:
    match action:
        "launch": return {"started":true}
        "bind":
            return {"id":slot, "token":argument, "kind":"editor", "instance":0, "computer":"",
                "state":"starting", "mapped":true, "frames":0}
        "list", "pump":
            var live: Array = game.feeds.clients.values().filter(func(item): return not ended.has(item.token))
            if action == "list": return {"windows":live}
            pumps += 1
            return {"count":live.size() + int(detached), "refresh":game.feeds.clients.values().any(
                func(item): return ended.has(item.token) and item.state != "closed")}
        "info":
            var reply := super._command(action, slot, argument).duplicate(true)
            for item: Dictionary in reply.monitors:
                if not ended.has(item.token): continue
                item.state = "closed"
                item.mapped = false
                if reply.active == item.id: reply.active = -1
            return reply
    return super._command(action, slot, argument)


func _acknowledge(ids: Array) -> void:
    for id in ids: ended[feeds.info(id).token] = true
    await process_frame
    await process_frame


func _presented(id: int) -> bool:
    var view = space.views[id]
    var image: Texture2D = feeds.texture(id)
    return image != null and view.visible and view._texture == image and view.source.size == BACK \
        and game.monitors.screens[id].video.albedo_texture == image


func exercise() -> void:
    await _start_desktop()
    var desk = game.monitors
    var ids := range(COUNT)
    for id in ids:
        if not desk.screens.has(id): desk.add_screen()
        _client(id, BACK, Color.RED)
    feeds.launch("editor")
    space.set_layout("tiled")
    desk.focus_screen(0)
    check(ids.all(_presented), "Ten clients share their published frames with both views")
    for id in ids: space.minimize(id)
    await process_frame
    check(ids.all(space.hidden) and not space.showing and feeds.is_processing(), "Ten minimized apps remain connected")
    for id in ids:
        frames[id] = _packet(BACK, Color.GREEN, 2)
        desk.focus_screen(id)
    await process_frame
    await process_frame
    check(ids.all(_presented) and ids.all(func(id): return feeds.info(id).frames == 2),
        "Restoring all clients publishes fresh frames on their original slots")

    var images := ids.map(func(id): return weakref(feeds.texture(id)))
    space.close_app(0)
    await process_frame
    check(feeds.active == 0 and _presented(0), "A pending close keeps the document in focus")
    feeds.info(1).merge({"modal":true, "parent":"window-0", "opener":"window-0"})
    space.close_app(0)
    check(feeds.active == 1 and _presented(0), "An unsaved-changes dialog keeps its parent alive")
    await _acknowledge([1])
    check(feeds.active == 0 and _presented(0) and not images[1].get_ref(),
        "Closing only the dialog releases its frame and restores the parent")

    # A frame read can discover a close after the pump, before the next workspace poll.
    ended[feeds.info(2).token] = true
    space._next_check = Time.get_ticks_msec() + 125
    feeds.refresh()
    desk._process(0.)
    check(space.views[2].visible and not space.views[2]._texture and not images[2].get_ref(),
        "A closed background window drops its last frame before the next workspace poll")
    space._next_check = 0

    feeds.toggle_stats()
    feeds.stats.hide()
    await _acknowledge(ids)
    check(not space.showing and feeds.active == -1, "Closing the last client returns to the island")
    check(ids.all(func(id): return feeds.info(id).get("state") == "closed" and feeds.info(id).token == "window-%d" % id),
        "Reusable slots keep final state and client identity")
    check(images.all(func(image): return not image.get_ref()), "No feed, flat view or world screen retains a closed frame")
    feeds.stats.begin_measurement(feeds.clients)
    await process_frame
    var report: Dictionary = feeds.stats.finish_measurement(feeds.clients)
    check(report.processing_ms.n > 0 and report.monitors.size() == COUNT, "Stats still report all ten closed slots")
    feeds.toggle_stats()
    check(not feeds.is_processing(), "Closing the stats panel lets idle feeds sleep")

    var reuse: int = space._free(0)
    frames[reuse] = _packet(BACK, Color.BLUE, 1)
    desk.bind_window(reuse, "replacement")
    await process_frame
    await process_frame
    check(reuse == 0 and _presented(reuse) and feeds.active == reuse, "A new binding wakes the same slot with its own frame")
    desk.leave()
    desk.screens[reuse].area = "elsewhere"
    var replacement: WeakRef = weakref(feeds.texture(reuse))
    detached = true
    feeds.launch("editor")
    await _acknowledge([reuse])
    check(not replacement.get_ref(), "Closing off the current island releases both hidden views")
    check(feeds.is_processing(), "A detached native app still receives events")
    detached = false
    var deadline := Time.get_ticks_msec() + 2000
    while feeds.is_processing() and Time.get_ticks_msec() < deadline: await process_frame
    check(not feeds.is_processing(), "With stats off, the last detached exit stops polling")
    detached = true
    var stopped := pumps
    feeds.launch("editor")
    await process_frame
    check(feeds.is_processing() and pumps > stopped, "Launching an unbound app wakes the desktop pump")
    frames[reuse] = _packet(BACK, Color.BLUE, 1)
    desk.bind_window(reuse, "next-document")
    detached = false
    await process_frame
    await process_frame
    check(_presented(reuse) and feeds.active == reuse, "The launched document receives its first frame and keyboard focus")
    # Only Linux supplies the touchpad gesture. Model the pending lift on every platform.
    feeds._finger_slot = reuse
    feeds._finger_at = Time.get_ticks_msec()
    await _acknowledge([reuse])
    check(not feeds.is_processing() and not space.views[reuse]._texture, "The last bound exit also sleeps without stats")
    check(feeds._finger_slot == -1, "Reusing a closed slot cannot send the previous client's pending scroll event")
    await done()
