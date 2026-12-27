extends "res://world/people/actor.gd"
## Bind rigid attachments and an optional weighted mesh to the shared crew rig.
const JOINTS := [&"Head", &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR",
    &"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR"]
const PINCH := Vector3(-.039, -.071, .060)
const PENCIL_GRIP := _BARREL * .565
const PAGE_GRIP := Vector3(-.154, -.023, -.003)

var artwork: PackedScene
var rig_scale := 1.
var _blink_nodes: Array[Node3D] = []
var _blink_heights: Array[float] = []
var _art_size := Vector3.ZERO
var _skin: Skeleton3D
var _bindings: Array[Binding] = []
var _hand_rig := false
var _reach := .0
var _support := Vector3.ZERO

class Binding:
    var bone: int
    var joint: Node3D
    var offset: Transform3D


func setup(_which := "", outfit := 0) -> void:
    super.setup("otter", outfit)


func _prepare_appearance() -> void:
    # The donor's ear position is only valid for its own head mesh.
    _tuck_pencil = false
    _model.scale = Vector3.ONE * rig_scale
    _upright_model = _model.transform
    for part: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
        if part in [_part.Notebook, _part.Pencil]: continue
        part.layers = 0
        part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var art := artwork.instantiate() as Node3D
    _model.add_child(art)
    _art_size = artwork.get_meta(&"visitor_size", Vector3.ZERO) * art.scale
    _skin = null
    _hand_rig = false
    _bindings.clear()
    _blink_nodes.clear()
    _blink_heights.clear()
    for eye_name in ["BlinkL", "BlinkR"]:
        var eye := art.find_child(eye_name, true, false) as Node3D
        _blink_nodes.append(eye if eye and eye.visible else null)
        _blink_heights.append(eye.scale.y if eye else 1.)
    for node: Node3D in art.find_children("*", "Node3D", true, false):
        if node is Skeleton3D:
            _skin = node
        elif node.name in JOINTS and not node is BoneAttachment3D and not (node is MeshInstance3D and node.skin):
            node.reparent(_part[node.name])
    art.reparent(_part.Body)
    if _skin:
        _hand_rig = _skin.find_bone(&"HandL") >= 0 and _skin.find_bone(&"HandR") >= 0
        # Preserve authored bone axes and the fitted model's origin at rest.
        for bone in _skin.get_bone_count():
            var key := _skin.get_bone_name(bone)
            if key != &"Body" and key not in JOINTS: continue
            var link := Binding.new()
            link.bone = bone
            link.joint = _part[key]
            var rest := _skin.global_transform * _skin.get_bone_global_rest(bone)
            link.offset = link.joint.global_transform.affine_inverse() * rest
            _bindings.append(link)


func pose(speed: float, action: String, delta: float, seated := false, seat_weight := -1., knocked_out := false) -> void:
    super.pose(speed, action, delta, seated, seat_weight, knocked_out)
    if not _skin: return
    var to_skin := _skin.global_transform.affine_inverse()
    for link in _bindings:
        _skin.set_bone_global_pose(link.bone, to_skin * link.joint.global_transform * link.offset)


func _wave_angles() -> Vector2:
    # Keep the waving hand outside a visitor's hair and headwear.
    return Vector2(1.509 if _hand_rig else 1.579, .70)


func _lap_target(side: float) -> Vector3:
    # Allow for a layer of clothing over each thigh.
    return Vector3(side * .148, .128, .19)


func _arm(i: int, breath: float) -> void:
    _reach = .0
    _support = Vector3(.0, -.042, .006)
    super._arm(i, breath)
    if not _hand_rig: return
    var arm := _rig_sides[i]
    var sign_x := 1. if i == 1 else -1.
    var hello := _wave if i == 1 else .0
    # Turn the back of a resting hand toward the viewer. Show the palm in
    # a greeting. Distribute pronation along the forearm and wrist.
    var turn := sign_x * lerpf(-.332, .681, hello) * (1. - _reach)
    if hello > .0:
        arm.upper.basis = Basis(Vector3.UP, .20 * hello) * arm.upper.basis
    arm.upper.rotate_object_local(Vector3.BACK, sign_x * .027 * (1. - hello) * (1. - _reach))
    arm.lower.rotate_object_local(Vector3.UP, turn)
    arm.hand.rotate_object_local(Vector3.UP, turn)
    var wrist := _part.Body.transform * arm.upper.transform * arm.lower.transform * arm.hand.transform
    _palms[i] = wrist * _support


func _typing_amount(i: int) -> float:
    return _field.amount[i] if _field and _field.gear == "terminal" else .0


func _arm_spread(upper: Node3D) -> float:
    var right := upper.position.x > .0
    var typing := _typing_amount(1 if right else 0)
    if _hand_rig and (typing > .0 or _remote > .0):
        return _remote * (1.2 if right else -.16) + typing * (1.25 if right else .12)
    return super._arm_spread(upper)


func _keyboard_wrist(right: bool) -> Transform3D:
    var deck := _field._mount
    if right:
        # Strike the active key with the finger pads, keeping the wrist above the deck.
        var key := deck.affine_inverse() * _field.palms[1]
        var down := Basis(Vector3.UP, -.42) * Basis(Vector3.RIGHT, -1.26) * Basis(Vector3.UP, -1.64)
        return deck * Transform3D(down, Vector3(key.x + .012, key.y - .026, -.108 + .58 * key.z))
    # The palm supports the underside and the thumb wraps the outer rim.
    var up := Basis(Vector3.UP, .32) * Basis(Vector3.RIGHT, -1.60) * Basis(Vector3.UP, -1.51)
    return deck * Transform3D(up, Vector3(-.235, -.053, -.090))


func _writing_wrist(right: bool) -> Transform3D:
    if not right:
        var page_rest := Basis.from_euler(Vector3(.847, -.162, -.046))
        var hold := Basis(Vector3.UP, .20) * Basis(Vector3.RIGHT, -1.33) * Basis(Vector3.UP, -.28)
        return _book * Transform3D(page_rest.transposed() * hold, Vector3(-.197, -.070, -.022))
    # Aim the web between the thumb and index finger along the moving barrel.
    var shaft := Basis(Quaternion(Vector3(.85, .425, -.145).normalized(), _nib.basis * _BARREL.normalized()))
    var back := 1. - smoothstep(.277, .322, _nib.origin.z)
    var hold := shaft * Basis(Vector3.UP, -.42 - .16 * back) * Basis(Vector3.RIGHT, -1.47 - .15 * back)
    return Transform3D(hold, _nib * PENCIL_GRIP - hold * PINCH)


func _attachments(action: String) -> void:
    super._attachments(action)
    if not _hand_rig or not _part.Notebook.visible: return
    # Grow and stow each prop around the moving fingers. Once the hand
    # reaches its writing pose, the nib and page drive the stroke together.
    var draw := 1. - smoothstep(.975, .999, _remote)
    if draw <= .0: return
    var edge := _writing_wrist(false).affine_inverse() * (_book * PAGE_GRIP)
    var book := _part.Notebook
    book.global_position += (_part.HandL.to_global(edge) - book.to_global(PAGE_GRIP)) * draw
    var pencil := _part.Pencil
    if pencil.visible:
        pencil.global_position += (_part.HandR.to_global(PINCH) - pencil.to_global(PENCIL_GRIP)) * draw


func _solve_arm(upper: Node3D, lower: Node3D, hand: Node3D, target: Vector3, amount: float, grip: float) -> void:
    _reach = amount
    var right := upper.position.x > .0
    var typing := _typing_amount(1 if right else 0)
    var writing := smoothstep(.1, .89, _remote)
    if not _hand_rig or typing + writing < .0001:
        super._solve_arm(upper, lower, hand, target, amount, grip)
        return
    # Both props briefly have weight when changing assignments. Solve one
    # interpolated goal so the elbow does not jump to the next pose.
    var goal := _writing_wrist(right) if writing > .0 else Transform3D.IDENTITY
    if typing > .0:
        var keys := _keyboard_wrist(right)
        goal = goal.interpolate_with(keys, typing / (writing + typing))
        if not right:
            _support = _support.lerp(keys.affine_inverse() * _field.palms[0], typing)
    var blend := minf(1., typing + writing)
    super._solve_arm(upper, lower, hand, target.lerp(goal.origin, blend), amount, blend)
    # Roll around the actual elbow-to-wrist axis, keeping the endpoint fixed.
    var across := (upper.basis * lower.basis).transposed() * goal.basis.x
    lower.basis *= Basis(-hand.position.normalized(), atan2(-across.z, across.x) * blend * .72)
    var local := ((upper.basis * lower.basis).transposed() * goal.basis).orthonormalized()
    hand.basis = hand.basis.slerp(local, blend).orthonormalized()


func _head(breath: float, idle: float) -> void:
    super._head(breath, idle)
    # Both painted lashes should appear together even if one lid leads slightly.
    var open := (_rig_sides[0].eye.scale.y + _rig_sides[1].eye.scale.y) * .5 >= .22
    for i in _blink_nodes.size():
        if _blink_nodes[i]:
            _blink_nodes[i].scale.y = _blink_heights[i] * _rig_sides[i].eye.scale.y
            _blink_nodes[i].visible = open


func pick_height() -> float:
    # Leave room above the crown for the rig's breathing motion.
    return maxf(super.pick_height(), _art_size.y + .02) * rig_scale


func head_radius() -> float:
    return super.head_radius() * rig_scale


func pick_bounds() -> AABB:
    var box := super.pick_bounds()
    if _knockout > .0: return box
    var diameter := Vector2(_art_size.x, _art_size.z).length()
    var span := Vector3(maxf(box.size.x, diameter) * rig_scale, box.size.y, maxf(box.size.z, diameter) * rig_scale)
    return AABB(box.get_center() - .5 * span, span)
