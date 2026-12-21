extends MeshInstance3D
## Short flights between feeding pauses, with a climb away from foot traffic.

const Flight := preload("res://world/ecology/flight_path.gd")

var _flight := Flight.new()
var _rng := RandomNumberGenerator.new()
var _bloom := Vector3.INF
var _hold := 0.
var _legs := 0
var _alarmed := false
var _fold := 1.


func seed_motion(value: int) -> void:
    _rng.seed = value


func flutter(bloom: Vector3, watcher: Vector2, dt: float) -> void:
    if bloom != _bloom:
        _bloom = bloom
        _flight.reset(_flower())
        _hold = _rng.randf_range(.35,2.7)
        _legs = _rng.randi_range(1,3)
        _alarmed = false
        _fold = 1.
        rotation = Vector3(0.,_rng.randf_range(-PI,PI),0.)
        position = _flight.point
        set_instance_shader_parameter("rest",_fold)
    if dt<=0.:
        return
    var away := Vector2(bloom.x,bloom.z)-watcher
    var near := away.length_squared()<2.46
    if near and not _alarmed:
        _hold = 0.
        _legs = 0
        _escape(away)
    elif _flight.finished():
        if near:
            _escape(away)
        elif _hold>0.:
            _hold = maxf(0.,_hold-dt)
        elif _legs>0:
            _legs -= 1
            var step := Vector2.from_angle(_rng.randf_range(-PI,PI))*_rng.randf_range(.23,.68)
            var target := bloom+Vector3(step.x,_rng.randf_range(.21,.63),step.y)
            _flight.aim(target,_rng.randf_range(.44,1.03),Vector3(step.y,.43,-step.x)*.46)
        else:
            _flight.aim(_flower(),_rng.randf_range(.68,1.28),Vector3(0.,.18,0.),true)
            _hold = _rng.randf_range(1.4,4.8)
            _legs = _rng.randi_range(1,3)
    _alarmed = near
    if not _flight.finished():
        _flight.advance(dt)
        position = _flight.point
        _flight.orient(self,dt,11.)
    elif _fold<1.:
        _flight.orient(self,dt,11.)
    var fold := move_toward(_fold,1. if _flight.finished() and _hold>0. else 0.,dt*5.)
    if fold != _fold:
        _fold = fold
        set_instance_shader_parameter("rest",_fold)


func _escape(away: Vector2) -> void:
    var angle := away.angle()+_rng.randf_range(-.65,.65)
    var step := Vector2.from_angle(angle)*_rng.randf_range(.45,.99)
    var height := maxf(2.13,_bloom.y+1.18)+_rng.randf_range(.0,.28)
    var target := Vector3(_bloom.x+step.x,height,_bloom.z+step.y)
    _flight.aim(target,_rng.randf_range(.36,.58),Vector3(step.y,.21,-step.x)*.46)


func _flower() -> Vector3:
    var reach := Vector2.from_angle(_rng.randf_range(-PI,PI))*_rng.randf_range(.019,.113)
    return _bloom+Vector3(reach.x,0.,reach.y)
