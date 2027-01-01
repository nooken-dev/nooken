extends Node3D
## Place one silent band beside the active YouTube device.
const Band := preload("res://sandbox/band/band.gd")
const BAND_BOUNDS := AABB(Vector3(-2.6, 0., -1.32), Vector3(5.2, 2.3, 3.02))
const BAND_SCALE := .86
const SAMPLE_TIMEOUT_MS := 1650
const ARRIVAL_SECONDS := .65
const DEPARTURE_SECONDS := .85

var _scene
var _band: Band
var _slot := -1
var _workspace := -1
var _minimized := false
var _state := "stopped"
var _seen_at := 0
var _position := 0.
var _sample_position := -1.
var _progress := 0.
var _side := -1.
var _pose := Transform3D.IDENTITY


func setup(scene) -> void:
    _scene = scene
    name = "BandStage"
    hide()
    set_process(false)
    scene.devices.playback_sampled.connect(observe)
    scene.desktop.host.window_released.connect(forget)


func observe(slot: int, playback: Dictionary) -> void:
    var state: String = playback.get("state", "stopped")
    if _slot < 0 and state == "playing": _begin(slot)
    if slot != _slot: return
    if state not in ["playing", "paused"]:
        forget(slot)
        return

    _seen_at = Time.get_ticks_msec()
    var position := float(playback.get("position", -1.))
    if position >= 0. and (position != _sample_position or state != _state):
        # Firefox may report whole seconds. Use local time between samples
        # and reanchor on pause, resume, and seeks.
        if state != "playing" or _state != "playing" or absf(position - _position) > 1.25:
            _position = position
        _sample_position = position
    _state = state


func forget(slot: int) -> void:
    if slot == _slot: _state = "stopped"


func _begin(slot: int) -> void:
    var anchor: Node3D = _scene.devices.band_anchor(slot)
    if not anchor: return
    if not _band:
        _band = Band.new()
        add_child(_band)
    _slot = slot
    var prop := anchor.global_transform
    _side = -1. if _placement_score(prop, -1.) >= _placement_score(prop, 1.) else 1.
    _pose = _placement(prop, _side)
    set_process(true)


func _placement(prop: Transform3D, side: float) -> Transform3D:
    # Leave a gap around the receiver's mat and its wider right side.
    var across := -4.54 if side < 0. else 5.21
    return Transform3D(prop.basis.orthonormalized(), prop * Vector3(across, 0., -.4))


func _placement_score(prop: Transform3D, side: float) -> float:
    var camera: Camera3D = _scene.camera
    var room: Rect2 = _scene.desktop.room()
    var pose := _placement(prop, side)
    var bounds := Rect2()
    for corner in 8:
        var world := pose * (BAND_BOUNDS.get_endpoint(corner) * BAND_SCALE)
        if camera.is_position_behind(world): return -1.
        var point := camera.unproject_position(world)
        bounds = Rect2(point, Vector2.ZERO) if corner == 0 else bounds.expand(point)
    if not bounds.has_area(): return -1.
    var fraction := bounds.intersection(room).get_area() / bounds.get_area()
    var pilot: Node3D = _scene.pilot
    if pilot.global_position.distance_squared_to(pose.origin) < 5.:
        fraction -= .25
    return fraction


func _process(delta: float) -> void:
    var window = _scene.desktop.frame("app%d" % _slot)
    if window:
        _workspace = window.workspace
        _minimized = window.minimized
    if _state != "stopped":
        var anchor: Node3D = _scene.devices.band_anchor(_slot)
        if not anchor or not window or Time.get_ticks_msec() - _seen_at > SAMPLE_TIMEOUT_MS:
            forget(_slot)
        else:
            _pose = _placement(anchor.global_transform, _side)

    var active := _state != "stopped"
    var target := 1. if active else 0.
    var reduced: bool = _scene.reduced_motion
    var duration := ARRIVAL_SECONDS if active else DEPARTURE_SECONDS
    _progress = target if reduced else move_toward(_progress, target, delta / duration)
    if not active and _progress <= 0.:
        hide()
        _slot = -1
        _workspace = -1
        _position = 0.
        _sample_position = -1.
        _scene.set_band_footprint(null)
        set_process(false)
        return

    visible = _workspace == _scene.desktop.workspace and not _minimized
    if _state == "playing": _position += delta
    if not visible:
        _scene.set_band_footprint(null)
        return

    var eased := smoothstep(0., 1., _progress)
    var size := maxf(.01, BAND_SCALE * eased)
    var at := _pose.origin - _pose.basis.z * (1.4 * (1. - eased))
    global_transform = Transform3D(_pose.basis.scaled(Vector3.ONE * size), at)
    _scene.set_band_footprint(Vector4(at.x, at.z, _pose.basis.x.x, _pose.basis.x.z) if eased > .5 else null)
    if _state == "playing": _band.perform(_position, delta, reduced)
    else: _band.wait_on_stage(delta, reduced)
