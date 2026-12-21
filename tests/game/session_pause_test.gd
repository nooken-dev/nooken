extends "res://qa/ui_test.gd"

var locked := false
var ticks := 0


func exercise() -> void:
    await boot()
    game.db.settings.master = .63
    game.apply_sound_settings()
    var previous := AudioServer.get_bus_volume_linear(0)
    var render := RenderingServer.render_loop_enabled
    var low_power := OS.low_processor_usage_mode
    var sleep := OS.low_processor_usage_mode_sleep_usec
    game.tick.connect(func(_delta: float): ticks += 1)
    var watcher := preload("res://desktop/session_pause.gd").new()
    watcher.setup(game, func(_unfocused: bool): return locked)
    game.add_child(watcher)

    locked = true
    await until(func(): return AudioServer.get_bus_volume_linear(0) < previous - .01)
    check(AudioServer.get_bus_volume_linear(0) > .01 and not paused, "Lock fades the game before pausing it")
    await until(func(): return paused)
    check(paused and not RenderingServer.render_loop_enabled and OS.low_processor_usage_mode,
        "A locked session suspends rendering and uses low-power pacing")
    var stopped := ticks
    await create_timer(.25, true).timeout
    check(ticks == stopped and AudioServer.get_bus_volume_linear(0) < .001,
        "The island stays paused and silent while locked")

    locked = false
    await until(func(): return not paused and absf(AudioServer.get_bus_volume_linear(0) - previous) < .001)
    check(ticks > stopped and absf(AudioServer.get_bus_volume_linear(0) - previous) < .001,
        "Unlock resumes simulation and restores the saved Master level")
    check(RenderingServer.render_loop_enabled == render and OS.low_processor_usage_mode == low_power
        and OS.low_processor_usage_mode_sleep_usec == sleep and game.db.settings.master == .63,
        "The lock pause preserves rendering, pacing and player preferences")

    locked = true
    await until(func(): return paused)
    watcher.queue_free()
    await process_frame
    check(not paused and RenderingServer.render_loop_enabled == render, "Closing the lock observer releases its pause")
    await done()


func until(condition: Callable) -> void:
    var deadline := Time.get_ticks_msec() + 2500
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
