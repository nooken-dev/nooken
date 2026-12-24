extends RefCounted
## Physical output placement is separate from the in-island computers and apps.

var request: Callable
var _app
var _window: Window


func setup(app) -> void:
    _app = app
    _window = app.get_window()
    if DisplayServer.get_name() == "Wayland" and OS.has_environment("SWAYSOCK") and (
            OS.get_environment("PUFFIN_DEDICATED_DESKTOP") == "1" or
            OS.get_environment("XDG_CURRENT_DESKTOP") == "PuffinBayPortable"):
        request = app.service.request


func managed() -> bool:
    return request.is_valid()


func can_move() -> bool:
    return managed() or (not _window.is_embedded() and (
        DisplayServer.get_name() in ["Windows", "macOS", "X11"] or _wayland_fullscreen()))


func _wayland_fullscreen() -> bool:
    return DisplayServer.get_name() == "Wayland" and OS.get_environment("PUFFIN_WAYLAND_DISPLAYS") == "1"


func restore() -> void:
    if managed():
        await _sway({"action": "restore"})


func read() -> Dictionary:
    if managed(): return await _sway({"action": "read"})
    var outputs := []
    if DisplayServer.get_name() not in ["headless", "web"]:
        for screen in DisplayServer.get_screen_count():
            var size := DisplayServer.screen_get_size(screen)
            var refresh := DisplayServer.screen_get_refresh_rate(screen)
            outputs.append({"name": str(screen), "current_mode": {
                "width": size.x, "height": size.y, "refresh": roundi(maxf(0., refresh) * 1000.)}})
    return {"outputs": outputs, "game": str(_window.current_screen) if can_move() else ""}


func arrange(before: Dictionary, positions: Dictionary) -> Dictionary:
    return await _sway({"action": "arrange", "before": before, "positions": positions})


func open_apps(output: String) -> Dictionary:
    return await _sway({"action": "apps", "output": output})


func move_to(output: String) -> Dictionary:
    if managed(): return await _sway({"action": "move", "output": output})
    if not can_move() or not output.is_valid_int() or int(output) not in range(DisplayServer.get_screen_count()):
        return {"error": "A display changed. Review the connected displays and try again."}
    var screen := int(output)
    if _wayland_fullscreen():
        if _app.windows.is_fullscreen():
            _app.windows.fullscreen.call_deferred(false)
            await _app.windows.fullscreen_settled
            if _app.windows.is_fullscreen():
                return {"error": "The compositor could not move the game to that display."}
        if screen < DisplayServer.get_screen_count(): _window.current_screen = screen
        _app.windows.fullscreen.call_deferred(true)
        await _app.windows.fullscreen_settled
    var mac_fullscreen: bool = OS.get_name() == "macOS" and _app.windows.is_fullscreen()
    if mac_fullscreen: _app.windows.fullscreen(false)
    if not _wayland_fullscreen() and screen < DisplayServer.get_screen_count(): _window.current_screen = screen
    if mac_fullscreen: _app.windows.fullscreen(true)
    var deadline := Time.get_ticks_msec() + 1800
    while _window.current_screen != screen and Time.get_ticks_msec() < deadline:
        await _app.get_tree().process_frame
    if _window.current_screen != screen or (_wayland_fullscreen() and not _app.windows.is_fullscreen()):
        return {"error": "The compositor could not move the game to that display."}
    return await read()


func _sway(command: Dictionary) -> Dictionary:
    command.title = _window.title
    var completed := SignalLatch.new()
    request.call("displays", command, completed.finish)
    return await completed.ready


class SignalLatch extends RefCounted:
    signal ready(result: Dictionary)

    func finish(result: Dictionary) -> void:
        ready.emit.call_deferred(result)
