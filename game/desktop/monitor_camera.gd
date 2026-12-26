extends Camera3D
## A temporary lens leaves the player's orbit, zoom and saved view alone.
const Surface = preload("res://desktop/monitor_surface.gd")
const Config = preload("res://config/game_config.gd")
const Motion = preload("res://ui/hud_motion.gd")
const U = preload("res://ui/paint.gd")
var _stage
var walking: Camera3D
var neutral: Environment
var _flight
var _settings: Callable

func setup(stage, settings: Callable) -> void:
    _stage = stage
    _settings = settings
    process_priority = -1
    set_process(false)
    walking = stage.camera
    fov = walking.fov
    far = walking.far
    # Preserve client colours at close range, independent of the sun and the
    # island's filmic exposure. The walking camera keeps all its effects.
    if stage.light.env:
        neutral = stage.light.env.duplicate()
        neutral.tonemap_mode = Environment.TONE_MAPPER_LINEAR
        neutral.tonemap_exposure = 1.
        neutral.glow_enabled = false
        neutral.adjustment_enabled = false

func _aim(pose: Transform3D, animate: bool) -> void:
    if not _flight: _flight = ClassDB.instantiate(&"LandsideMonitorCamera")
    var seconds := 0.
    if animate and not U.reduced_motion and Motion.preferences(_settings.call()).style != "instant":
        seconds = U.seconds(Config.number("desktop.spatial", "camera_transition_seconds", .24, 0., 3.))
    _flight.aim(global_transform if current else walking.global_transform, pose, seconds)
    make_current()
    set_process(true)
    _process(0.)

func ready_for_input() -> bool:
    return not current or not _flight or _flight.settled()

func hold(pressed: bool) -> void:
    if not ready_for_input():
        set_process(not pressed)

func _process(dt: float) -> void:
    if not current:
        return
    global_transform = _flight.advance(dt)
    if ready_for_input():
        set_process(false)

func frame_screen(screen: Surface, sidebar: float, animate := true) -> void:
    var rect := get_viewport().get_visible_rect().size
    var padding := Config.vector2("desktop.spatial", "focus_padding_px", Vector2(92, 64))
    var pose = ClassDB.class_call_static(&"LandsideMonitorCamera", &"focus",
        rect, fov, screen.global_transform, screen.aperture, padding, sidebar)
    if pose == null: return
    environment = neutral
    _aim(pose, animate)

func frame_group(screens: Dictionary, animate := true) -> void:
    var frames := screens.values().filter(func(screen): return screen.visible)
    if frames: _compose(frames, true, animate)

func frame_walk(frames: Array, recall := true) -> void:
    _compose(frames, false, false)
    if recall:
        for screen in frames: screen.recalled_at = walking.global_position

func _compose(frames: Array, editing: bool, animate: bool) -> void:
    var angle: float = _stage.player.global_rotation.y + PI
    var pitch := Config.number("desktop.spatial", "overview_pitch_degrees", 12., 0., 55.)
    var margin := Config.vector2("desktop.spatial", "overview_padding_px", Vector2(90, 152))
    var poses: Array[Transform3D] = []
    var openings := PackedVector2Array()
    for screen: Surface in frames:
        poses.append(screen.global_transform)
        openings.append(screen.aperture)
    var group: Dictionary = ClassDB.class_call_static(&"LandsideMonitorCamera", &"overview",
        get_viewport().get_visible_rect().size, fov, _stage.player.global_position, angle, pitch, margin, poses, openings)
    if not group: return
    if not editing:
        _stage.frame_screens(angle, group.center, group.distance, pitch)
        return
    environment = null
    _aim(group.pose, animate)

func restore() -> void:
    set_process(false)
    if current and is_instance_valid(walking) and walking.is_inside_tree():
        walking.make_current()
