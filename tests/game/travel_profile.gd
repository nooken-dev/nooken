extends "res://qa/ui_test.gd"
## Time completed draws from a Travel click through the destination reveal.
const ROUTE := ["office", "moon", "island", "moon", "office", "island"]
var _frames := PackedInt64Array()
var _last_frame := 0
var _started := 0
var _arrived := 0


func exercise() -> void:
    if DisplayServer.get_name() == "headless":
        printerr("Travel profiling requires a rendered window.")
        quit(2)
        return
    var path := profile_root().path_join("travel-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
    await boot(path)
    game.force_input = true
    print("TRAVEL_ENV ", JSON.stringify({
        "adapter": RenderingServer.get_video_adapter_name(),
        "renderer": RenderingServer.get_current_rendering_method(),
        "width": root.size.x, "height": root.size.y, "quality": game.stage.light.quality,
    }))
    game.stage.area_changed.connect(_mark_arrival)
    RenderingServer.frame_post_draw.connect(_sample)
    for lap in 3:
        for destination: String in ROUTE:
            await _travel(destination, lap + 1)
            if failures:
                done()
                return
    done()


func _travel(destination: String, lap: int) -> void:
    var origin: String = game.locations.current()
    game.open("islands")
    await create_timer(.35).timeout
    var id := "bay" if destination == "island" else destination
    var button := game.ui.overlay.find_child("TravelDestination_" + id, true, false) as Button
    if not button:
        check(false, "Find Travel destination " + destination)
        return
    await click(button)
    await create_timer(.35).timeout
    button = game.ui.overlay.find_child("VisitLocation", true, false) as Button
    if not button:
        check(false, "Find the Visit action for " + destination)
        return
    await RenderingServer.frame_post_draw
    var pipelines := int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))
    _frames.clear()
    _arrived = 0
    _started = Time.get_ticks_usec()
    _last_frame = _started
    await click(button)
    while game.busy and Time.get_ticks_usec() - _started < 10000000:
        await process_frame
    await create_timer(.24).timeout
    _last_frame = 0
    check(not game.busy and game.locations.current() == destination and _arrived > 0,
        "Travel from %s to %s" % [origin, destination])
    print("TRAVEL_PROFILE ", JSON.stringify({
        "from": origin, "to": destination, "lap": lap, "arrival_us": _arrived - _started,
        "draw_pipelines": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)) - pipelines,
        "frame_us": Array(_frames),
    }))


func _mark_arrival(_previous: String, _area: String) -> void:
    _arrived = Time.get_ticks_usec()


func _sample() -> void:
    if _last_frame == 0: return
    var now := Time.get_ticks_usec()
    _frames.append(now - _last_frame)
    _last_frame = now
