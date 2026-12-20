extends RefCounted
## Limit rendering while the island is visible and the host is discharging.
const POLL_MSEC := 3000

var _request: Callable
var _next_poll := 0
var _reading := false
var _on_battery := false
var _world_visible := true
var _enabled := true
var _cap := 60
var _frame_limit := 0
var _idle_poll_cap := 0
var _previous_cap := 0
var _applied_cap := -1


func setup(request: Callable) -> void:
    _request = request


func supported() -> bool:
    return _request.is_valid()


func configure(enabled: bool, cap: int, frame_limit := 0) -> void:
    _frame_limit = frame_limit
    if _enabled != enabled:
        _on_battery = false
        _next_poll = 0
    _enabled = enabled
    _cap = cap
    _sync()


func set_world_visible(visible: bool) -> void:
    _world_visible = visible
    _sync()


func set_idle_poll_cap(cap: int) -> void:
    if _idle_poll_cap == cap: return
    _idle_poll_cap = cap
    _sync()


func poll() -> void:
    if not _enabled or _reading or not supported(): return
    var now := Time.get_ticks_msec()
    if now < _next_poll: return
    _reading = true
    _next_poll = now + POLL_MSEC
    _request.call("controls", {"action": "power_source"}, _power_source)


func _power_source(result: Dictionary) -> void:
    _reading = false
    _on_battery = _enabled and result.get("source") == "battery"
    _sync()


func _sync() -> void:
    # Keep a stricter launch cap and restore the normal limit for hosted apps.
    var current := Engine.max_fps
    var original := _previous_cap if current == _applied_cap else current
    var cap := _frame_limit
    if _enabled and _on_battery:
        cap = mini(cap, _cap) if cap else _cap
    if _idle_poll_cap:
        cap = mini(cap, _idle_poll_cap) if cap else _idle_poll_cap
    var limited := _world_visible and cap > 0 and (original == 0 or original > cap)
    _previous_cap = original
    _applied_cap = cap if limited else -1
    var next := cap if limited else original
    if next != current: Engine.max_fps = next


func restore() -> void:
    if _applied_cap < 0: return
    if Engine.max_fps == _applied_cap:
        Engine.max_fps = _previous_cap
    _applied_cap = -1
