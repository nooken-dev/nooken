extends "res://people/attention_act.gd"
## Return Flight. The glider leaves the throwing paw on a banked loop,
## passes in front of the visitor, then settles into the same outstretched paw.
const BOUNDS := AABB(Vector3(-.69, -.04, -.41), Vector3(1.38, 1.91, 1.04))
const SIGHT := [Vector3(1.16, 1.23, .88), Vector3(.87, 1.93, 1.24), Vector3(.0, 2.13, .76),
    Vector3(-1.03, 1.80, .43), Vector3(-1.06, 1.13, .95), Vector3(-.35, .84, 1.27)]
const RELEASE := 1.06
const CATCH := 3.71
var plane := Node3D.new()
var trail: Array[MeshInstance3D] = []
var _origin := Vector3.ZERO
var _target := Vector3.ZERO
var _knots: Array[Vector3] = []
var _throw := .0
var _reach := .0
var _flight := .0
var _bank := .0

func _init() -> void:
    super(5.05)
    add_child(plane)
    var paper := paint("paper", .16)
    var edge := paint("coral", .15)
    var keel := paint("sea", .14)
    var chalk := paint("foam", .45)
    for material in [paper, edge, keel]:
        material.cull_mode = BaseMaterial3D.CULL_DISABLED
    var nose := Vector3(.0, .03, .42)
    for sign_x in [-1., 1.]:
        var root := Vector3(sign_x * .047, .045, -.275)
        var wing := Vector3(sign_x * .367, .133, -.367)
        var base := Vector3(.0, -.112, -.258)
        _fold(nose, root, base, keel)
        _fold(nose, root, wing, paper)
        _fold(nose, wing, wing.lerp(root, .184), edge, .004)
        _fold(nose, root.lerp(wing, .035), root, keel, .004)
        _fold(root.lerp(nose, .17), wing.lerp(nose, .17), root.lerp(nose, .24), edge, .005)
    for i in 15:
        var fleck := bead(self, "Slipstream", Vector3.ZERO, .026, chalk)
        fleck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        trail.append(fleck)

func _fold(a: Vector3, b: Vector3, c: Vector3, material: Material, offset := .0) -> void:
    var face := SurfaceTool.new()
    face.begin(Mesh.PRIMITIVE_TRIANGLES)
    for corner: Vector3 in [a, b, c]:
        face.add_vertex(corner + Vector3.UP * offset)
    face.generate_normals()
    Art.piece(plane, "Fold", face.commit(), material)

func _motion() -> void:
    _throw = window(.14, .64, .75, RELEASE)
    _reach = window(.71, RELEASE, 1.16, 1.58) + window(3.16, 3.6, CATCH, 4.13)
    _flight = clampf((time - RELEASE) / (CATCH - RELEASE), .0, 1.)
    _bank = sin(_flight * TAU)
    crouch = .075 * _throw + .056 * window(3.62, 3.79, 3.84, 4.08)
    gaze = Vector3(-.32 * sin(PI * _flight), .57 * side * _bank, .16 * side * _bank)
    brows = .025 * _reach
    if crossed(RELEASE): sounded.emit("attention_swish")
    if crossed(CATCH): sounded.emit("attention_snap")

func gesture(field, body: Node3D) -> void:
    field.palms[hand] = Vector3(.44 * side, .24, .17).lerp(Vector3(.53 * side, .46, -.077), _throw)
    field.palms[hand] = field.palms[hand].lerp(Vector3(.388 * side, .46, .405), _reach)
    field.amount[hand] = smoothstep(.0, .33, elapsed)
    field._wave(1 - hand, elapsed, window(1.55, 1.87, 2.64, 3.15))
    body.rotation += Vector3(.162 * _reach, side * (.3 * _reach - .48 * _throw + .21 * _bank), .122 * side * _bank)

func _path(u: float) -> Vector3:
    var t := clampf(u, .0, 1.) * (SIGHT.size() + 1)
    var i := mini(SIGHT.size(), floori(t)) + 1
    return _knots[i].cubic_interpolate(_knots[i + 1], _knots[i - 1], _knots[i + 2], t - i + 1.)

func _place() -> void:
    var grip: Vector3 = palms[hand] + Vector3(.0, .094, .035)
    if time <= RELEASE or crossed(RELEASE):
        _origin = grip
        _target = grip
    if crossed(RELEASE):
        _knots = [_origin - Vector3(.34 * side, .12, .37), _origin]
        for key: Vector3 in SIGHT: _knots.append(Vector3(key.x * side, key.y, key.z))
        _knots.append(_target)
        _knots.append(_target + Vector3(.45 * side, .047, -.41))
    var tangent := Vector3(side * .51, .14, .82)
    var roll := .10 * side
    var at := grip
    if time >= RELEASE and time < CATCH:
        _target = _origin.lerp(grip, smoothstep(3.32, CATCH, time))
        _knots[-2] = _target
        _knots[-1] = _target + Vector3(.45 * side, .047, -.41)
        at = _path(_flight)
        tangent = (_path(_flight + .002) - _path(_flight - .002)).normalized()
        roll += (.62 * sin(PI * _flight) + .36 * sin(_flight * TAU * 2.)) * side
    elif time >= CATCH:
        var settle := smoothstep(CATCH, 4.42, time)
        tangent = Vector3(.76 * side, .13, -.655).slerp(tangent.normalized(), settle)
    plane.position = at
    plane.basis = Basis.looking_at(tangent, Vector3.UP, true) * Basis(Vector3.BACK, roll)
    plane.scale = Vector3.ONE * maxf(.02, smoothstep(.0, .4, elapsed))
    for i in trail.size():
        var age := time - RELEASE - (i + 1) * .023
        var mark := trail[i]
        mark.visible = age > .0 and age < CATCH - RELEASE
        if not mark.visible: continue
        mark.position = _path(age / (CATCH - RELEASE))
        var size := (1. - i * .059) * (1. if i % 3 == 0 else .63)
        mark.scale = Vector3.ONE * size
