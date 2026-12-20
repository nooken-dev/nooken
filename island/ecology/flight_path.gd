extends RefCounted
## Bounded flight legs with continuous heading. Decisions happen at the ends
## of legs. Only the cubic and its tangent are evaluated each frame.

var point := Vector3.ZERO
var velocity := Vector3.ZERO
var _start := Vector3.ZERO
var _first := Vector3.ZERO
var _second := Vector3.ZERO
var _target := Vector3.ZERO
var _elapsed := 0.
var _duration := 0.


func reset(at: Vector3) -> void:
    point = at
    velocity = Vector3.ZERO
    _elapsed = _duration


func finished() -> bool:
    return _elapsed >= _duration


func aim(target: Vector3, seconds: float, bend: Vector3, settle := false) -> void:
    var reach := target-point
    var carry := (velocity*seconds/3.).limit_length(reach.length()*.45)
    _start = point
    _first = point+(reach*.24+bend if carry.is_zero_approx() else carry)
    _second = target if settle else target-reach*.27+bend
    _target = target
    _elapsed = 0.
    _duration = seconds


func advance(dt: float) -> void:
    if finished():
        return
    _elapsed = minf(_elapsed+dt,_duration)
    var t := _elapsed/_duration
    var a := _start.lerp(_first,t)
    var b := _first.lerp(_second,t)
    var c := _second.lerp(_target,t)
    var left := a.lerp(b,t)
    var right := b.lerp(c,t)
    point = left.lerp(right,t)
    velocity = (right-left)*(3./_duration)


func orient(body: Node3D, dt: float, responsiveness: float) -> void:
    var pose := body.rotation
    var blend := 1.-exp(-dt*responsiveness)
    if velocity.length_squared()>.0025:
        var yaw := atan2(velocity.x,velocity.z)
        var pitch := -atan2(velocity.y,Vector2(velocity.x,velocity.z).length())
        var bank := clampf(angle_difference(pose.y,yaw)*-.68,-.46,.46)
        pose = Vector3(lerpf(pose.x,clampf(pitch,-.65,.65),blend),
            lerp_angle(pose.y,yaw,blend),lerpf(pose.z,bank,blend))
    else:
        pose.x = lerpf(pose.x,0.,blend)
        pose.z = lerpf(pose.z,0.,blend)
    body.rotation = pose
