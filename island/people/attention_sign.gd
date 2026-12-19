extends Node3D
## An enamel harbor paddle with a rigid handle, a rolled rim and raised
## lettering. The visitor carries it at the wrist, in the visitor's space.
const U := preload("res://ui/paint.gd")
const PERIOD := 6.2
const REST := Vector3(-.28, .16, .46)
const RADIUS := .384
const HEAD_AT := .592
const BOARD := AABB(Vector3(-RADIUS, -RADIUS, -.096), Vector3(RADIUS * 2., RADIUS * 2., .194))
const CAST := [
    [0., REST],
    [.12, Vector3(-.10, -.46, .74)],
    [.27, Vector3(-.07, -1.26, .97)],
    [.56, Vector3(-.50, .82, .86)],
    [.84, Vector3(-.18, -.55, .49)],
    [1.12, Vector3(-.36, .34, .71)],
    [1.44, REST],
]
const WORDS := {"input":"INPUT", "review":"REVIEW", "permission":"PERMISSION"}

static var _sweep := AABB()
var reduced_motion := false
var hand := 0
var _board := Node3D.new()
var _lettering := TextMesh.new()

func _init() -> void:
    name = "AttentionPaddle"
    hide()
    _board.name = "SignalHead"
    _board.position.y = HEAD_AT
    add_child(_board)

    var frame := _paint(&"attention_sign.frame", .36)
    var brass := _paint(&"attention_sign.hardware", .27, .36)
    var wood := _paint(&"attention_sign.wood", .76)
    var grip := _paint(&"attention_sign.grip", .83)
    var face := _paint(&"attention_sign.face", .40, 0., .14)
    var ink := _paint(&"attention_sign.lettering", .45)
    _cylinder(self, "HardwoodHandle", Vector2(.039, .048), .43, Vector3(0., .075, 0.), wood, true)
    _cylinder(self, "WrappedGrip", Vector2(.053, .053), .170, Vector3.ZERO, grip, true)
    for y: float in [-.086, .086]:
        _cylinder(self, "GripBand", Vector2(.055, .055), .015, Vector3(0., y, 0.), brass, true)
    _cylinder(self, "HeadCollar", Vector2(.062, .040), .102, Vector3(0., .246, 0.), brass, true)

    _cylinder(_board, "CastBody", Vector2(.380, .359), .105, Vector3.ZERO, frame)
    _cylinder(_board, "BackPlate", Vector2(.330, .312), .045, Vector3(0., 0., -.044), wood)
    var support := BoxMesh.new()
    support.size = Vector3(.108, .47, .034)
    _piece(_board, "HandleBrace", support, wood).position = Vector3(0., -.081, -.073)
    for y: float in [-.15, .11]:
        _cylinder(_board, "BraceRivet", Vector2(.026, .026), .016, Vector3(0., y, -.086), brass)

    var rolled := TorusMesh.new()
    rolled.outer_radius = RADIUS
    rolled.inner_radius = .325
    rolled.rings = 48
    rolled.ring_segments = 12
    var rim := _piece(_board, "RolledRim", rolled, brass)
    rim.rotation.x = PI * .5
    rim.position.z = .040
    _cylinder(_board, "EnamelFace", Vector2(.326, .345), .025, Vector3(0., 0., .050), face)
    for x: float in [-.272, .272]:
        for y: float in [-.204, .204]:
            _cylinder(_board, "RimStud", Vector2(.017, .021), .017, Vector3(x, y, .066), frame)

    var emblem := TextMesh.new()
    emblem.font = U.font(900)
    _type(emblem, "?", Vector2(.31, .345), .032)
    _piece(_board, "RaisedQuestionMark", emblem, ink).position = Vector3(0., .071, .076)
    _piece(_board, "RequestWord", _lettering, ink).position = Vector3(0., -.181, .070)
    message("input")

static func _paint(role: StringName, roughness: float, metal := 0., glow := 0.) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.roughness = roughness
    material.metallic = metal
    U.bind_color(material, ^"albedo_color", role)
    if glow > 0.:
        # Keep the enamel readable at night while retaining the lit bevels.
        material.emission_enabled = true
        material.emission_energy_multiplier = glow
        U.bind_color(material, ^"emission", role)
    return material

static func _piece(parent: Node3D, title: String, mesh: Mesh, paint: Material) -> MeshInstance3D:
    var piece := MeshInstance3D.new()
    piece.name = title
    piece.mesh = mesh
    piece.material_override = paint
    parent.add_child(piece)
    return piece

static func _cylinder(parent: Node3D, title: String, radii: Vector2, length: float,
        at: Vector3, paint: Material, upright := false) -> void:
    var mesh := CylinderMesh.new()
    mesh.top_radius = radii.x
    mesh.bottom_radius = radii.y
    mesh.height = length
    mesh.radial_segments = 16 if upright else 40
    var piece := _piece(parent, title, mesh, paint)
    piece.position = at
    if not upright: piece.rotation.x = PI * .5

static func _type(mesh: TextMesh, words: String, available: Vector2, relief: float) -> void:
    # TextMesh uses the built-in outline font for the interchangeable words.
    # Some rounded variable-font contours cannot be tessellated along holes.
    mesh.font_size = 64
    mesh.depth = relief
    mesh.pixel_size = .01
    mesh.text = words
    var size := mesh.get_aabb().size
    mesh.pixel_size *= minf(available.x / size.x, available.y / size.y)

func message(kind: String) -> void:
    var word: String = WORDS[kind]
    if _lettering.text != word: _type(_lettering, word, Vector2(.49, .104), .016)

static func wrist_angles(elapsed: float, still: bool) -> Vector3:
    if still: return REST
    var beat := fposmod(elapsed, PERIOD)
    for i in range(1, CAST.size()):
        var key: Array = CAST[i]
        if beat > float(key[0]): continue
        var last: Array = CAST[i - 1]
        return last[1].lerp(key[1], smoothstep(last[0], key[0], beat))
    # The wrist stays quiet during the reading pause.
    return REST

static func turn(elapsed: float, still: bool, lead := 0) -> Basis:
    var angles := wrist_angles(elapsed, still)
    if lead == 1: angles *= Vector3(1., -1., -1.)
    return Basis.from_euler(angles)

static func _projection(camera: Camera3D, box: AABB, pose: Transform3D) -> Rect2:
    var first := pose * box.position
    if camera.is_position_behind(first): return Rect2()
    var result := Rect2(camera.unproject_position(first), Vector2.ZERO)
    for i in range(1, 8):
        var point := pose * box.get_endpoint(i)
        if camera.is_position_behind(point): return Rect2()
        result = result.expand(camera.unproject_position(point))
    return result

static func estimated_grip(camera: Camera3D, feet: Vector3, height: float, lead: int) -> Transform3D:
    var toward := camera.global_position - feet
    var stance := Basis(Vector3.UP, atan2(toward.x, toward.z))
    return Transform3D(stance, feet + stance * Vector3(-.35 if lead == 0 else .35, height * .50, .21))

static func sweep_bounds(camera: Camera3D, feet: Vector3, height: float, lead: int) -> Rect2:
    if not _sweep.has_volume():
        # Use the same wrist arc as the animation. Reserve the full turned
        # silhouette, including the depth of the rim, not just the front face.
        for i in range(33):
            var axes := turn(float(i) / 32. * float(CAST[-1][0]), false)
            var lifted := Transform3D(axes, axes.y * HEAD_AT) * BOARD
            _sweep = _sweep.merge(lifted) if _sweep.has_volume() else lifted
    # Cover the rise of the paw and small differences between animal rigs.
    var allowance := _sweep.grow(.095).expand(_sweep.end + Vector3(.095,.18,.095))
    if lead == 1: allowance.position.x = -allowance.end.x
    return _projection(camera, allowance, estimated_grip(camera, feet, height, lead))

func bounds(camera: Camera3D) -> Rect2:
    return _projection(camera, BOARD, _board.global_transform)

func hold(facing: Basis, grip: Vector3, elapsed: float) -> void:
    global_transform = Transform3D(facing.orthonormalized() * turn(elapsed, reduced_motion, hand), grip)
    show()
