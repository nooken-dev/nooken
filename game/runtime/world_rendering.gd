extends RefCounted

const Config := preload("res://config/game_config.gd")
const SECTION := "world.rendering"

var drawing := true
var sample_fps := 0
var _viewport: RID
var _update_mode := RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE
var _wayland_callbacks := false
var _room_fps := 0
var _outdoor_fps := 0
var _room_delay_usec := 0
var _outdoor_delay_usec := 0
var _last_activity := 0
var _next_draw := 0
var _host_visible := true
var _sample_start := 0
var _sample_frames := 0
var _fps := 0


func setup(viewport: Viewport) -> void:
    if DisplayServer.get_name() == "headless": return
    _viewport = viewport.get_viewport_rid()
    _update_mode = RenderingServer.viewport_get_update_mode(_viewport)
    _wayland_callbacks = DisplayServer.get_name() == "Wayland" and OS.get_environment("PUFFIN_WAYLAND_NATIVE_FIFO") != "1"
    RenderingServer.frame_pre_draw.connect(_count_draw)
    configure()


func configure() -> void:
    _room_fps = Config.integer(SECTION, "room_idle_fps", 30, 0, 60)
    _outdoor_fps = Config.integer(SECTION, "outdoor_idle_fps", 48, 0, 60)
    _room_delay_usec = roundi(Config.number(SECTION, "room_idle_seconds", 1.25, .25, 10.) * 1000000.)
    _outdoor_delay_usec = roundi(Config.number(SECTION, "outdoor_idle_seconds", 2., .25, 10.) * 1000000.)
    wake()


func enabled() -> bool:
    return (_room_fps > 0 or _outdoor_fps > 0) and _viewport.is_valid()


func is_idling() -> bool:
    return _next_draw > 0


func set_host_visible(visible: bool) -> void:
    if visible == _host_visible: return
    _host_visible = visible
    if visible: wake()
    else: _set_drawing(false)


func stop() -> void:
    if not _viewport.is_valid(): return
    wake()
    RenderingServer.frame_pre_draw.disconnect(_count_draw)
    _viewport = RID()


func wake(now := -1) -> void:
    if not _viewport.is_valid(): return
    _last_activity = Time.get_ticks_usec() if now < 0 else now
    _next_draw = 0
    _set_drawing(true)


func pace(still: bool, outdoors: bool) -> int:
    var now := Time.get_ticks_usec()
    var idle_fps := _outdoor_fps if outdoors else _room_fps
    if idle_fps == 0 or not still:
        wake(now)
        return 0
    var delay := _outdoor_delay_usec if outdoors else _room_delay_usec
    if now - _last_activity < delay: return 0
    # Godot's emulated Wayland VSync expects a surface commit on each draw.
    # An empty draw can make the visible window time out waiting for a frame callback.
    if _wayland_callbacks and DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED:
        _next_draw = 0
        _set_drawing(true)
        return idle_fps
    if Engine.max_fps > 0 and Engine.max_fps <= idle_fps:
        wake(now)
        return 0
    var due := now >= _next_draw
    if due:
        var interval := roundi(1000000. / idle_fps)
        # Keep the cadence through normal jitter. After a stall, start fresh.
        _next_draw = now + interval if now - _next_draw >= interval else _next_draw + interval
    _set_drawing(due)
    # Skipped presents no longer wait for VSync. Keep input polling responsive
    # and let the engine sleep between polls on an otherwise uncapped game.
    return maxi(60, idle_fps * 2)


func frames_per_second(include_idle := true) -> int:
    if sample_fps > 0: return sample_fps
    return _fps if include_idle and _next_draw > 0 and _fps > 0 else Engine.get_frames_per_second()


func _set_drawing(value: bool) -> void:
    value = value and _host_visible
    if drawing == value: return
    drawing = value
    # The window keeps its last presented frame. Other viewports and the
    # renderer's clock can still update while this viewport skips a draw.
    RenderingServer.viewport_set_update_mode(_viewport,
        _update_mode if drawing else RenderingServer.VIEWPORT_UPDATE_DISABLED)


func _count_draw() -> void:
    if not drawing: return
    var now := Time.get_ticks_usec()
    if not _sample_start: _sample_start = now
    _sample_frames += 1
    if now - _sample_start < 750000: return
    _fps = roundi(_sample_frames * 1000000. / (now - _sample_start))
    _sample_frames = 0
    _sample_start = now
