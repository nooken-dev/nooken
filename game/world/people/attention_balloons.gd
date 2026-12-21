extends Node3D
## Harness, helium envelopes and signal lantern for a vertical lift.
signal clicked

const Art := preload("res://world/people/attention_art.gd")
const U := preload("res://ui/paint.gd")
const BEAM := preload("res://world/people/attention_beam.gdshader")
const TORCH_HAND := 0
const EQUIP_TIME := 1.28
const STOW_TIME := .55
const HEIGHT := 2.49
const DOT := .17
const SIGNAL_PERIOD := 34. * DOT
const SOS := [
    Vector2i(0, 1), Vector2i(2, 1), Vector2i(4, 1),
    Vector2i(8, 3), Vector2i(12, 3), Vector2i(16, 3),
    Vector2i(22, 1), Vector2i(24, 1), Vector2i(26, 1),
]
const LENS := .255
const ENVELOPES := [
    Vector3(-.52, .99, .04), Vector3(.01, 1.39, -.08), Vector3(.52, .98, .055),
]
const SKINS := [&"attention_balloons.lagoon", &"attention_balloons.sun", &"attention_balloons.berry"]
enum Phase { EQUIP, RISE, HOVER, DESCEND, STOW, DONE }

static var _envelope_mesh: ArrayMesh
var camera: Camera3D
var phase := Phase.DONE
var time := .0
var lift := .0
var brightness := .0
var _target := .0
var _from := .0
var _duration := .0
var _last_symbol := -1
var _harness := Node3D.new()
var _cluster := Node3D.new()
var _torch := Node3D.new()
var _envelopes: Array[Node3D] = []
var _tethers: Array[MeshInstance3D] = []
var _clip: MeshInstance3D
var _glass := Art.paint(&"attention_balloons.light", .18)
var _beam_paint := ShaderMaterial.new()
var _beam: MeshInstance3D
var _spill := OmniLight3D.new()

func _init() -> void:
    name = "AttentionBalloons"
    hide()
    add_child(_harness)
    add_child(_cluster)
    add_child(_torch)
    var webbing := Art.paint(&"attention_balloons.harness")
    var metal := Art.paint(&"attention_balloons.trim")
    metal.metallic = .45
    metal.roughness = .29
    var housing := Art.paint(&"attention_balloons.housing")
    for side: float in [-1., 1.]:
        var hip := Vector3(side * .235, .13, .21)
        var shoulder := Vector3(side * .217, .44, .14)
        _strap(hip, shoulder, webbing)
        _strap(shoulder, Vector3(side * .174, .42, -.19), webbing)
        _strap(Vector3(side * .174, .42, -.19), Vector3(.0, .16, -.245), webbing)
    _strap(Vector3(-.24, .21, .224), Vector3(.24, .21, .224), webbing)
    var latch := BoxMesh.new()
    latch.size = Vector3(.12, .074, .027)
    Art.piece(_harness, "Buckle", latch, metal).position = Vector3(.0, .216, .242)
    var spool := SphereMesh.new()
    spool.radius = .11
    spool.height = .35
    var pack := Art.piece(_harness, "HarnessPack", spool, housing)
    pack.position = Vector3(.0, .21, -.215)
    pack.scale = Vector3(1.2, 1., .46)

    _clip = Art.rod(_cluster, "TetherClip", Vector3.DOWN * .045, Vector3.UP * .046, .037, metal)
    var line := Art.paint(&"attention_balloons.cord")
    for i in ENVELOPES.size():
        var mount := Node3D.new()
        mount.name = "Balloon"
        _cluster.add_child(mount)
        var skin := Art.paint(SKINS[i])
        skin.roughness = .29
        skin.rim_enabled = true
        skin.rim = .37
        Art.piece(mount, "HeliumEnvelope", _balloon_mesh(), skin)
        Art.rod(mount, "TiedNeck", Vector3.DOWN * .414, Vector3.DOWN * .334, .041, skin)
        Art.rod(mount, "TwistTie", Vector3.DOWN * .422, Vector3.DOWN * .401, .046, line)
        _envelopes.append(mount)
        var tether := Art.rod(_cluster, "TwistedCord", Vector3.ZERO, Vector3.UP, .009, line)
        tether.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _tethers.append(tether)

    Art.rod(_torch, "RubberGrip", Vector3.DOWN * .18, Vector3.UP * .054, .066, webbing)
    for y: float in [-.148, -.117, -.086]:
        Art.rod(_torch, "GripRing", Vector3.UP * y, Vector3.UP * (y + .013), .070, housing)
    Art.rod(_torch, "LampCase", Vector3.BACK * -.133, Vector3.BACK * .135, .116, housing).position.y = .066
    Art.rod(_torch, "RearCap", Vector3.BACK * -.153, Vector3.BACK * -.117, .113, metal).position.y = .066
    Art.rod(_torch, "ReflectorHousing", Vector3.BACK * .108, Vector3.BACK * .236, .153, housing).position.y = .066
    Art.rod(_torch, "Bezel", Vector3.BACK * .196, Vector3.BACK * LENS, .151, metal).position.y = .066
    for i in 8:
        var angle := TAU * i / 8.
        var edge := Vector3(sin(angle) * .141, .066 + cos(angle) * .141, .207)
        Art.rod(_torch, "BezelStud", edge, edge + Vector3.BACK * .021, .013, housing)
    Art.rod(_torch, "LensGasket", Vector3.BACK * .253, Vector3.BACK * .260, .128, webbing).position.y = .066
    Art.rod(_torch, "GlassLens", Vector3.BACK * .259, Vector3.BACK * .267, .107, _glass).position.y = .066
    Art.rod(_torch, "Reflector", Vector3.BACK * .266, Vector3.BACK * .269, .067, metal).position.y = .066
    Art.rod(_torch, "Bulb", Vector3.BACK * .268, Vector3.BACK * .281, .040, _glass).position.y = .066
    for part in _torch.get_children():
        if part.mesh.top_radius >= .065: part.mesh.radial_segments = 32
    var trigger := Art.rod(_torch, "Trigger", Vector3.ZERO, Vector3.UP * .034, .027, metal)
    trigger.position = Vector3(.056, .036, .050)

    var beam := QuadMesh.new()
    beam.size = Vector2(1.52, 1.52)
    _beam_paint.shader = BEAM
    U.bind_color(_beam_paint, ^"shader_parameter/light_color", &"attention_balloons.light")
    _beam = Art.piece(_torch, "TorchBeam", beam, _beam_paint)
    _beam.position = Vector3(0., .066, LENS + .055)
    _beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _spill.position = Vector3(.0, .12, .24)
    _spill.omni_range = 1.14
    _spill.omni_attenuation = 1.14
    U.bind_color(_spill, ^"light_color", &"attention_balloons.light")
    _torch.add_child(_spill)

func _strap(start: Vector3, end: Vector3, material: Material) -> void:
    var strip := BoxMesh.new()
    strip.size = Vector3(.065, start.distance_to(end), .023)
    var strap := Art.piece(_harness, "Webbing", strip, material)
    strap.position = (start + end) * .5
    strap.quaternion = Quaternion(Vector3.UP, (end - start).normalized())

static func _balloon_mesh() -> ArrayMesh:
    if _envelope_mesh: return _envelope_mesh
    var sphere := SphereMesh.new()
    sphere.radius = .274
    sphere.height = .744
    sphere.radial_segments = 28
    sphere.rings = 16
    var arrays := sphere.get_mesh_arrays()
    var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    for i in points.size():
        var point := points[i]
        # The widest part sits above the pinched neck.
        var fullness := lerpf(.68, 1.13, (point.y + .372) / .744)
        points[i] = point * Vector3(fullness, 1., fullness)
    arrays[Mesh.ARRAY_VERTEX] = points
    _envelope_mesh = ArrayMesh.new()
    _envelope_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    return _envelope_mesh


static func sweep_bounds(view: Camera3D, feet: Vector3) -> Rect2:
    var shape := AABB(Vector3(-.86, -.10, -.72), Vector3(1.72, HEIGHT + .24, 1.83))
    return Art.projected(view, shape, Transform3D(Art.face_camera(view, feet), feet))

static func lantern_center(view: Camera3D, feet: Vector3, head_height: float) -> Vector3:
    return feet + Art.face_camera(view, feet) * Vector3(-.405, head_height - .19, .46)

static func signal_bounds(view: Camera3D, feet: Vector3, head_height: float) -> Rect2:
    # The face and lantern need clearance. The balloons and feet can peek past the window or viewport.
    var stance := Transform3D(Art.face_camera(view, feet), feet)
    var eyes := AABB(Vector3(-.235, head_height - .11, .10), Vector3(.47, .30, .25))
    var face := Art.projected(view, eyes, stance)
    var lens := AABB(Vector3(-.12, -.095, -.05), Vector3(.24, .19, .10))
    var lamp := Art.projected(view, lens, Transform3D(view.global_basis, lantern_center(view, feet, head_height)))
    return face.merge(lamp) if face.has_area() and lamp.has_area() else Rect2()

static func _symbol(beat: float) -> int:
    for i in SOS.size():
        var mark: Vector2i = SOS[i]
        if beat >= mark.x * DOT and beat < (mark.x + mark.y) * DOT: return i
    return -1

static func _pulse(beat: float, index: int) -> float:
    if index < 0: return .0
    var mark: Vector2i = SOS[index]
    var age := beat - mark.x * DOT
    var duration := mark.y * DOT
    return smoothstep(.0, .046, age) * (1. - smoothstep(duration - .049, duration, age))

func begin() -> void:
    phase = Phase.EQUIP
    time = .0
    lift = .0
    _target = .0
    _last_symbol = -1
    hide()

func launch(height: float) -> void:
    _target = height
    _duration = clampf(.78 + height / 2.65, 1.25, 3.45)

func land() -> bool:
    if phase >= Phase.DESCEND: return false
    phase = Phase.DESCEND if lift > .012 else Phase.STOW
    _from = lift
    _duration = clampf(.40 + lift / 3.2, .68, 2.9)
    time = .0
    _set_light(.0)
    return true

func advance(dt: float) -> void:
    time += dt
    match phase:
        Phase.EQUIP:
            if time >= EQUIP_TIME and _target > .0:
                phase = Phase.RISE
                time = .0
        Phase.RISE:
            lift = _target * smoothstep(.0, _duration, time)
            if time >= _duration:
                phase = Phase.HOVER
                time = .0
        Phase.HOVER:
            lift = _target + .043 * sin(time * 2.45) * smoothstep(.0, .63, time)
        Phase.DESCEND:
            lift = _from * (1. - smoothstep(.0, _duration, time))
            if time >= _duration:
                phase = Phase.STOW
                time = .0
        Phase.STOW:
            lift = .0
            if time >= STOW_TIME:
                phase = Phase.DONE
                hide()

func crouch() -> float:
    if phase == Phase.EQUIP:
        return smoothstep(.06, .32, time) * (1. - smoothstep(.62, EQUIP_TIME, time))
    if phase == Phase.STOW:
        return 1. - smoothstep(.08, STOW_TIME, time)
    if phase == Phase.DESCEND:
        return smoothstep(_duration - .25, _duration, time)
    return .0

func hold(facing: Basis, feet: Vector3, torso: Transform3D, grip: Vector3, other: Vector3, elapsed: float) -> void:
    if not is_instance_valid(camera) or phase == Phase.DONE: return
    _harness.global_transform = torso
    var fastening := smoothstep(.65, 1.10, elapsed)
    var clip := feet + facing * Vector3(.0, .66, -.255)
    _cluster.global_transform = Transform3D(facing, other.lerp(clip, fastening))
    var inflation := smoothstep(.27, 1.22, elapsed)
    if phase == Phase.STOW: inflation *= 1. - smoothstep(.14, STOW_TIME, time)
    _cluster.visible = inflation > .005
    var volume := maxf(.028, inflation)
    for i in _envelopes.size():
        var mount := _envelopes[i]
        var sway := sin(elapsed * 2.27 + i * 1.95)
        var center: Vector3 = ENVELOPES[i] * inflation
        center.y += .031 * sway * inflation
        mount.transform = Transform3D(Basis(Vector3.BACK, (.12 * (1. - i) + .032 * sway) * inflation)
            .scaled_local(Vector3.ONE * volume), center)
        var knot := mount.transform * Vector3.DOWN * .413
        var root := Vector3.UP * .025
        var cord := _tethers[i]
        var axis := knot - root
        if axis.length_squared() > .0001:
            cord.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized()))
                .scaled_local(Vector3(1., axis.length(), 1.)), (knot + root) * .5)
    var toward := (camera.global_position - grip).normalized()
    var aim := Basis.looking_at(toward, Vector3.UP, true)
    _torch.global_transform = Transform3D(aim, grip)
    _torch.visible = elapsed > .58 and (phase != Phase.STOW or time < .33)
    var beat := fposmod(time, SIGNAL_PERIOD)
    var note := _symbol(beat) if phase == Phase.HOVER else -1
    if note >= 0 and note != _last_symbol: clicked.emit()
    _last_symbol = note
    _set_light(_pulse(beat, note))
    show()

func _set_light(strength: float) -> void:
    brightness = strength
    _glass.emission_energy_multiplier = .15 + 6.3 * brightness
    var lit := brightness > .012
    _beam.visible = lit
    _spill.visible = lit
    if not lit: return
    _beam_paint.set_shader_parameter("brightness", brightness)
    _spill.light_energy = .34 * brightness
