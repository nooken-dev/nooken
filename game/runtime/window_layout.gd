extends RefCounted
## Native windows use client pixels, including on a high-DPI monitor.
## Keep the free space on each side as a fraction of the usable work area.
## No monitor name, absolute desktop position or content goes in the save.
signal fullscreen_settled

const HOST := &"NookenHostWindow"
const MAIN = "island"
const FILM = "film"
const MIN_MAIN = Vector2i(1000, 654)
const DEFAULT = Vector2i(1600, 960)
const Config := preload("res://config/game_config.gd")
var enabled := false
var positions: Dictionary = {}
var main: Window
var _was_maximized := false
var _wayland := false
var _switch
var _mac_frame := Rect2i()
var _mac_borderless := false


func setup(window: Window, settings: Dictionary, isolated: bool) -> void:
    main = window
    _wayland = not main.is_embedded() and DisplayServer.get_name() == "Wayland" and ClassDB.class_exists(HOST)
    if _wayland: _switch = ClassDB.instantiate(HOST)
    if isolated or main.is_embedded() or DisplayServer.get_name() != "Windows":
        return
    if "--reset-windows" in OS.get_cmdline_user_args():
        settings.erase("window_layout")
        settings.fullscreen = false
    var saved: Variant = settings.get("window_layout", {})
    if saved is Dictionary:
        positions = saved
    settings.window_layout = positions
    enabled = true
    restore(MAIN, main)
    remember(MAIN, main)
    if settings.get("fullscreen", false):
        fullscreen(true)


static func configured_minimum() -> Vector2i:
    return Vector2i(Config.integer("display.window","minimum_width",MIN_MAIN.x,640,3840),
        Config.integer("display.window","minimum_height",MIN_MAIN.y,400,2160))


func apply_minimum() -> void:
    var minimum := configured_minimum()
    if enabled:
        var work := DisplayServer.screen_get_usable_rect(main.current_screen)
        var frame := (main.get_size_with_decorations() - main.size).max(Vector2i.ZERO)
        if work.has_area(): minimum = ClassDB.class_call_static(HOST, &"minimum", work, frame, minimum)
    main.min_size = minimum


static func valid(value: Variant) -> bool:
    return ClassDB.class_call_static(HOST, &"valid", value)


static func screen_slot(saved: Variant, fallback: int, count: int) -> int:
    return ClassDB.class_call_static(HOST, &"screen_slot", saved, fallback, count)


static func fit(work: Rect2i, frame: Rect2i, minimum: Vector2i, proposed: Rect2i, saved: Variant) -> Rect2i:
    return ClassDB.class_call_static(HOST, &"fit", work, frame, minimum, proposed, saved)


static func store_rect(index: int, work: Rect2i, outside: Rect2i, client: Vector2i) -> Array:
    return ClassDB.class_call_static(HOST, &"store_rect", index, work, outside, client)


func remember(key: String, win: Window) -> void:
    if not enabled or not is_instance_valid(win) or not win.visible:return
    if win.mode == Window.MODE_MAXIMIZED:
        if key == MAIN:
            positions[key] = ClassDB.class_call_static(HOST, &"maximize", positions.get(key), win.current_screen, DEFAULT)
        return
    # Never save minimized coordinates or a temporary theater window.
    if win.mode != Window.MODE_WINDOWED:return
    var i := win.current_screen
    if i < 0 or i >= DisplayServer.get_screen_count():return
    var work := DisplayServer.screen_get_usable_rect(i)
    var outer := Rect2i(win.get_position_with_decorations(), win.get_size_with_decorations())
    if not work.intersects(outer) or not win.size.x or not win.size.y:return
    positions[key] = store_rect(i, work, outer, win.size)


func restore(key: String, win: Window) -> void:
    if not enabled or win.mode != Window.MODE_WINDOWED:return
    var saved: Variant = positions.get(key)
    var index := screen_slot(saved, main.current_screen, DisplayServer.get_screen_count())
    var work := DisplayServer.screen_get_usable_rect(index)
    if not work.has_area():return
    if win.current_screen != index:
        win.current_screen = index
    var frame := Rect2i((win.position - win.get_position_with_decorations()).max(Vector2i.ZERO),
        (win.get_size_with_decorations() - win.size).max(Vector2i.ZERO))
    var proposed := Rect2i(win.position, win.size)
    if key == MAIN:
        win.min_size = ClassDB.class_call_static(HOST, &"minimum", work, frame.size, configured_minimum())
        proposed.position = work.get_center() - proposed.size / 2
    var target := fit(work, frame, win.min_size, proposed, saved)
    if win.size != target.size:win.size = target.size
    if win.position != target.position:win.position = target.position
    if key == MAIN and valid(saved) and saved[5]:
        win.mode = Window.MODE_MAXIMIZED


func _actual_fullscreen() -> bool:
    return _mac_frame.has_area() or main.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


func is_fullscreen() -> bool:
    return _switch.requested(_actual_fullscreen()) if _wayland else _actual_fullscreen()


func set_vsync(enabled: bool) -> void:
    # WSLg's Dozen falls back to FIFO when asked for immediate presentation.
    # Our Wayland build uses MAILBOX for Intel iGPUs and gates it with
    # frame callbacks when synchronized. Both modes keep the same swapchain.
    var intel := _wayland and OS.get_environment("NOOKEN_WSLG") != "1" and \
        RenderingServer.get_current_rendering_driver_name().to_lower() == "vulkan" and \
        RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU and \
        RenderingServer.get_video_adapter_vendor() == "Intel"
    var mailbox := intel or OS.get_environment("NOOKEN_DOZEN") == "1"
    var fast := DisplayServer.VSYNC_MAILBOX if mailbox else DisplayServer.VSYNC_DISABLED
    var target := DisplayServer.VSYNC_ENABLED if enabled else fast
    if target != DisplayServer.window_get_vsync_mode():
        DisplayServer.window_set_vsync_mode(target)


func fullscreen(value: bool) -> void:
    if OS.get_name() == "macOS" and main.mode not in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
        _mac_fullscreen(value)
        return
    if _wayland:
        if _switch.request(value): _switch_wayland()
        return
    if value:
        _was_maximized = main.mode == Window.MODE_MAXIMIZED
        remember(MAIN, main)
        main.mode = Window.MODE_FULLSCREEN
    else:
        main.mode = Window.MODE_WINDOWED
        if enabled:
            restore(MAIN, main)
        elif _was_maximized:
            main.mode = Window.MODE_MAXIMIZED


# macOS native fullscreen creates a different Space and hides the Mac
# windows the player is using. Keep the game and its source windows together.
func _mac_fullscreen(value: bool) -> void:
    if value == _mac_frame.has_area(): return
    if value:
        var screen := main.current_screen
        var target := Rect2i(DisplayServer.screen_get_position(screen), DisplayServer.screen_get_size(screen))
        # The Mac desktop bridge hides the menu bar and Dock while active.
        # Using the work area here makes AppKit treat the window as zoomed.
        if not target.has_area(): return
        _was_maximized = main.mode == Window.MODE_MAXIMIZED
        if _was_maximized: main.mode = Window.MODE_WINDOWED
        _mac_frame = Rect2i(main.position,main.size)
        _mac_borderless = main.borderless
        main.borderless = true
        main.size = target.size
        main.position = target.position
    else:
        main.size = _mac_frame.size
        main.borderless = _mac_borderless
        main.position = _mac_frame.position
        _mac_frame = Rect2i()
        if _was_maximized: main.mode = Window.MODE_MAXIMIZED
    fullscreen_settled.emit()


# Only request a new fullscreen output when the private engine supports it.
# Each host operation returns before Rust inspects the live outputs again.
func move_wayland(screen: int) -> bool:
    if not _switch.begin_transfer(screen, OS.get_environment("NOOKEN_WAYLAND_RETARGET") == "1"): return false
    while true:
        var action: String = _switch.transfer_action(main.current_screen, DisplayServer.get_screen_count(),
            is_fullscreen(), Time.get_ticks_msec())
        match action:
            "Arrived": return true
            "Retarget":
                main.current_screen = screen
                await main.get_tree().process_frame
            "Wait": await main.get_tree().process_frame
            "Leave", "Enter", "Restore":
                if action == "Enter": main.current_screen = screen
                fullscreen.call_deferred(action != "Leave")
                await fullscreen_settled
                if action == "Restore": return false
            _: return false
    return false


# xdg_toplevel.configure acknowledges a request asynchronously. A second F11
# must reverse the pending request, even if the reported mode has not changed.
func _switch_wayland() -> void:
    while true:
        var client := main.size if main.mode == Window.MODE_WINDOWED else Vector2i.ZERO
        var remove_frame := OS.get_environment("NOOKEN_WSLG") == "1" and not main.borderless
        var entering: Variant = _switch.begin(_actual_fullscreen(), client, main.mode == Window.MODE_MAXIMIZED, remove_frame)
        if entering == null: break
        if entering and remove_frame: main.borderless = true
        main.mode = Window.MODE_FULLSCREEN if entering else Window.MODE_WINDOWED
        var deadline := Time.get_ticks_msec() + 1800
        # Godot can queue the size change for the next frame even after a configure.
        await main.get_tree().process_frame
        while _actual_fullscreen() != entering and Time.get_ticks_msec() < deadline:
            await main.get_tree().process_frame
        var restore: Dictionary = _switch.complete(_actual_fullscreen())
        if restore.is_empty(): continue
        if main.mode == Window.MODE_WINDOWED and restore.size != Vector2i.ZERO:
            main.size = restore.size
        if restore.decorations: main.borderless = false
        if restore.maximized and main.mode == Window.MODE_WINDOWED:
            main.mode = Window.MODE_MAXIMIZED
    fullscreen_settled.emit()
