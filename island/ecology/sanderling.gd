extends Node3D
## One smooth, articulated silhouette and a contact shadow. The parent also
## uses this rig for the bird that lands next to a seated player.

const SKIN := preload("res://ecology/sanderling.gdshader")
const CONTACT := preload("res://scenery/contact.gdshader")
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
var _land
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _turn := 0.
var _yaw := 0.
var _pace := .0
var _time := .0
var _span := .0
var _seconds := .0
var _seed := .0
var _rand := RandomNumberGenerator.new()
var _normal := Basis.IDENTITY
var _scale := 1.


func setup(land, shape: Mesh, style: int, size: float) -> void:
    _land = land
    _scale = size
    _seed = 1.32073*style
    _rand.seed = 160331+style*63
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
    stop = 0
    progress = .0
    position = _ground(route[0])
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


func _move(hero: Vector2, startled: bool) -> void:
    var at := Vector2(position.x,position.z)
    var choice := -1
    var best := -INF
    for jump in range(1,route.size()):
        var idx := (stop+jump)%route.size()
        var next := route[idx]
        var safe := hero.distance_to(next)
        var dist := next.distance_to(at)
        if safe<1.92 or (startled and dist<1.71):
            continue
        var score := minf(4.,safe)-.29*dist if startled else -float(jump)
        if score>best:
            best = score
            choice = idx
    if choice<0:
        _seconds = .43
        return
    _start = position
    stop = choice
    _end = _ground(route[stop])
    var shift := _end-_start
    _turn = atan2(shift.x,shift.z)
    _span = shift.length()
    state = FLY if startled or _span>1.08 else STEP
    _pace = (1./(.49+.18*_span)) if state == FLY else (.68/maxf(.16,_span))
    progress = .0


func forage(dt: float, hero: Vector2) -> void:
    _seconds -= dt
    var at := Vector2(position.x,position.z)
    var close := hero.distance_squared_to(at)<2.948
    if (state == REST and _seconds<=.0) or (close and state != FLY):
        _move(hero,close)
    elif state == FLY and progress>.57 and hero.distance_squared_to(route[stop])<2.27:
        _move(hero,true)
    var lift := .0
    var stride := .0
    if state != REST:
        progress = minf(1.,progress+dt*_pace)
        var t := progress
        var ease := t*t*(3.-2.*t)
        position = _start.lerp(_end, .41*t+.59*ease)
        if state == STEP:
            position = _ground(Vector2(position.x,position.z))
            _seat()
            stride = sin(t*TAU*4.2)
        else:
            lift = sin(t*PI)*(.811+.173*_span)
            position.y += lift
        if t>=1.:
            position = _end
            _seat()
            _turn += _rand.randf_range(-1.987,1.991)
            _seconds = _rand.randf_range(2.9,9.61)
            state = REST
    _animate(dt,lift,stride,_turn,state == REST)


# Approach and retreat follow the same validated arc.
func visit(dt: float, point: Vector3, lift: float, facing: float, resting: bool) -> void:
    position = point
    if lift>8.:
        _yaw = facing
    if resting:
        _seat()
    _animate(dt,lift,.0,facing,resting)


func _animate(dt: float, lift: float, stride: float, target_yaw: float, resting: bool) -> void:
    _time += dt
    var airborne := smoothstep(.0,.214,lift)
    var fold := 1.-airborne
    # A pair of quick probes with a longer pause to watch the beach.
    var mark := fposmod(_time,3.116+.049*_seed)
    var tap := maxf(1.-smoothstep(.037,.19,absf(mark-.972)),1.-smoothstep(.021,.16,absf(mark-1.357)))
    var feeding := tap if resting else .0
    var blink := 1.-smoothstep(.013,.089,absf(fposmod(_time,2.728+.151*_seed)-2.08))
    var glance := .37*sin(2.*_time+.421*sin(4.347*_time))+.095*sin(8.2*_time)
    var tilt := .113*sin(_time*2.471)*smoothstep(-.33,.81,sin(_time*1.36))
    var call := smoothstep(.43,.912,sin(21.*_time))*(1.-smoothstep(.184,.377,absf(mark-2.34)))
    var wing := .835*sin(34.718*_time)+.121
    body.set_instance_shader_parameter("pose",Vector4(feeding,airborne,stride,blink))
    body.set_instance_shader_parameter("intent",Vector4(glance*fold,wing,call*fold,tilt*fold))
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
