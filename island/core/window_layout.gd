extends RefCounted
## Native windows use client pixels, including on a high-DPI monitor.
## Keep the free space on each side as a fraction of the usable work area.
## No monitor name, absolute desktop position or content goes in the save.
const MAIN = "island"
const WEB = "web"
const FILM = "film"
const MIN_MAIN = Vector2i(1000, 654)
const DEFAULT = Vector2i(1600, 960)
var enabled := false
var positions: Dictionary = {}
var main: Window
var _was_maximized := false


func setup(window: Window, settings: Dictionary, isolated: bool) -> void:
    main = window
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
        win.min_size = MIN_MAIN.min((work.size - frame.size).max(Vector2i.ONE))
        proposed.position = work.get_center() - proposed.size / 2
    var target := fit(work, frame, win.min_size, proposed, saved)
    if win.size != target.size:win.size = target.size
    if win.position != target.position:win.position = target.position
    if key == MAIN and valid(saved) and saved[5]:
        win.mode = Window.MODE_MAXIMIZED


func fullscreen(value: bool) -> void:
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
