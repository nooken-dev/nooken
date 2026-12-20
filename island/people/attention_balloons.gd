extends Node3D
## The harness lifts the worker while the torch points toward the camera.

const Art := preload("res://people/attention_art.gd")
const U := preload("res://ui/paint.gd")
const HEIGHT := 2.58
const TAKEOFF := .44
const ARRIVAL := 2.24
const SIGNAL_PERIOD := 4.2
const BLINKS := [.22, 1.08, 1.94]
const BEAM_LENGTH := .88

static var _halo_texture: GradientTexture2D
var camera: Camera3D
var hand := 0
var _rig := Node3D.new()
var _balloons := Node3D.new()
var _torch := Node3D.new()
var _bezel := Art.paint(&"attention_balloons.light", .12)
var _beam_paint := Art.paint(&"attention_balloons.light")
var _beam: MeshInstance3D
var _halo := Sprite3D.new()
var _glint := Sprite3D.new()
var _ready_since := -1.
var brightness := .0

func _init() -> void:
    name = "AttentionBalloons"
    hide()
    add_child(_rig)
    _rig.add_child(_balloons)
    _balloons.position = Vector3(0., .72, -.25)
    var cord := Art.paint(&"attention_balloons.harness")
    var fastener := Art.paint(&"attention_balloons.trim")
    for side: float in [-1., 1.]:
        var hip := Vector3(side * .245, .66, .18)
        var shoulder := Vector3(side * .23, .96, .13)
        Art.rod(_rig, "ShoulderStrap", hip, shoulder, .024, cord)
        Art.rod(_rig, "BackStrap", shoulder, Vector3(side * .18, .83, -.28), .023, cord)
    Art.rod(_rig, "ChestStrap", Vector3(-.25, .75, .204), Vector3(.25, .75, .204), .025, cord)
    var buckle := BoxMesh.new()
    buckle.size = Vector3(.119, .073, .048)
    Art.piece(_rig, "Buckle", buckle, fastener).position = Vector3(.0, .75, .218)

    var balloon := SphereMesh.new()
    balloon.radius = .30
    balloon.height = .79
    balloon.radial_segments = 20
    balloon.rings = 9
    var positions := [Vector3(-.49, 1.15, .02), Vector3(.0, 1.41, -.09), Vector3(.49, 1.17, .005)]
    var colors := [&"attention_balloons.lagoon", &"attention_balloons.sun", &"attention_balloons.berry"]
    for i in positions.size():
        var center: Vector3 = positions[i]
        var color := Art.paint(colors[i])
        color.roughness = .28
        var envelope := Art.piece(_balloons, "HeliumBalloon", balloon, color)
        envelope.position = center
        envelope.rotation.z = (.18 * (1. - i))
        var knot := center - Vector3.UP * .38
        Art.rod(_balloons, "Knot", knot - Vector3.UP * .058, knot, .043, color)
        Art.rod(_balloons, "Tether", Vector3(.0, .0, -.015), knot - Vector3.UP * .054, .011, cord)

    add_child(_torch)
    Art.rod(_torch, "Handle", Vector3.BACK * -.148, Vector3.BACK * .095, .071, cord)
    Art.rod(_torch, "LampHead", Vector3.BACK * .064, Vector3.BACK * .169, .113, fastener)
    Art.rod(_torch, "Lens", Vector3.BACK * .169, Vector3.BACK * .178, .093, _bezel)
    var cone := CylinderMesh.new()
    cone.top_radius = .30
    cone.bottom_radius = .085
    cone.height = BEAM_LENGTH
    cone.radial_segments = 14
    _beam_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _beam_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    _beam_paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    _beam = Art.piece(_torch, "TorchBeam", cone, _beam_paint)
    _beam.rotation.x = PI * .5
    _beam.position.z = .18 + BEAM_LENGTH * .5
    _beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

    if not _halo_texture:
        var gradient := Gradient.new()
        gradient.offsets = PackedFloat32Array([.0, .14, .49, 1.])
        gradient.colors = PackedColorArray([Color.WHITE, Color(1., 1., 1., .78), Color(1., 1., 1., .22), Color(1., 1., 1., 0.)])
        _halo_texture = GradientTexture2D.new()
        _halo_texture.gradient = gradient
        _halo_texture.fill = GradientTexture2D.FILL_RADIAL
        _halo_texture.fill_from = Vector2(.5, .5)
        _halo_texture.fill_to = Vector2(1., .5)
        _halo_texture.width = 96
        _halo_texture.height = 96
    for glow: Sprite3D in [_halo, _glint]:
        glow.texture = _halo_texture
        glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
        glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        U.bind_color(glow, ^"modulate", &"attention_balloons.light")
        _torch.add_child(glow)
    _halo.position.z = .64
    _glint.position.z = .71
    _glint.rotation.z = .33

static func sweep_bounds(camera: Camera3D, feet: Vector3) -> Rect2:
    var shape := AABB(Vector3(-1.12, -.15, -.62), Vector3(2.24, HEIGHT + .27, 1.91))
    return Art.projected(camera, shape, Transform3D(Art.face_camera(camera, feet), feet))

static func lift(ground: Vector3, destination: Vector3, elapsed: float) -> Vector3:
    var rise := smoothstep(TAKEOFF, ARRIVAL, elapsed)
    return (destination - ground + Vector3.UP * (.062 * sin(elapsed * 2.1))) * rise

static func pulse(elapsed: float) -> float:
    var beat := fposmod(elapsed, SIGNAL_PERIOD)
    for start: float in BLINKS:
        var age := beat - start
        if age >= .0 and age < .37:
            return smoothstep(.0, .085, age) * (1. - smoothstep(.22, .37, age))
    return .0

func begin() -> void:
    _ready_since = -1.
    hide()

func hold(facing: Basis, feet: Vector3, grip: Vector3, elapsed: float, ready: bool) -> void:
    if not is_instance_valid(camera): return
    _rig.global_transform = Transform3D(facing, feet)
    var inflation := lerpf(.14, 1., smoothstep(.02, TAKEOFF + .27, elapsed))
    _balloons.scale = Vector3.ONE * inflation
    _balloons.rotation.z = .056 * sin(elapsed * 2.3)
    _torch.global_transform = Transform3D(Basis.looking_at(camera.global_position - grip, Vector3.UP, true), grip)
    if not ready:
        _ready_since = -1.
    elif _ready_since < .0:
        _ready_since = elapsed
    brightness = pulse(elapsed - _ready_since) if ready else .0
    _bezel.emission_energy_multiplier = .11 + 5.3 * brightness
    var tint := _beam_paint.albedo_color
    _beam_paint.albedo_color = Color(tint, brightness * .24)
    _beam.visible = brightness > .02
    _halo.visible = _beam.visible
    _glint.visible = _beam.visible
    _halo.pixel_size = lerpf(.0045, .0154, brightness)
    _glint.pixel_size = lerpf(.0034, .0084, brightness)
    _glint.scale = Vector3(2.15, .23, 1.)
    show()
