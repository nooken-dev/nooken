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
    Art.mount(_harness, &"Webbing", webbing)
    Art.mount(_harness, &"Buckle", metal)
    Art.mount(_harness, &"HarnessPack", housing)
    Art.mount(_cluster, &"TetherClip", metal)
    var line := Art.paint(&"attention_balloons.cord")
    for i in ENVELOPES.size():
        var mount := Node3D.new()
        mount.name = "Balloon"
        _cluster.add_child(mount)
        var skin := Art.paint(SKINS[i])
        skin.roughness = .29
        skin.rim_enabled = true
        skin.rim = .37
        Art.mount(mount, &"HeliumEnvelope", skin)
        Art.mount(mount, &"TwistTie", line)
        _envelopes.append(mount)
        # A unit-length cord centred at the origin stretches between the
        # moving knot and clip without rebuilding geometry during flight.
        var tether := Art.mount(_cluster, &"TwistedCord", line)
        tether.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _tethers.append(tether)

    Art.mount(_torch, &"RubberGrip", webbing)
    Art.mount(_torch, &"LampCase", housing)
    Art.mount(_torch, &"LanternTrim", metal)
    Art.mount(_torch, &"GlassLens", _glass)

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
        var knot := mount.transform * (Vector3.DOWN * .413)
        var root := Vector3.UP * .025
        var cord := _tethers[i]
        var axis := knot - root
        # The knot can pass through the clip during inflation and stow.
        # Hide the slack cord until its endpoints separate again.
        cord.visible = axis.length_squared() > .0001
        if cord.visible:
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
