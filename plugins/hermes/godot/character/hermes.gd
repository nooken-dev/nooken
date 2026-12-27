extends "res://world/people/actor.gd"
## The original Hermes mesh follows the live crew rig. Its movement, joint
## poses and held equipment are supplied by Actor, just like the other visitors.

const Messenger := preload("res://plugins/external/hermes/character/messenger.glb")
const Regenerated := preload("res://plugins/external/hermes/character/hermes_tripo.glb")
const FaceShader := preload("res://plugins/external/hermes/character/expression.gdshader")
const JOINTS := [&"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR",
    &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR"]

static var _limbs: Dictionary[StringName, ArrayMesh] = {}
static var _skin: Skin
static var _enamel: ShaderMaterial

var _skeleton: Skeleton3D
var _bind_inverse: Array[Transform3D] = []
var _hermes_head: MeshInstance3D
var _hermes_eyes: Array[MeshInstance3D] = []
var _hermes_smile: MeshInstance3D
var _speech := .0
var _jaw := .0


func setup(_which := "", outfit := 0) -> void:
    super.setup("otter", outfit)


func _agent_surface_scene() -> PackedScene:
    return Regenerated


func _prepare_appearance() -> void:
    _model.scale = Vector3.ONE
    _upright_model = _model.transform
    for part: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
        if part == _part.Notebook or part == _part.Pencil: continue
        part.layers = 0
        part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

    var source: Node3D = Messenger.instantiate()
    _model.add_child(source)
    var feet := source.get_node("Feet") as MeshInstance3D
    var body := feet.get_node("Torso") as MeshInstance3D
    _hermes_head = body.get_node("Head")
    _hermes_eyes.assign([_hermes_head.get_node("EyeR"), _hermes_head.get_node("EyeL")])
    _hermes_smile = _hermes_head.get_node("Smile")
    if not _enamel:
        _enamel = ShaderMaterial.new()
        _enamel.shader = FaceShader
    for part in [_hermes_head, _hermes_smile, _hermes_eyes[0], _hermes_eyes[1]]:
        part.material_override = _enamel
    # The inset eyes and lip contours raise the importer's simplification
    # error. Keep the original detail transitions at island camera distances.
    _hermes_head.lod_bias = .95
    for eye in _hermes_eyes: eye.lod_bias = .47
    _hermes_eyes[0].set_instance_shader_parameter(&"side", -1.)
    _hermes_eyes[1].set_instance_shader_parameter(&"side", 1.)
    _speech = .0
    _jaw = .0
    _hermes_head.reparent(_part.Head)
    _hermes_head.position += Vector3(0., .018, -.060)
    body.reparent(_part.Body)

    # The bob hangs to her shoulders. Fit the crew rig lower and forward
    # inside the original sleeves so the shoulder clears the edge of it.
    for side in _rig_sides:
        side.arm_rest += Vector3(0., -.108, .093)
        side.upper.position = side.arm_rest

    _skeleton = Skeleton3D.new()
    _skeleton.name = "HermesRig"
    _model.add_child(_skeleton)
    _bind_inverse.clear()
    var model_inverse := _model.global_transform.affine_inverse()
    for joint: StringName in JOINTS:
        _skeleton.add_bone(joint)
        var rest := model_inverse * _part[joint].global_transform
        _bind_inverse.append(rest.affine_inverse())
    if not _skin:
        _skin = Skin.new()
        for joint in JOINTS.size():
            _skin.add_bind(joint, Transform3D.IDENTITY)

    _mount_limb(feet, model_inverse * feet.global_transform, -1)
    _mount_arm(body.get_node("Right"), 6, model_inverse)
    _mount_arm(body.get_node("Left"), 9, model_inverse)
    body.get_node("Slate").free()
    source.free()
    for part in [_hermes_head, _hermes_smile, _hermes_eyes[0], _hermes_eyes[1], body]:
        part.layers = 0
        part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _mount_arm(mesh: MeshInstance3D, first: int, model_inverse: Transform3D) -> void:
    var rest := model_inverse * mesh.global_transform
    # The sleeves start at the crew shoulder and use the crew elbow and
    # wrist lengths, so the same palm targets line up with held props.
    rest.origin = (model_inverse * _part[JOINTS[first]].global_transform).origin
    _mount_limb(mesh, rest, first)
    mesh.free()


func _mount_limb(source: MeshInstance3D, rest: Transform3D, first: int) -> void:
    if not _limbs.has(source.name):
        var mesh := ArrayMesh.new()
        for surface in source.mesh.get_surface_count():
            var arrays: Array = source.mesh.surface_get_arrays(surface)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var bones := PackedInt32Array()
            var weights := PackedFloat32Array()
            bones.resize(vertices.size() * 4)
            weights.resize(vertices.size() * 4)
            for i in vertices.size():
                var vertex := vertices[i]
                vertices[i] = rest * vertex
                var side := first
                var elbow := smoothstep(.125, .192, -vertex.y)
                var wrist := smoothstep(.241, .289, -vertex.y)
                if first < 0:
                    side = 0 if vertex.x < 0. else 3
                    elbow = 1. - smoothstep(.206, .293, vertex.y)
                    wrist = 1. - smoothstep(.077, .123, vertex.y)
                var index := i * 4
                bones[index] = side
                bones[index + 1] = side + 1
                bones[index + 2] = side + 2
                weights[index] = 1. - elbow
                weights[index + 1] = elbow - wrist
                weights[index + 2] = wrist
            arrays[Mesh.ARRAY_VERTEX] = vertices
            arrays[Mesh.ARRAY_BONES] = bones
            arrays[Mesh.ARRAY_WEIGHTS] = weights
            mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
            mesh.surface_set_material(surface, source.mesh.surface_get_material(surface))
        _limbs[source.name] = mesh
    var limb := MeshInstance3D.new()
    limb.name = "Hermes" + source.name
    limb.mesh = _limbs[source.name]
    limb.skin = _skin
    limb.layers = 0
    limb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    limb.skeleton = NodePath("..")
    limb.custom_aabb = AABB(Vector3(-.86, -.42, -.65), Vector3(1.72, 2.2, 1.42))
    _skeleton.add_child(limb)


func pose(speed: float, action: String, delta: float, seated := false, seat_weight := -1., knocked_out := false) -> void:
    super.pose(speed, action, delta, seated, seat_weight, knocked_out)
    if not _skeleton: return
    var model_inverse := _model.global_transform.affine_inverse()
    for i in JOINTS.size():
        var joint := model_inverse * _part[JOINTS[i]].global_transform * _bind_inverse[i]
        _skeleton.set_bone_pose_position(i, joint.origin)
        _skeleton.set_bone_pose_rotation(i, joint.basis.get_rotation_quaternion())
    _expression(delta)
    if _remote < .54: _part.Pencil.hide()
    if _field and _field.gear == "terminal" and hand_socket.scale.x < .78:
        # Keep the closed case tucked in the supporting hand while unfolding.
        hand_socket.hide()


func _expression(delta: float) -> void:
    # Follow the crew's timing and gaze. The wider face needs curved lids
    # instead of scaling the eyes down to a straight line.
    var brows := Vector4.ZERO
    for i in 2:
        var rig := _rig_sides[i]
        var gaze: Vector3 = rig.eye.position - rig.eye_rest
        var shut := clampf((1. - rig.eye.scale.y - .04 * _wave) / (.948 - .04 * _wave), .0, 1.)
        var look := Vector4(shut, clampf(gaze.x, -.007, .007),
            clampf(gaze.y - .004 * _remote, -.006, .006), _joy - _sleepy)
        _hermes_eyes[i].set_instance_shader_parameter(&"pose", look)
        brows[i] = clampf(rig.brow.position.y - rig.brow_rest.y, -.009, .016)
        brows[i + 2] = rig.brow.rotation.z
    _hermes_head.set_instance_shader_parameter(&"brow", brows)

    # Leave small gaps between phrases. The jaw trails the corners of the mouth.
    _speech = lerpf(_speech, 1. if assignment == "reply" else .0, 1. - exp(-14. * delta))
    var beat := sin(_age * 18.3 + .73 * sin(_age * 5.2))
    var syllable := _speech * smoothstep(-.67, .31, sin(4.3 * _age)) * (.53 + .35 * beat)
    var smile := clampf(_joy + _wave + .23 * _speech, .0, 1.)
    var purse := clampf(_thinking + .57 * _sleepy + .4 * syllable, .0, 1.)
    _jaw = lerpf(_jaw, maxf(syllable, maxf(.94 * _joy, .52 * _wave)), 1. - exp(-21. * delta))
    var mouth := Vector4(_jaw, smile, purse, .87 * _thinking + .24 * _wave)
    _hermes_head.set_instance_shader_parameter(&"pose", mouth)
    _hermes_smile.set_instance_shader_parameter(&"pose", mouth)
    if _agent_surface: _agent_surface.expression(_resident_lids, smile, _jaw)
    _hermes_head.rotation.x = .12 * absf(_eyes.x - _glance.x)


func _arm(i: int, breath: float) -> void:
    super._arm(i, breath)
    var wave := _wave if i == 1 else .0
    var lift := smoothstep(.10, .74, _joy + wave)
    var touch := smoothstep(.58, .98, _thinking) if i == 1 else .0
    if (lift == .0 and touch == .0) or (_field and _field.gear): return
    var arm := _rig_sides[i]
    if touch > .0:
        # Rest the thumb on the round chin as the head turns.
        var thumb := arm.upper.transform * arm.lower.transform * arm.hand.transform * Vector3(-.041, .011, .05)
        var chin: Vector3 = _part.Head.transform * Vector3(.113, -.101, .114)
        arm.upper.position += (chin - thumb) * touch
    if lift > .0:
        # Round the shoulders forward to clear the bob on waves and cheers.
        var inward := -1. if i == 1 else 1.
        var swing := inward * (1.40 - .39 * wave) * lift
        var shoulder := Vector3(.034 * inward, -.018, .051) * lift
        if _agent_surface:
            # The textured hair clears the elbow with a smaller shoulder turn.
            swing *= 1. - .73 * wave
            shoulder = shoulder.lerp(Vector3(-.022 * inward, .009, .026) * lift, wave)
        arm.upper.position += shoulder
        arm.upper.basis = Basis(Vector3.UP, swing) * arm.upper.basis
    _palms[i] = _part.Body.transform * arm.upper.transform * arm.lower.transform * arm.hand.transform * Vector3(.0, -.042, .006)


func _field_palm(i: int) -> Vector3:
    var target := super._field_palm(i)
    if _field.gear == "terminal" and i == 1:
        # Fit the typing knuckles above the keys while the other hand supports the case.
        return target + _field._mount.basis * Vector3(0., .054, .053)
    if not _field.gear:
        # The attention props still follow the solved palm around the wider hair.
        target.z += .18 * smoothstep(.27, .53, target.y)
    return target


func _arm_spread(upper: Node3D) -> float:
    if _field and _field.gear == "terminal" and upper == _rig_sides[1].upper:
        return 1.79
    return super._arm_spread(upper)


func head_center() -> Vector3:
    return _hermes_head.to_global(Vector3(0., .035, 0.))


func head_radius() -> float:
    return .52


func pick_height() -> float:
    return 1.53


func pick_bounds() -> AABB:
    if _knockout > .0: return super.pick_bounds()
    return AABB(global_position + attention_offset + Vector3(-.52, 0., -.43), Vector3(1.04, pick_height(), .86))
