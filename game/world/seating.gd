extends RefCounted
## Seat surfaces beneath the hips, in furniture space. The front is +Z.
const SURFACES := {
    "sleigh_sofa": [Vector3(-.398, .523, .235), Vector3(.398, .523, .235)],
    "holly_chair": [Vector3(0., .523, .235)],
    "sofa": [Vector3(-.43, .468, .31), Vector3(.43, .468, .31)],
    "bed": [Vector3(-.43, .56, 1.01), Vector3(.43, .56, 1.01)],
    "chair": [Vector3(0., .509, .25)],
    "garden_bench": [Vector3(-.43, .501, -.01), Vector3(.43, .501, -.01)],
    "desk_chair": [Vector3(0., .503, .02)],
    "office_chair": [Vector3(0., .49, .02)],
}

var moving := false
var weight := 0.
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _start_yaw := 0.
var _end_yaw := 0.
var _start_weight := 0.
var _end_weight := 0.
var _turn_time := 0.
var _travel_time := 0.
var _elapsed := 0.


static func click_hit(model: Node3D, eye: Vector3, ray: Vector3) -> Vector3:
    var pieces := model.find_children("*", "MeshInstance3D", true, false)
    if model is MeshInstance3D: pieces.append(model)
    var closest := INF
    var result := Vector3.INF
    for piece: MeshInstance3D in pieces:
        if not piece.is_visible_in_tree() or piece.mesh == null or piece.mesh is PlaneMesh: continue
        var triangles := piece.mesh.generate_triangle_mesh()
        if not triangles: continue
        var inverse := piece.global_transform.affine_inverse()
        var hit := triangles.intersect_ray(inverse * eye, inverse.basis * ray)
        if hit.is_empty(): continue
        var at := piece.to_global(hit.position)
        var distance := eye.distance_squared_to(at)
        if distance < closest:
            closest = distance
            result = model.to_local(at)
    return result


func begin(actor: Node3D, at: Vector3, facing: float, seated: bool, animate: bool) -> void:
    _start = actor.position
    _end = at
    _start_yaw = actor.rotation.y
    _end_yaw = facing
    _start_weight = weight
    _end_weight = float(seated)
    _elapsed = 0.
    var turn := absf(angle_difference(_start_yaw, _end_yaw))
    _turn_time = .14 + .26 * turn / PI if seated else 0.
    _travel_time = clampf(.35 + _start.distance_to(_end) * .42, .43, .74)
    moving = animate
    if not moving:
        _finish(actor)


func advance(actor: Node3D, dt: float) -> float:
    _elapsed += dt
    var turn := smoothstep(0., _turn_time, _elapsed) if _turn_time > 0. else 1.
    var phase := clampf((_elapsed - _turn_time) / _travel_time, 0., 1.)
    if phase >= 1.:
        _finish(actor)
        return 0.
    var shift := smoothstep(0., 1., phase)
    actor.rotation.y = lerp_angle(_start_yaw, _end_yaw, turn)
    actor.position = _start.lerp(_end, shift)
    weight = lerpf(_start_weight, _end_weight, smoothstep(0., .9, phase))
    # Bend the knees after the turn, then lift over the front edge.
    var dip := smoothstep(.61, 1., turn) * (1. - smoothstep(.0, .28, phase))
    actor.position.y -= .033 * dip * _end_weight
    actor.position.y += .096 * sin(PI * shift) * maxf(_start_weight, _end_weight)
    return .46 * sin(PI * turn) * absf(angle_difference(_start_yaw, _end_yaw)) / PI


func _finish(actor: Node3D) -> void:
    actor.position = _end
    actor.rotation.y = _end_yaw
    weight = _end_weight
    moving = false
