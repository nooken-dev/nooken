extends RefCounted
## Native windows use client pixels, including on a high-DPI monitor.
## Keep the free space on each side as a fraction of the usable work area.
## No monitor name, absolute desktop position or content goes in the save.
signal fullscreen_settled

const MAIN = "island"
const WEB = "web"
const FILM = "film"
const MIN_MAIN = Vector2i(1000, 654)
const DEFAULT = Vector2i(1600, 960)
const Config := preload("res://config/game_config.gd")
var enabled := false
var positions: Dictionary = {}
var main: Window
var _was_maximized := false
var _wayland := false
var _changing := false
var _target_fullscreen := false
var _restore_frame := false
var _window_size := Vector2i.ZERO
var _mac_frame := Rect2i()
var _mac_borderless := false


func setup(window: Window, settings: Dictionary, isolated: bool) -> void:
    main = window
    _wayland = not main.is_embedded() and DisplayServer.get_name() == "Wayland"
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
        if work.has_area(): minimum = minimum.min((work.size - frame).max(Vector2i.ONE))
    main.min_size = minimum


static func valid(value: Variant) -> bool:
    if not value is Array or value.size() != 6 or not value[5] is bool:
        return false
    for i in 5:
        if not (value[i] is int or value[i] is float) or not is_finite(float(value[i])):
            return false
    if value[0] < 0 or value[0] > 256 or value[0] != floorf(value[0]):
        return false
    for i in [1, 2]:
        if value[i] < 0. or value[i] > 1.:return false
    for i in [3, 4]:
        if value[i] < 1 or value[i] > 65536:return false
    return true


static func screen_slot(saved: Variant, fallback: int, count: int) -> int:
    if valid(saved) and int(saved[0]) < count:
        return int(saved[0])
    return clampi(fallback, 0, maxi(0, count - 1))


# Frame.position is the top-left inset, frame.size the sum of both insets.
static func fit(work: Rect2i, frame: Rect2i, minimum: Vector2i, proposed: Rect2i,
        saved: Variant) -> Rect2i:
    var available := (work.size - frame.size).max(Vector2i.ONE)
    var start := work.position + frame.position
    var desired := proposed.size
    var restore_size := valid(saved)
    if restore_size:
        desired = Vector2i(int(saved[3]), int(saved[4]))
    var client := desired.max(minimum).min(available)
    var travel := available - client
    var pos := proposed.position.clamp(start, start + travel)
    if restore_size:
        pos = start + Vector2i((Vector2(travel) * Vector2(saved[1], saved[2])).round())
    return Rect2i(pos, client)


static func store_rect(index: int, work: Rect2i, outside: Rect2i, client: Vector2i) -> Array:
    var free := work.size - outside.size
    var offset := outside.position - work.position
    var x := clampf(float(offset.x) / free.x, 0., 1.) if free.x > 0 else .5
    var y := clampf(float(offset.y) / free.y, 0., 1.) if free.y > 0 else .5
    return [index, x, y, client.x, client.y, false]


func remember(key: String, win: Window) -> void:
    if not enabled or not is_instance_valid(win) or not win.visible:return
    if win.mode == Window.MODE_MAXIMIZED:
        if key == MAIN:
            var saved: Variant = positions.get(key)
            if not valid(saved):
                saved = [win.current_screen, .5, .5, DEFAULT.x, DEFAULT.y, true]
            saved[0] = win.current_screen
            saved[5] = true
            positions[key] = saved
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
        win.min_size = configured_minimum().min((work.size - frame.size).max(Vector2i.ONE))
        proposed.position = work.get_center() - proposed.size / 2
    var target := fit(work, frame, win.min_size, proposed, saved)
    if win.size != target.size:win.size = target.size
    if win.position != target.position:win.position = target.position
    if key == MAIN and valid(saved) and saved[5]:
        win.mode = Window.MODE_MAXIMIZED


func _actual_fullscreen() -> bool:
    return _mac_frame.has_area() or main.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


func is_fullscreen() -> bool:
    return _target_fullscreen if _changing else _actual_fullscreen()


func set_vsync(enabled: bool) -> void:
    # WSLg's Dozen falls back to FIFO when asked for immediate presentation.
    # Our Wayland build uses MAILBOX for Intel iGPUs and gates it with
    # frame callbacks when synchronized. Both modes keep the same swapchain.
    var intel := _wayland and OS.get_environment("PUFFIN_WSLG") != "1" and \
        RenderingServer.get_current_rendering_driver_name().to_lower() == "vulkan" and \
        RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU and \
        RenderingServer.get_video_adapter_vendor() == "Intel"
    var mailbox := intel or OS.get_environment("PUFFIN_DOZEN") == "1"
    var fast := DisplayServer.VSYNC_MAILBOX if mailbox else DisplayServer.VSYNC_DISABLED
    var target := DisplayServer.VSYNC_ENABLED if enabled else fast
    if target != DisplayServer.window_get_vsync_mode():
        DisplayServer.window_set_vsync_mode(target)


func fullscreen(value: bool) -> void:
    if OS.get_name() == "macOS" and main.mode not in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
        _mac_fullscreen(value)
        return
    if _wayland:
        _target_fullscreen = value
        if not _changing:
            _switch_wayland()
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


# xdg_toplevel.configure acknowledges a request asynchronously. A second F11
# must reverse the pending request, even if the reported mode has not changed.
func _switch_wayland() -> void:
    _changing = true
    while _target_fullscreen != _actual_fullscreen():
        var entering := _target_fullscreen
        if entering:
            _was_maximized = main.mode == Window.MODE_MAXIMIZED
            _window_size = main.size if main.mode == Window.MODE_WINDOWED else Vector2i.ZERO
            # On WSLg, leaving libdecor's shadow and title subsurfaces alive
            # with null buffers can leave the old window outline over the game.
            # Destroy both before requesting the new fullscreen geometry.
            _restore_frame = OS.get_environment("PUFFIN_WSLG") == "1" and not main.borderless
            if _restore_frame:
                main.borderless = true
        main.mode = Window.MODE_FULLSCREEN if entering else Window.MODE_WINDOWED
        var deadline := Time.get_ticks_msec() + 1800
        # Wait at least one frame for the engine to apply queued size changes.
        await main.get_tree().process_frame
        while _actual_fullscreen() != entering and Time.get_ticks_msec() < deadline:
            await main.get_tree().process_frame
        var active := _actual_fullscreen()
        if not active:
            # A 0x0 configure lets us choose the windowed size. Otherwise
            # Godot may reuse the fullscreen buffer dimensions for the window.
            if main.mode == Window.MODE_WINDOWED and _window_size != Vector2i.ZERO:
                main.size = _window_size
            if _restore_frame:
                main.borderless = false
            if _was_maximized and main.mode == Window.MODE_WINDOWED:
                main.mode = Window.MODE_MAXIMIZED
            _restore_frame = false
            _window_size = Vector2i.ZERO
        if active != entering:
            break # The compositor declined this request.
    _changing = false
    fullscreen_settled.emit()
