extends "res://qa/ui_test.gd"

const SessionPause := preload("res://desktop/session_pause.gd")
var desktop_state := SessionPause.UNLOCKED
var idle_renderer := false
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
    var watcher := SessionPause.new()
    watcher.setup(game, func(_unfocused: bool): return desktop_state, func(): idle_renderer = true)
    game.add_child(watcher)

    desktop_state = SessionPause.LOCKING
    await until(func(): return idle_renderer)
    check(idle_renderer and not RenderingServer.render_loop_enabled and not paused,
        "The locker waits for rendering to stop before covering the game")
    check(absf(AudioServer.get_bus_volume_linear(0) - previous) < .001,
        "A lock request leaves the game audio playing until the compositor locks")
    desktop_state = SessionPause.UNLOCKED
    await until(func(): return RenderingServer.render_loop_enabled == render)
    check(RenderingServer.render_loop_enabled == render and not paused and absf(AudioServer.get_bus_volume_linear(0) - previous) < .001,
        "A cancelled lock restores rendering and leaves the audio alone")
    desktop_state = SessionPause.LOCKING
    idle_renderer = false
    await until(func(): return idle_renderer)
    desktop_state = SessionPause.LOCKED
    await until(func(): return AudioServer.get_bus_volume_linear(0) < previous - .01)
    check(AudioServer.get_bus_volume_linear(0) > .01 and not paused, "Lock fades the game before pausing it")
    await until(func(): return paused)
    check(paused and not RenderingServer.render_loop_enabled and OS.low_processor_usage_mode,
        "A locked session suspends rendering and uses low-power pacing")
    var stopped := ticks
    await create_timer(.25, true).timeout
    check(ticks == stopped and AudioServer.get_bus_volume_linear(0) < .001,
        "The island stays paused and silent while locked")

    desktop_state = SessionPause.UNLOCKED
    await until(func(): return not paused and absf(AudioServer.get_bus_volume_linear(0) - previous) < .001)
    check(ticks > stopped and absf(AudioServer.get_bus_volume_linear(0) - previous) < .001,
        "Unlock resumes simulation and restores the saved Master level")
    check(RenderingServer.render_loop_enabled == render and OS.low_processor_usage_mode == low_power
        and OS.low_processor_usage_mode_sleep_usec == sleep and game.db.settings.master == .63,
        "The lock pause preserves rendering, pacing and player preferences")

    desktop_state = SessionPause.LOCKED
    await until(func(): return paused)
    watcher.queue_free()
    await process_frame
    check(not paused and RenderingServer.render_loop_enabled == render, "Closing the lock observer releases its pause")
    await done()


func until(condition: Callable) -> void:
    var deadline := Time.get_ticks_msec() + 2500
    while not condition.call() and Time.get_ticks_msec() < deadline:
        await process_frame
