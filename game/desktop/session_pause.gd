extends Node
## Keep the desktop lock observer active while the scene tree is paused.
const Config := preload("res://config/game_config.gd")
enum {UNLOCKED, LOCKING, LOCKED}
const POLL_MSEC := 125
const LOCKING_SLEEP_USEC := 10_000
const LOCKED_SLEEP_USEC := 50_000

var _app
var _read_state: Callable
var _confirm_render_idle: Callable
var _next_poll := 0
var _locked := false
var _suspended := false
var _parked := false
var _confirm_next_frame := false
var _gain := 1.
var _fade_seconds := .24
var _was_paused := false
var _was_rendering := true
var _was_low_power := false
var _idle_sleep := 0
var _recording := ""
var _paused_voices: Array[AudioStreamPlayer] = []


func setup(app, read_state: Callable, confirm_render_idle := Callable()) -> void:
    _app = app
    _read_state = read_state
    _confirm_render_idle = confirm_render_idle
    process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
    if not _read_state.is_valid(): return
    if _confirm_next_frame:
        _confirm_next_frame = false
        if _confirm_render_idle.is_valid(): _confirm_render_idle.call()
    var now := Time.get_ticks_msec()
    if now >= _next_poll:
        _next_poll = now + POLL_MSEC
        _observe(_read_state.call(not get_window().has_focus()))

    var goal := 0. if _locked else 1.
    if _gain == goal:
        if _locked and not _suspended: _suspend()
        return
    _gain = move_toward(_gain, goal, delta / _fade_seconds) if _fade_seconds > 0. else goal
    _app.set_session_audio_gain(_gain)
    if _locked and _gain == 0.:
        _suspend()


func _observe(state: int) -> void:
    if state != UNLOCKED and not _parked: _park_renderer()
    if state == LOCKING: return
    var locked := state == LOCKED
    if locked != _locked:
        _fade_seconds = Config.number("game.session", "lock_fade_seconds", .24, 0., 2.)
        _locked = locked
    if state == UNLOCKED and _parked:
        _restore_renderer()
        if _suspended: _resume()


func _park_renderer() -> void:
    _parked = true
    _was_rendering = RenderingServer.render_loop_enabled
    _was_low_power = OS.low_processor_usage_mode
    _idle_sleep = OS.low_processor_usage_mode_sleep_usec
    RenderingServer.render_loop_enabled = false
    _pace(LOCKING_SLEEP_USEC)
    # Let the render loop pass one iteration without submitting a frame
    # before the locker covers the game's Wayland surface.
    _confirm_next_frame = true


func _pace(sleep_usec: int) -> void:
    OS.low_processor_usage_mode_sleep_usec = maxi(_idle_sleep, sleep_usec) if _was_low_power else sleep_usec
    OS.low_processor_usage_mode = true


func _suspend() -> void:
    _suspended = true
    var media = _app.modules.media
    if media.source and not media.waiting():
        _recording = media.source
        media.pause()
    for node in _app.find_children("*", "AudioStreamPlayer", true, false):
        var voice := node as AudioStreamPlayer
        if voice.stream_paused:
            _paused_voices.append(voice)
    var tree := get_tree()
    _was_paused = tree.paused
    tree.paused = true
    _pace(LOCKED_SLEEP_USEC)


func _restore_renderer() -> void:
    _parked = false
    OS.low_processor_usage_mode = _was_low_power
    OS.low_processor_usage_mode_sleep_usec = _idle_sleep
    RenderingServer.render_loop_enabled = _was_rendering


func _restore_pause() -> void:
    _suspended = false
    get_tree().paused = _was_paused
    for voice in _paused_voices:
        if is_instance_valid(voice): voice.stream_paused = true
    _paused_voices.clear()


func _resume() -> void:
    _restore_pause()
    var media = _app.modules.media
    if _recording and media.source == _recording and media.waiting() and not media.player.has("error") and not media.player.get("ended", false):
        media.pause()
    _recording = ""


func _exit_tree() -> void:
    if _parked: _restore_renderer()
    if _suspended: _restore_pause()
    if _gain != 1. and is_instance_valid(_app): _app.set_session_audio_gain(1.)
