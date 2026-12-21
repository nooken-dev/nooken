extends Node
## Keep the desktop lock observer active while the scene tree is paused.
const Config := preload("res://config/game_config.gd")
const POLL_MSEC := 125
const LOCKED_SLEEP_USEC := 50_000

var _app
var _read_locked: Callable
var _next_poll := 0
var _locked := false
var _suspended := false
var _gain := 1.
var _fade_seconds := .24
var _was_paused := false
var _was_rendering := true
var _was_low_power := false
var _idle_sleep := 0
var _recording := ""
var _paused_voices: Array[AudioStreamPlayer] = []


func setup(app, read_locked: Callable) -> void:
    _app = app
    _read_locked = read_locked
    process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
    if not _read_locked.is_valid(): return
    var now := Time.get_ticks_msec()
    if now >= _next_poll:
        _next_poll = now + POLL_MSEC
        var locked: bool = _read_locked.call(not get_window().has_focus())
        if locked != _locked:
            _fade_seconds = Config.number("game.session", "lock_fade_seconds", .24, 0., 2.)
            _locked = locked
            if not locked and _suspended: _resume()

    var goal := 0. if _locked else 1.
    if _gain == goal:
        if _locked and not _suspended: _suspend()
        return
    _gain = move_toward(_gain, goal, delta / _fade_seconds) if _fade_seconds > 0. else goal
    _app.set_session_audio_gain(_gain)
    if _locked and _gain == 0.:
        _suspend()


func _suspend() -> void:
    _suspended = true
    var media = _app.modules.media
    if media.source and not media.waiting():
        _recording = media.source
        media.pause()
    for node in _app.find_children("*", "AudioStreamPlayer", true, false):
        var voice := node as AudioStreamPlayer
        if voice.playing and voice.stream_paused:
            _paused_voices.append(voice)
    var tree := get_tree()
    _was_paused = tree.paused
    _was_rendering = RenderingServer.render_loop_enabled
    _was_low_power = OS.low_processor_usage_mode
    _idle_sleep = OS.low_processor_usage_mode_sleep_usec
    tree.paused = true
    RenderingServer.render_loop_enabled = false
    OS.low_processor_usage_mode_sleep_usec = maxi(_idle_sleep, LOCKED_SLEEP_USEC) if _was_low_power else LOCKED_SLEEP_USEC
    OS.low_processor_usage_mode = true


func _restore_engine() -> void:
    _suspended = false
    OS.low_processor_usage_mode = _was_low_power
    OS.low_processor_usage_mode_sleep_usec = _idle_sleep
    RenderingServer.render_loop_enabled = _was_rendering
    get_tree().paused = _was_paused
    for voice in _paused_voices:
        if is_instance_valid(voice): voice.stream_paused = true
    _paused_voices.clear()


func _resume() -> void:
    _restore_engine()
    var media = _app.modules.media
    if _recording and media.source == _recording and media.waiting() and not media.player.has("error") and not media.player.get("ended", false):
        media.pause()
    _recording = ""


func _exit_tree() -> void:
    if _suspended: _restore_engine()
    if _gain != 1. and is_instance_valid(_app): _app.set_session_audio_gain(1.)
