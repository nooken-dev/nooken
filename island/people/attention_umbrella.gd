extends Node3D
## Lightning burns through the fabric. The visitor throws the exposed ribs away.
signal struck

const U := preload("res://ui/paint.gd")
const Art := preload("res://people/attention_art.gd")
const LIGHTNING := preload("res://people/attention_lightning.gdshader")
const RIPPLE := preload("res://people/attention_ripple.gdshader")
const CANOPY := preload("res://people/attention_canopy.gdshader")
const FIRE := preload("res://people/attention_fire.gdshader")
const PERIOD := 6.0
const TIP := Vector3(0., .89, 0.)
const IMPACT := 1.28
const BURNED := 2.60
const THROW := 3.66
const THROW_TIME := .65
const LEADER_TIME := .18
const BOLT_FADE := .20
const RADIUS := .63
const PANELS := 8
const SKY_HEIGHT := 8.2
const BOLT_PATH := [
    Vector3(1.02, SKY_HEIGHT, -1.32), Vector3(1.23, 6.71, -1.18),
    Vector3(.85, 5.52, -.79), Vector3(1.29, 4.58, -.65), Vector3(.95, 3.69, -.53),
    Vector3(.71, 3.46, -.41), Vector3(.88, 2.83, -.30), Vector3(.38, 2.42, -.18),
    Vector3(.54, 2.09, -.155), Vector3(.28, 1.73, -.10), Vector3(.43, 1.55, -.065),
    Vector3(.137, 1.21, .005), Vector3(.265, 1.075, .016), Vector3(.147, .745, .034),
    Vector3(.187, .630, .021), Vector3(.068, .448, .023), Vector3(.089, .290, .019),
    Vector3(.021, .126, .0), Vector3(.036, .075, .015), Vector3.ZERO,
]
const HOUSING := AABB(Vector3(-.65, -.14, -.65), Vector3(1.30, 1.05, 1.30))

static var _bolt_mesh: ArrayMesh
static var _cloth_mesh: ArrayMesh
var reduced_motion := false
var hand := 0
var _umbrella := Node3D.new()
var _crown := Node3D.new()
var _canopy: MeshInstance3D
var _cloth := ShaderMaterial.new()
var _frame := Art.paint(&"attention_umbrella.frame")
var _flames: Array[MeshInstance3D] = []
var _bolt: MeshInstance3D
var _bolt_paint := ShaderMaterial.new()
var _ripple: MeshInstance3D
var _ripple_paint := ShaderMaterial.new()
var _flash := OmniLight3D.new()
var _last_strike := -1
var _release := Transform3D.IDENTITY
var _released := false

func _init() -> void:
    name = "AttentionUmbrella"
    hide()
    add_child(_umbrella)
    _crown.position = TIP
    _umbrella.add_child(_crown)
    var handle := Art.paint(&"attention_umbrella.trim")
    Art.rod(_umbrella, "Shaft", Vector3.DOWN * .08, TIP, .022, _frame)
    for segment in 7:
        var a := float(segment) * PI / 7.
        var b := float(segment + 1) * PI / 7.
        var center := Vector3(.0, -.056, .084)
        Art.rod(_umbrella, "Hook", center + Vector3(0., -sin(a), -cos(a)) * .084,
            center + Vector3(0., -sin(b), -cos(b)) * .084, .033, handle)
    for i in PANELS:
        var angle := TAU * i / PANELS
        var shoulder := _fabric(angle, .58)
        Art.rod(_crown, "Rib", Vector3.ZERO, shoulder, .014, _frame)
        Art.rod(_crown, "Rib", shoulder, _fabric(angle, 1.), .012, _frame)
        Art.rod(_crown, "Brace", Vector3.DOWN * .48, shoulder, .009, _frame)
    _cloth.shader = CANOPY
    for role: String in ["cloth", "trim", "ember"]:
        U.bind_color(_cloth, NodePath("shader_parameter/" + role), StringName("attention_umbrella." + role))
    _canopy = Art.piece(_crown, "Fabric", _canopy_mesh(), _cloth)

    _bolt_paint.shader = LIGHTNING
    U.bind_color(_bolt_paint, ^"shader_parameter/core", &"attention_umbrella.bolt_core")
    U.bind_color(_bolt_paint, ^"shader_parameter/fringe", &"attention_umbrella.bolt_fringe")
    _bolt = Art.piece(self, "Lightning", _lightning_mesh(), _bolt_paint)
    _bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _ripple_paint.shader = RIPPLE
    U.bind_color(_ripple_paint, ^"shader_parameter/flash_color", &"attention_umbrella.bolt_fringe")
    var disc := QuadMesh.new()
    disc.size = Vector2(.83, .83)
    _ripple = Art.piece(self, "Impact", disc, _ripple_paint)
    _ripple.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _flash.omni_range = 2.5
    _flash.omni_attenuation = 1.8
    U.bind_color(_flash, ^"light_color", &"attention_umbrella.bolt_fringe")
    add_child(_flash)

    var flame := ShaderMaterial.new()
    flame.shader = FIRE
    U.bind_color(flame, ^"shader_parameter/outer", &"attention_umbrella.ember")
    U.bind_color(flame, ^"shader_parameter/core", &"attention_umbrella.spark")
    var tongue := QuadMesh.new()
    tongue.size = Vector2(.32, .48)
    for i in 7:
        var piece := Art.piece(self, "Flame", tongue, flame)
        piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _flames.append(piece)

static func _fabric(angle: float, reach: float) -> Vector3:
    return Vector3(sin(angle) * RADIUS * reach, -.29 * pow(reach, 1.6), cos(angle) * RADIUS * reach)

static func _canopy_mesh() -> ArrayMesh:
    if _cloth_mesh: return _cloth_mesh
    var mesh := SurfaceTool.new()
    mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in PANELS:
        for j in 3:
            for uv: Vector2 in [Vector2(0., j), Vector2(1., j), Vector2(1., j + 1),
                    Vector2(0., j), Vector2(1., j + 1), Vector2(0., j + 1)]:
                var reach := uv.y / 3.
                mesh.set_uv(Vector2(uv.x, reach))
                mesh.add_vertex(_fabric(TAU * (i + uv.x) / PANELS, reach))
    mesh.generate_normals()
    _cloth_mesh = mesh.commit()
    return _cloth_mesh

static func _lightning_mesh() -> ArrayMesh:
    if _bolt_mesh: return _bolt_mesh
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var first := _stroke(surface, BOLT_PATH, .051, 0)
    first = _stroke(surface, [BOLT_PATH[6], Vector3(1.13, 2.44, -.07), Vector3(1.04, 2.31, -.02),
        Vector3(1.20, 2.14, .09), Vector3(1.28, 1.87, .04), Vector3(1.51, 1.61, .07)], .028, first)
    _stroke(surface, [BOLT_PATH[11], Vector3(.32, .985, .082), Vector3(.298, .880, .083),
        Vector3(.407, .742, .146), Vector3(.386, .624, .151), Vector3(.459, .526, .18)], .022, first)
    _bolt_mesh = surface.commit()
    return _bolt_mesh

static func _stroke(surface: SurfaceTool, points: Array, width: float, first: int) -> int:
    for i in points.size():
        var from: Vector3 = points[maxi(0, i - 1)]
        var to: Vector3 = points[mini(i + 1, points.size() - 1)]
        var tangent := to - from
        var across := Vector3(-tangent.y, tangent.x, .0).normalized()
        var span := width * lerpf(1., .11, pow(float(i) / (points.size() - 1), 1.55))
        for edge in 2:
            surface.set_uv(Vector2(float(edge), .0))
            surface.add_vertex(points[i] + across * span * (2. * edge - 1.))
        if i == 0: continue
        var current := first + i * 2
        for vertex: int in [current - 2, current - 1, current, current - 1, current + 1, current]:
            surface.add_index(vertex)
    return first + points.size() * 2

static func side(lead: int) -> float:
    return -1. if lead == 0 else 1.

static func estimated_grip(camera: Camera3D, feet: Vector3, height: float, lead: int) -> Transform3D:
    var stance := Art.face_camera(camera, feet)
    return Transform3D(stance, feet + stance * Vector3(side(lead) * .49, height * .49, .33))

static func sweep_bounds(camera: Camera3D, feet: Vector3, height: float, lead: int, still: bool) -> Rect2:
    var grip := estimated_grip(camera, feet, height, lead)
    var side_space := Vector3(side(lead) * 1.02, .0, -.25)
    var sweep := HOUSING.grow(.13)
    if not still:
        sweep = sweep.merge(AABB(side_space + Vector3(-.71, -.43, -.70), Vector3(1.42, 1.55, 1.40)))
        sweep = sweep.expand(Vector3(.0, 1.43, .0))
    return Art.projected(camera, sweep, grip)

func bounds(camera: Camera3D) -> Rect2:
    return Art.projected(camera, HOUSING, _umbrella.global_transform) if _umbrella.visible else Rect2()

func begin() -> void:
    _last_strike = -1
    _released = false
    hide()

func hold(facing: Basis, grip: Vector3, elapsed: float) -> void:
    var beat := .82 if reduced_motion else fposmod(elapsed, PERIOD)
    var age := beat - IMPACT
    var recoil := smoothstep(-.045, .045, age) * (1. - smoothstep(.09, .29, age))
    var toss := smoothstep(THROW - .24, THROW, beat)
    var opening := .18 + .82 * smoothstep(.14, .70, beat)
    _crown.scale = Vector3(opening, 1., opening)
    var hand_side := side(hand)
    var tilt := Basis.from_euler(Vector3(.13 + .29 * recoil, .0, hand_side * (-.12 - .37 * toss)))
    var pose := Transform3D(facing * tilt, grip)
    if beat < THROW:
        _released = false
        _umbrella.global_transform = pose
    elif beat < THROW + THROW_TIME:
        if not _released:
            _release = pose
            _released = true
        var flight := (beat - THROW) / THROW_TIME
        _umbrella.global_transform = Transform3D(_release.basis * Basis(Vector3.BACK, -hand_side * flight * 2.45),
            _release.origin + facing * Vector3(hand_side * .94 * flight, .52 * flight - .78 * flight * flight, -.24 * flight))
    _umbrella.visible = beat < THROW + THROW_TIME
    _canopy.visible = beat < BURNED
    var burn := 1.13 * smoothstep(IMPACT, BURNED, beat)
    _cloth.set_shader_parameter("burn", burn)
    var tip := _umbrella.to_global(TIP)
    _strike(tip, facing * Basis.from_scale(Vector3(hand_side, 1., 1.)), age)
    for i in _flames.size():
        var flame := _flames[i]
        var life := (age - i * .072) / 1.27
        flame.visible = life > .0 and life < 1.
        if not flame.visible: continue
        var radius := minf(.86, life + .12)
        flame.global_position = tip + facing * (_fabric(i * 2.4, radius) + Vector3.UP * (.11 + .18 * life))
        flame.scale = Vector3.ONE * maxf(.02, sin(PI * life) * (.80 + .18 * sin(24. * elapsed + i)))
    var cycle := floori(elapsed / PERIOD)
    if age >= .0 and not reduced_motion and cycle != _last_strike:
        _last_strike = cycle
        struck.emit()
    show()

func _strike(tip: Vector3, facing: Basis, age: float) -> void:
    _bolt.visible = age >= -LEADER_TIME and age < BOLT_FADE
    _ripple.visible = age >= .0 and age < .40
    _flash.visible = _ripple.visible
    if _bolt.visible:
        _bolt.global_transform = Transform3D(facing, tip)
        var descent := clampf(1. + age / LEADER_TIME, .0, 1.)
        _bolt_paint.set_shader_parameter("tip_height", lerpf(SKY_HEIGHT, -.08, pow(descent, .48)))
        _bolt_paint.set_shader_parameter("grounded", smoothstep(-.016, .016, age))
        _bolt_paint.set_shader_parameter("intensity", 1. - smoothstep(.02, BOLT_FADE, age))
    if _ripple.visible:
        var burst := 1. - smoothstep(.019, .24, age)
        _ripple.global_transform = Transform3D(facing, tip)
        _ripple_paint.set_shader_parameter("outward", side(hand))
        _ripple_paint.set_shader_parameter("progress", age / .40)
        _ripple_paint.set_shader_parameter("flash", .82 * burst)
        _flash.global_position = tip + Vector3.UP * .16
        _flash.light_energy = 2.9 * burst
