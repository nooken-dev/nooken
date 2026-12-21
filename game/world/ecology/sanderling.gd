extends Node3D
## One smooth, articulated silhouette and a contact shadow. The parent also
## uses this rig for the bird that lands next to a seated player.

const SKIN := preload("res://world/ecology/sanderling.gdshader")
const CONTACT := preload("res://world/scenery/contact.gdshader")
const FEATHERS := [
    ["c48857", "58414a", "efa956"], ["6d858d", "33425b", "dfa065"],
    ["b97751", "5e4040", "ec8b56"], ["477790", "2e3551", "ffae4e"]
]
enum { REST, STEP, FLY }

var body := MeshInstance3D.new()
var shadow := MeshInstance3D.new()
var brush := ShaderMaterial.new()
var state := REST
var route := PackedVector2Array()
var stop := 0
var progress := 0.
var _habitat
var _land
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _turn := 0.
var _yaw := 0.
var _pace := .0
var _time := .0
var _span := .0
var _seconds := .0
var _retry := .0
var _seed := .0
var _rand := RandomNumberGenerator.new()
var _normal := Basis.IDENTITY
var _scale := 1.
var _previous_stop := -1
var _hop_height := .0
var _stride_phase := .0
var _gesture_time := .0
var _probes := 0
var _gaze := 0.
var _gaze_goal := 0.
var _blink_time := .0
var _perched := false


func setup(habitat, shape: Mesh, style: int, size: float, seed_value: int) -> void:
    _habitat = habitat
    _land = habitat.land
    _scale = size
    _seed = 1.32073*style
    _rand.seed = seed_value
    _time = _seed
    name = "Sandpiper%s" % style
    brush.shader = SKIN
    brush.set_shader_parameter("mantle",Color(FEATHERS[style][0]))
    brush.set_shader_parameter("primaries",Color(FEATHERS[style][1]))
    brush.set_shader_parameter("bib",Color(FEATHERS[style][2]))
    body.mesh = shape
    body.material_override = brush
    body.extra_cull_margin = .418
    body.scale = Vector3.ONE*size
    body.set_instance_shader_parameter("phase",_seed)
    add_child(body)
    var shade := ShaderMaterial.new()
    shade.shader = CONTACT
    var plane := PlaneMesh.new()
    plane.material = shade
    shadow.mesh = plane
    shadow.name = "Contact"
    shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(shadow)


func begin(points: PackedVector2Array) -> void:
    route = points
    state = REST
    stop = _rand.randi_range(0,route.size()-1)
    progress = .0
    position = _ground(route[stop])
    _seat()
    _turn = _rand.randf_range(-1.42,1.42)
    _yaw = _turn
    body.rotation.y = _yaw
    _seconds = _rand.randf_range(3.2,7.7)


func _ground(p: Vector2) -> Vector3:
    return Vector3(p.x,_land.ground_height(p),p.y)


func _seat() -> void:
    var p := Vector2(position.x,position.z)
    var dx: float = _land.ground_height(p-Vector2(.08,0))-_land.ground_height(p+Vector2(.08,0))
    var dz: float = _land.ground_height(p-Vector2(0,.08))-_land.ground_height(p+Vector2(0,.08))
    _normal = Basis(Quaternion(Vector3.UP,Vector3(dx,.16,dz).normalized()))


func _choose_stop(at: Vector2, hero: Vector2, short: bool, startled: bool) -> int:
    var choice := -1
    var best := -INF
    var closest := .31 if short else (1.9 if startled else 1.2)
    var furthest := 1.32 if short else (9.2 if startled else 6.9)
    for i in route.size():
        if i == stop:
            continue
        var target := route[i]
        var distance := at.distance_squared_to(target)
        var safe := hero.distance_squared_to(target)
        if distance<closest*closest or distance>furthest*furthest or safe<3.69:
            continue
        var score := _rand.randf()-(.47 if i == _previous_stop else 0.)
        if startled:
            score += minf(1.,safe*.049)-.012*distance
        if score>best:
            if not short or _habitat.shore_step(at,target):
                best = score
                choice = i
    return choice


func _move(hero: Vector2, startled: bool) -> void:
    var at := Vector2(position.x,position.z)
    var short := not startled and _rand.randf()<.76
    var choice := _choose_stop(at,hero,true,false) if short else -1
    if choice<0:
        short = false
        choice = _choose_stop(at,hero,false,startled)
    if choice<0:
        _retry = .49
        return
    _start = position
    _previous_stop = stop
    stop = choice
    _end = _ground(route[stop])
    var shift := _end-_start
    _turn = atan2(shift.x,shift.z)
    _span = shift.length()
    state = STEP if short else FLY
    _pace = _rand.randf_range(.71,1.17)/_span if short else 1./(_rand.randf_range(.56,.73)+.135*_span)
    _hop_height = _rand.randf_range(.53,.93)+.16*_span
    progress = .0


func forage(dt: float, hero: Vector2) -> void:
    _seconds -= dt
    _retry -= dt
    var at := Vector2(position.x,position.z)
    var close := hero.distance_squared_to(at)<2.948
    if _retry<=.0:
        if (state == REST and _seconds<=.0) or (close and state != FLY):
            _move(hero,close)
        elif state == FLY and progress>.57 and hero.distance_squared_to(route[stop])<2.27:
            _move(hero,true)
    var lift := .0
    var stride := .0
    if state != REST:
        var before := position
        progress = minf(1.,progress+dt*_pace)
        var t := progress
        var ease := t*t*(3.-2.*t)
        position = _start.lerp(_end, .41*t+.59*ease)
        if state == STEP:
            position = _ground(Vector2(position.x,position.z))
            _seat()
            _stride_phase = fposmod(_stride_phase+before.distance_to(position)*24.,TAU)
            stride = sin(_stride_phase)*smoothstep(0.,.13,minf(t,1.-t))
        else:
            lift = sin(t*PI)*_hop_height
            position.y += lift
        if t>=1.:
            position = _end
            _seat()
            _turn += _rand.randf_range(-1.34,1.34)
            _seconds = _rand.randf_range(1.03,4.6) if state == STEP else _rand.randf_range(3.25,7.6)
            state = REST
    _animate(dt,lift,stride,_turn,state == REST)


# Approach and retreat follow the same validated arc.
func visit(dt: float, point: Vector3, lift: float, facing: float, resting: bool) -> void:
    position = point
    if lift>8.:
        _yaw = facing
    if resting and not _perched:
        _seat()
    _perched = resting
    _animate(dt,lift,.0,facing,resting)


func _animate(dt: float, lift: float, stride: float, target_yaw: float, resting: bool) -> void:
    _time += dt
    var airborne := smoothstep(.0,.214,lift)
    var fold := 1.-airborne
    var feeding := 0.
    if resting:
        _gesture_time -= dt
        if _gesture_time<=0.:
            _probes = _rand.randi_range(0,3)
            _gesture_time = .29*_probes+_rand.randf_range(.43,1.84)
            _gaze_goal = _rand.randf_range(-.68,.68)
        var probe := _gesture_time-.29*floorf(_gesture_time/.29)
        if _gesture_time<.29*_probes:
            feeding = 1.-smoothstep(.019,.115,absf(probe-.146))
    _blink_time -= dt
    if _blink_time<-.09:
        _blink_time = _rand.randf_range(1.6,5.1)
    var blink := 1.-smoothstep(.012,.081,absf(_blink_time))
    _gaze = lerpf(_gaze,_gaze_goal,minf(1.,dt*5.))
    var wing := .78*sin(34.7*_time+sin(5.8*_time)*.49)+.121
    body.set_instance_shader_parameter("pose",Vector4(feeding,airborne,stride,blink))
    body.set_instance_shader_parameter("intent",Vector4(_gaze*fold,wing,0.,_gaze*.16*fold))
    var turn_speed := 13.7 if airborne>.03 else 5.23
    _yaw = lerp_angle(_yaw,target_yaw,1.-exp(-dt*turn_speed))
    var slope := _normal.slerp(Basis.IDENTITY,airborne)
    body.basis = (slope*Basis(Vector3.UP,_yaw)).scaled(Vector3.ONE*_scale)
    body.position.y = absf(stride)*.015+airborne*.022*sin(_time*34.718-1.)
    shadow.visible = lift<.194
    if shadow.visible:
        var size := _scale*(1.-smoothstep(.015,.194,lift))
        shadow.transform = Transform3D(_normal.scaled_local(Vector3(.181*size,1.,.166*size)),
                Vector3(.0,.007-lift,.0))
