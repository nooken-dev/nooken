extends Node3D
## Move the live avatar through the spell in each location's walking view.
signal finished

const DEPART_SECONDS := .48
const ARRIVE_SECONDS := .52
const PEAK_PHASE := .87

var _stage
var _player: Node3D
var _shade: Node3D
var _glow: ShaderMaterial
var _rest: Transform3D
var _shade_rest: Transform3D
var _height: float
var _was_visible := true
var _landing: Callable
var _elapsed := 0.
var _rate := 1.


func setup(stage) -> void:
    name = "OfficeTeleport"
    _glow = stage.vanish.wisps(self)
    _glow.set_shader_parameter("seed_angle", .8)
    _glow.set_shader_parameter("cool_tint", Vector3(.48, .23, 1.))
    hide()


func start(stage, land: Callable) -> void:
    _stage = stage
    _landing = land
    _elapsed = 0.
    _rate = GameConfig.number("world.animation", "travel_speed", 1., .5, 3.)
    var standing_up: bool = not stage.sit.is_empty() or stage._seating.moving
    stage.stand(true)
    stage.velocity = Vector2.ZERO
    if standing_up:
        stage.player.pose(0., "carry" if stage.hands else "", .016, false, 0.)
    stage.travel_director = self
    _player = stage.player
    _shade = _player.get_node("Shade")
    _rest = _player.transform
    _shade_rest = _shade.transform
    _was_visible = _player.visible
    _height = stage.player.pick_height()
    _glow.set_shader_parameter("extent", Vector2(.69, _height))
    _pose(0.)
    show()
    stage.sound.cue("star_chime")


func advance(delta: float) -> void:
    _elapsed += minf(delta, .075) * _rate
    if _landing.is_valid():
        if _elapsed < DEPART_SECONDS:
            _pose(PEAK_PHASE * _elapsed / DEPART_SECONDS)
            return
        # The live camera and saves see the standing transform at the handoff.
        _player.hide()
        _player.transform = _rest
        _shade.transform = _shade_rest
        var land := _landing
        _landing = Callable()
        land.call()
        if not _stage: return
        _rest = _player.transform
        _elapsed = 0.
    if _elapsed < ARRIVE_SECONDS:
        _pose(PEAK_PHASE * (1. - _elapsed / ARRIVE_SECONDS))
    else:
        finish()


func _pose(phase: float) -> void:
    var rise := smoothstep(.08, .69, phase)
    var gather := smoothstep(.25, .71, phase)
    var size := lerpf(1., .06, gather) * (1. + .065 * sin(PI * rise))
    var turn := -.14 * rise + 2.35 * gather * gather
    var centre := Vector3.UP * _height * .5
    position = _rest * centre + Vector3.UP * (_height * .44 * rise)
    _glow.set_shader_parameter("phase", phase)
    _player.visible = _was_visible and phase < .71
    if not _player.visible: return
    var basis := _rest.basis.rotated(Vector3.UP, turn).scaled(Vector3.ONE * size)
    _player.transform = Transform3D(basis, position - basis * centre)
    # The shadow stays on the floor while the player and their props lift.
    _shade.transform = _player.transform.affine_inverse() * _rest * _shade_rest.scaled_local(Vector3.ONE * size)


func finish() -> void:
    if not _stage: return
    _reset()
    finished.emit()


func _reset() -> void:
    hide()
    if is_instance_valid(_player):
        _player.transform = _rest
        _player.visible = _was_visible
    if is_instance_valid(_shade): _shade.transform = _shade_rest
    if is_instance_valid(_stage) and _stage.travel_director == self:
        _stage.travel_director = null
    _stage = null
    _player = null
    _shade = null
    _landing = Callable()


func _exit_tree() -> void:
    if is_instance_valid(_stage): _reset()
