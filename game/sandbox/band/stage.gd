extends Node3D
## A freestanding performance follows the browser clock across tab changes.
const Band := preload("res://sandbox/band/band.gd")
const BAND_SCALE := .68
const Hologram := preload("res://sandbox/devices/hologram_stage.gd")
const StageVideo := preload("res://sandbox/band/stage_video.gd")
const SAMPLE_TIMEOUT_MS := 1650
const ARRIVAL_SECONDS := .65
const DEPARTURE_SECONDS := .85

var _scene
var _band: Band
var _slot := -1
var _drum: Hologram
var _video: StageVideo
var _crop := Rect2()
var _source_title := ""
var _source_size := Vector2i.ZERO
var _state := "stopped"
var _entered := false
var _seen_at := 0
var _sample_position := -1.
var _sample_usec := 0
var _progress := 0.


func setup(scene, drum: Hologram) -> void:
    _scene = scene
    _drum = drum
    name = "BandStage"
    hide()
    set_process(false)
    scene.devices.playback_sampled.connect(observe)
    scene.desktop.host.window_released.connect(forget)


func observe(slot: int, playback: Dictionary, crop := Rect2()) -> void:
    var state: String = playback.get("state", "stopped")
    if state not in ["playing", "paused"]:
        forget(slot)
        return
    if _slot < 0 or (slot != _slot and (_state == "stopped" or (not _entered and state == "playing"))):
        _begin(slot)
    if _slot < 0 or slot != _slot: return

    _seen_at = Time.get_ticks_msec()
    _crop = crop
    if crop.has_area():
        var info: Dictionary = _scene.desktop.host.feeds.info(slot)
        _source_title = info.get("title", "")
        _source_size = Vector2i(info.get("width", 0), info.get("height", 0))
    var position := float(playback.get("position", -1.))
    if is_finite(position) and position >= 0.:
        # The native bridge may return the same cached sample more than once.
        # Reanchor on a new position, including short seeks, and on state changes.
        if position != _sample_position or state != _state:
            _anchor_clock(position)
    elif state != _state and _sample_position >= 0.:
        _anchor_clock(_playhead())
    _state = state
    if state == "playing":
        _entered = true
        if not _band:
            _band = Band.new()
            _band.set_hologram(true)
            add_child(_band)


func forget(slot: int) -> void:
    if slot != _slot: return
    _state = "stopped"
    _crop = Rect2()
    _hide_video()


func cue_position() -> float:
    return -1. if _state == "stopped" or _timed_out() else _playhead()


func _anchor_clock(position: float) -> void:
    _sample_position = position
    _sample_usec = Time.get_ticks_usec()


func _playhead() -> float:
    if _state != "playing" or _sample_position < 0.: return _sample_position
    return _sample_position + (Time.get_ticks_usec() - _sample_usec) / 1000000.


func _timed_out() -> bool:
    return Time.get_ticks_msec() - _seen_at > SAMPLE_TIMEOUT_MS


func _begin(slot: int) -> void:
    var window = _scene.desktop.frame("app%d" % slot)
    if not window: return
    _slot = slot
    _sample_position = -1.
    set_process(true)


func _process(delta: float) -> void:
    var window = _scene.desktop.frame("app%d" % _slot)
    if _state != "stopped" and (not window or _timed_out()):
        forget(_slot)

    var active := _state != "stopped"
    var showing := active and _entered
    var target := 1. if showing else 0.
    var reduced: bool = _scene.reduced_motion
    var duration := ARRIVAL_SECONDS if showing else DEPARTURE_SECONDS
    _progress = target if reduced else move_toward(_progress, target, delta / duration)
    if not active and _progress <= 0.:
        hide()
        _drum.set_projection(0.)
        if _band: _band.set_projection(0.)
        _slot = -1
        _entered = false
        set_process(false)
        return

    visible = _progress > 0.
    if not visible: return

    # The drum ignites first, then a scan rises through the full-size 3D rigs.
    # Reversing the timeline retracts the figures before the lights fade.
    _drum.set_projection(smoothstep(0., .58, _progress))
    _band.set_projection(smoothstep(.13, 1., _progress))
    _project_video(window)
    var mount := _drum.band_mount.global_transform.scaled_local(Vector3.ONE * BAND_SCALE)
    if mount != global_transform:
        global_transform = mount
    var position := _playhead()
    if _state == "playing" and position >= 0.:
        _band.perform(position, delta, reduced, _scene.band_cues.activity_at(position))
    else:
        _band.wait_on_stage(delta, reduced)


func video_plane() -> MeshInstance3D:
    return _video.plane if _video and _video.visible else null


func _project_video(window) -> void:
    if not window or window.minimized:
        _crop = Rect2()
    if not _crop.has_area():
        _hide_video()
        return
    var host = _scene.desktop.host
    var info: Dictionary = host.feeds.info(_slot)
    if info.get("title", "") != _source_title or Vector2i(info.get("width", 0), info.get("height", 0)) != _source_size:
        _crop = Rect2()
        _hide_video()
        return
    # The stage is another consumer of the same upload, even on a workspace
    # where the complete browser and its world device are hidden.
    host.projected_video_slot = _slot
    var feed: Texture2D = host.projection_texture(_slot)
    if not feed:
        if _video and _video.visible: _video.clear()
        return
    if not _video:
        _video = StageVideo.new()
        _drum.add_child(_video)
    _video.present(feed, _crop, smoothstep(.24, 1., _progress))


func _hide_video() -> void:
    _scene.desktop.host.projected_video_slot = -1
    if _video and _video.visible: _video.clear()
