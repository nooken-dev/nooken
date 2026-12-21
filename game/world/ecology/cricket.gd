extends RefCounted
## Each cricket remembers its last safe landings so it can retrace a chase
## around obstacles once the player has moved on.

var point: Vector2
var yaw: float
var pitch := 0.
var lift := 0.
var peak := 0.
var _home: Vector3
var _coat: float
var _cycle := 0
var _start: Vector2
var _goal: Vector2
var _heading: float
var _progress := 1.
var _duration: float
var _wait: float
var _trail := PackedVector2Array()
var _last_alarm := Vector2.INF


func _init(home: Vector3, variation: float) -> void:
    _home = home
    _coat = variation
    point = _perch(0)
    yaw = TAU*variation
    _wait = .6+3.4*variation


func _perch(cycle: int) -> Vector2:
    var angle := cycle*(2.2+.7*_coat)+TAU*_coat
    var reach := .35+.15*sin(2.49*cycle+_coat)
    return Vector2(_home.x,_home.z)+Vector2.from_angle(angle)*reach


func advance(dt: float, hero: Vector2, radius: float, habitat) -> void:
    if dt<=0.: return
    if _progress>=1.:
        _wait -= dt
        if point.distance_squared_to(hero)<radius*radius:
            # A walker can chase a cricket into another leap, but standing
            # still beside a fence shouldn't make it bounce in place.
            if hero.distance_squared_to(_last_alarm)<.09: return
            _last_alarm = hero
            var escape := _escape(hero,habitat)
            if escape!=point:
                _remember(escape,habitat)
            _launch(escape,.33+.05*_coat,.56+.12*_coat)
            _wait = 1.7+.9*_coat
        else:
            _last_alarm = Vector2.INF
            if _wait>0.: return
            if not _hop(hero,radius): return
    _progress = minf(1.,_progress+dt/_duration)
    point = _start.lerp(_goal,_progress)
    lift = 4.*_progress*(1.-_progress)
    yaw = rotate_toward(yaw,_heading,dt*40.)
    pitch = (_progress-.5)*lift*peak*2.7


func _hop(hero: Vector2, radius: float) -> bool:
    var returning := not _trail.is_empty()
    var next := _trail[-1] if returning else _perch(_cycle+1)
    var closest := Geometry2D.get_closest_point_to_segment(hero,point,next)
    if hero.distance_squared_to(closest)<radius*radius:
        _wait = .35
        return false
    if returning:
        _trail.resize(_trail.size()-1)
    else:
        _cycle += 1
    _launch(next,.46+.1*_coat,.23+.14*_coat)
    _wait = 1.2 if returning else 3.2+2.4*_coat
    return true


func _remember(escape: Vector2, habitat) -> void:
    # Cut loops out of the return route if the player circles the patch.
    for i in _trail.size():
        if escape.distance_squared_to(_trail[i])<4. and habitat.cricket_lane(_home,escape,_trail[i]):
            _trail.resize(i+1)
            return
    _trail.append(point)


func _launch(to: Vector2, seconds: float, height: float) -> void:
    _start = point
    _goal = to
    _duration = seconds
    _progress = 0.
    peak = height
    _heading = atan2(to.x-point.x,to.y-point.y) if to!=point else yaw


func _escape(hero: Vector2, habitat) -> Vector2:
    var away := (point-hero).angle() if point!=hero else TAU*_coat
    var side := 1. if _coat>.5 else -1.
    var center := Vector2(_home.x,_home.z)
    for distance: float in [1.74+.32*_coat,1.06,.57]:
        for turn: float in [.16,-.38,.74,-.91,1.29,-1.38]:
            var target := point+Vector2.from_angle(away+turn*side)*distance
            if target.distance_squared_to(center)<=16. and habitat.cricket_lane(_home,point,target):
                return target
    return point
