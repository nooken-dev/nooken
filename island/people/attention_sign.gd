extends Node3D
## A placard held by one paw. The face stays square to the camera as the
## agent lifts it, and the pole starts at the solved grip.
const U := preload("res://ui/paint.gd")
const SIZE := Vector2(1.32, .58)
const DEPTH := .046
const LIFT := .105
const LETTER_SIZE := 64
const COPY := {
    "input": "INPUT\nNEEDED",
    "review": "REVIEW\nREQUEST",
    "permission": "PERMISSION\nREQUEST",
}

var view: Camera3D
var reduced_motion := false
var _board := Node3D.new()
var _pole := MeshInstance3D.new()
var _lettering := Label3D.new()

func _init() -> void:
    name = "AttentionSign"
    hide()
    _board.name = "Board"
    add_child(_board)
    var back := BoxMesh.new()
    back.size = Vector3(SIZE.x, SIZE.y, DEPTH)
    var edge := _paint(&"attention_sign.frame")
    _piece(_board, back, edge)
    var face := QuadMesh.new()
    face.size = SIZE - Vector2.ONE * .066
    var enamel := _paint(&"attention_sign.face")
    enamel.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _piece(_board, face, enamel).position.z = DEPTH * .5 + .001

    var handle := CylinderMesh.new()
    handle.height = 1.
    handle.top_radius = .023
    handle.bottom_radius = .023
    handle.radial_segments = 12
    _pole.mesh = handle
    _pole.material_override = edge
    add_child(_pole)
    _lettering.position.z = DEPTH * .5 + .004
    _lettering.font = U.font(960)
    _lettering.font_size = LETTER_SIZE
    _lettering.line_spacing = -6
    _lettering.outline_size = 0
    U.bind_color(_lettering, ^"modulate", &"attention_sign.lettering")
    _board.add_child(_lettering)

func _paint(role: StringName) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.roughness = .79
    material.disable_fog = true
    U.bind_color(material, ^"albedo_color", role)
    return material

func _piece(parent: Node3D, mesh: Mesh, paint: Material) -> MeshInstance3D:
    var piece := MeshInstance3D.new()
    piece.mesh = mesh
    piece.material_override = paint
    piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(piece)
    return piece

func message(kind: String) -> void:
    var words: String = COPY[kind]
    if _lettering.text == words: return
    _lettering.text = words
    var width := 0.
    for line: String in words.split("\n"):
        width = maxf(width, _lettering.font.get_string_size(line, HORIZONTAL_ALIGNMENT_CENTER, -1, LETTER_SIZE).x)
    var height := 2. * _lettering.font.get_height(LETTER_SIZE) + _lettering.line_spacing
    _lettering.pixel_size = minf((SIZE.x - .14) / width, (SIZE.y - .13) / height)

static func layout(camera: Camera3D, feet: Vector3, height: float) -> Transform3D:
    var axes := camera.get_camera_transform().basis
    var crown := feet + Vector3.UP * (height + .16) + axes.z * .10
    var pixels := camera.unproject_position(crown).distance_to(camera.unproject_position(crown + axes.x * SIZE.x))
    # Keep the words readable while zoomed out and the card modest up close.
    var proportion := clampf(pixels, 136., 216.) / maxf(pixels, 1.)
    var center := crown + axes.y * (SIZE.y * proportion * .5 + .045)
    return Transform3D(axes.scaled(Vector3.ONE * proportion), center)

static func screen_rect(camera: Camera3D, board: Transform3D, extra_lift := 0.) -> Rect2:
    var corner := Vector3(SIZE.x * .5, SIZE.y * .5, DEPTH * .5 + .004)
    var top_left := camera.unproject_position(board * Vector3(-corner.x, corner.y, corner.z)
        + camera.global_basis.y * extra_lift)
    var bottom_right := camera.unproject_position(board * Vector3(corner.x, -corner.y, corner.z))
    return Rect2(top_left, bottom_right - top_left).abs()

func bounds(camera: Camera3D) -> Rect2:
    return screen_rect(camera, _board.global_transform)

func hold(feet: Vector3, height: float, grip: Vector3, raise_amount: float, lift: float) -> void:
    if not view or view.is_position_behind(feet + Vector3.UP * height):
        hide()
        return
    var pose := layout(view, feet, height)
    # Raise into view from below the final position. Keep the face above
    # the character and facing the viewer even as the pole tilts.
    pose.origin += view.global_basis.y * lift
    pose.basis = pose.basis.scaled(Vector3.ONE * lerpf(.72, 1., raise_amount))
    _board.global_transform = pose
    var top := pose * Vector3(-SIZE.x * .36, -SIZE.y * .5 + .03, -DEPTH * .5)
    var axis := top - grip
    var aim := Basis(Quaternion(Vector3.UP, axis.normalized()))
    _pole.global_transform = Transform3D(aim.scaled_local(Vector3(1., axis.length(), 1.)), grip.lerp(top,.5))
    show()
