extends SceneTree
## Leave different amounts of Wayland traffic pending when the display server shuts down.


func _initialize() -> void:
    _exercise.call_deferred()


func _exercise() -> void:
    await RenderingServer.frame_post_draw
    if DisplayServer.get_name().to_lower() != "wayland" or DisplayServer.get_screen_count() != 2:
        push_error("Expected two private Wayland outputs.")
        quit(1)
        return
    var frames := int(OS.get_cmdline_user_args()[0])
    DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
    DisplayServer.window_set_current_screen(1)
    for step in frames:
        await RenderingServer.frame_post_draw
        DisplayServer.window_set_current_screen(step % 2)
    quit()


func _finalize() -> void:
    var frames := int(OS.get_cmdline_user_args()[0])
    if frames % 2:
        # Saturate the low-priority queue at script exit. Use the OS singleton
        # so no callback can depend on scene nodes that are being destroyed.
        for task in 12:
            WorkerThreadPool.add_task(OS.delay_msec.bind(35), false, "Shutdown probe")
    print("Wayland shutdown requested after ", frames, " extra frames")
