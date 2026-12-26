extends "res://qa/ui_test.gd"
## Requires a windowed Wayland compositor, not a fullscreen-only kiosk.
const Agent = preload("res://desktop/agent_game.gd")

func settle(mode: int) -> void:
    var deadline := Time.get_ticks_msec() + 3000
    while root.mode != mode and Time.get_ticks_msec() < deadline:
        await process_frame
    await create_timer(.18).timeout
    check(root.mode == mode, "Compositor accepted mode %d" % mode)

func exercise() -> void:
    var path := OS.get_environment("NOOKEN_WAYLAND_QA")
    if not OS.is_debug_build() or not path.is_absolute_path() or not path.get_file().begins_with("wayland-check.") \
            or DisplayServer.get_name() != "Wayland" or DirAccess.dir_exists_absolute(path.path_join("island")):
        quit(2)
        return
    await boot(path.path_join("island"))
    var options = game.modules.options
    var wslg := OS.get_environment("NOOKEN_WSLG") == "1"
    # Tiling compositors can report maximized for a window they manage.
    var initial := root.mode
    check(initial in [Window.MODE_MAXIMIZED,Window.MODE_WINDOWED], "Start with a managed window")
    var original := root.size
    var frame := root.borderless
    await keyboard(KEY_ESCAPE)
    await click(game.ui.overlay.find_child("SettingsGraphics",true,false))
    check(game.mode == "settings", "Open the island's display preferences")
    for i in 2:
        if i == 1 and initial == Window.MODE_WINDOWED:
            root.size = Vector2i(1216,720)
            await create_timer(.2).timeout
            original = root.size
        await keyboard(KEY_F11)
        await settle(Window.MODE_FULLSCREEN)
        check(root.borderless == (frame or wslg), "Remove the WSLg title and shadow surfaces")
        check(options._switches.fullscreen.text == "On" and db.settings.fullscreen,
            "F11 and display preferences agree after the configure event")
        if i == 0:
            for enabled in [false,true]:
                game.set_vsync(enabled)
                var stayed := true
                for tick in 12:
                    await process_frame
                    stayed = stayed and root.mode == Window.MODE_FULLSCREEN
                var sync := DisplayServer.window_get_vsync_mode()
                check(stayed and (sync == DisplayServer.VSYNC_ENABLED) == enabled,
                    "VSync changes keep the game in fullscreen")
        await click(options._switches.fullscreen)
        await settle(initial)
        check(root.size == original and root.borderless == frame, "Restore the user's window and frame at %s" % original)
        check(options._switches.fullscreen.text == "Off" and not db.settings.fullscreen,
            "Settings and saved preference return to windowed")
    var result := Agent._set_graphics(game, {"fullscreen":true})
    check(result.get("fullscreen",false), "Live agent command acknowledges the requested mode")
    await settle(Window.MODE_FULLSCREEN)
    await keyboard(KEY_F11)
    await settle(initial)
    check(root.size == original and root.borderless == frame, "F11 reverses the agent request")
    game.windows.fullscreen(true)
    game.windows.fullscreen(false)
    await create_timer(.45).timeout
    check(root.mode == initial and root.borderless == frame and root.size == original,
        "Back-to-back toggles keep the final request")
    root.mode = Window.MODE_MAXIMIZED
    await create_timer(.25).timeout
    if root.mode == Window.MODE_MAXIMIZED:
        await keyboard(KEY_F11)
        await settle(Window.MODE_FULLSCREEN)
        await keyboard(KEY_F11)
        await settle(Window.MODE_MAXIMIZED)
        check(root.borderless == frame, "Restore the maximized window's frame")
    await done()
