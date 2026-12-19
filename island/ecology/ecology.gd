extends Node3D
## Near-shore wildlife. Nothing here consumes input, participates in collisions,
## owns save records or moves the player. All positions live in island metres.

const Config := preload("res://config/game_config.gd")
const Habitat := preload("res://ecology/habitat.gd")
const Piper := preload("res://ecology/sanderling.gd")
const BRIMSTONE := preload("res://ecology/fritillary.gdshader")
const SHOAL := preload("res://ecology/shoal.gdshader")
const WING_COLORS := [
    ["ff941f","ffd12f"], ["41e6f3","339eff"], ["ff855f","ffc556"],
    ["e8d5ff","b376ef"], ["fff698","fbba24"], ["ff90b8","ff6f6c"]
]
# Moorings, rocks, the pier and the lighthouse headland leave these channels
# clear. The path follows the tangent of the actual coastline at each angle.
const CHANNELS := [.606,1.169,1.359,1.803,3.273,4.225,4.566,5.101,5.866,6.205]
const COUNTS := [2,3,4,6]
enum { AWAY, LANDING, VISITING, LEAVING }

var habitat := Habitat.new()
var birds: Array[Piper] = []
var butterflies: Array[MeshInstance3D] = []
var guest := Piper.new()
var visit_state := AWAY
var shoal := MultiMeshInstance3D.new()
var _stage
var _time := .0
var _night := .0
var _weather := ""
var _butterfly_speed := 1.
var _butterfly_time := .0
var _show_butterflies := true
var _show_shorebirds := true
var _show_visits := true
var _place := ""
var _quality := -1
var _sea := ShaderMaterial.new()
var _wings := ShaderMaterial.new()
var _startle := PackedFloat32Array()
var _quiet := .0
var _cooldown := .0
var _rest_spot := Vector2.INF
var _chair := ""
var _landing := Vector3.ZERO
var _bearing := Vector2.ZERO
var _leg := .0
var _visits := 0
var _last_hero := Vector2.INF


func setup(world: Node3D) -> void:
    if _stage:
        return
    _stage = world
    name = "Wildlife"
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    habitat.setup(world)
    var plumage := _mesh("sanderling")
    for i in habitat.waypoints.size():
        var bird := Piper.new()
        add_child(bird)
        bird.setup(_stage.bay,plumage,i,.953+.047*i)
        bird.begin(habitat.waypoints[i])
        birds.append(bird)
    add_child(guest)
    guest.setup(_stage.bay,plumage,3,1.076)
    guest.name = "Visitor"
    guest.hide()
    _wings.shader = BRIMSTONE
    var wing_shape := _mesh("fritillary")
    for i in WING_COLORS.size():
        var insect := MeshInstance3D.new()
        insect.mesh = wing_shape
        insect.material_override = _wings
        insect.name = "Butterfly%s" % i
        insect.extra_cull_margin = .129
        insect.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        insect.scale = Vector3.ONE*(1.19+.21*sin(4.36*i))
        insect.set_instance_shader_parameter("phase",1.476*i)
        insect.set_instance_shader_parameter("fore",Color(WING_COLORS[i][0]))
        insect.set_instance_shader_parameter("hind",Color(WING_COLORS[i][1]))
        add_child(insect)
        butterflies.append(insect)
        _startle.append(0.)
    _fish()
    _configure_ocean()
    _configure_wildlife()
    Config.watch(self,["world.wildlife"],_configure_wildlife)
    Config.watch(self,["world.ocean"],_configure_ocean)
    _stage.regenerated.connect(_layout)
    relight(_stage.night)
    _layout()


func _configure_ocean() -> void:
    _sea.set_shader_parameter("wave_speed",Config.number("world.ocean","wave_speed",1.,0.,4.))
    _sea.set_shader_parameter("wave_height",Config.number("world.ocean","wave_height",1.,0.,2.))


func _configure_wildlife() -> void:
    _show_butterflies = Config.flag("world.wildlife","butterflies",true)
    _show_shorebirds = Config.flag("world.wildlife","shorebirds",true)
    _show_visits = Config.flag("world.wildlife","sanderling_visits",true)
    _butterfly_speed = Config.number("world.wildlife","butterfly_speed",1.,0.,4.)
    _wings.set_shader_parameter("motion_speed",_butterfly_speed)
    shoal.visible = Config.flag("world.wildlife","fish",true)
    _sea.set_shader_parameter("fish_speed",Config.number("world.wildlife","fish_speed",1.,0.,4.))


func _mesh(kind: String) -> Mesh:
    var root: Node = load("res://ecology/%s.glb" % kind).instantiate()
    var instance := root as MeshInstance3D
    if not instance:
        instance = root.find_children("*","MeshInstance3D",true,false).front()
    var shape := instance.mesh
    root.free()
    return shape


func _fish() -> void:
    var schools := MultiMesh.new()
    var plate := PlaneMesh.new()
    plate.size = Vector2.ONE
    _sea.shader = SHOAL
    plate.material = _sea
    schools.mesh = plate
    schools.transform_format = MultiMesh.TRANSFORM_3D
    schools.use_custom_data = true
    schools.instance_count = 4*CHANNELS.size()
    schools.custom_aabb = AABB(Vector3(-34.,-1.,-31.),Vector3(68.,.41,62.))
    var rng := RandomNumberGenerator.new()
    rng.seed = 146951
    var terrain = _stage.bay
    for i in CHANNELS.size():
        var a: float = CHANNELS[i]
        var edge: Vector2 = terrain._coast(a)
        var center: Vector2 = edge+edge.normalized()*(terrain._beach_width(a)+2.77)
        var tangent: Vector2 = (terrain._coast(a+.014)-terrain._coast(a-.014)).normalized()
        var outward := tangent.orthogonal()
        if outward.dot(center)<0.:
            outward *= -1.
        var x := Vector3(tangent.x,.0,tangent.y)
        var z := Vector3(outward.x,.0,outward.y)
        var frame := Transform3D(Basis(x,Vector3.UP,z),Vector3(center.x,terrain.TIDE,center.y))
        var seed_angle := rng.randf()
        for j in 4:
            var k := i+j*CHANNELS.size()
            schools.set_instance_transform(k,frame)
            schools.set_instance_custom_data(k,Color(seed_angle,rng.randf(),j/3.,rng.randf()))
    shoal.name = "Silversides"
    shoal.multimesh = schools
    shoal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    shoal.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    add_child(shoal)


func _layout() -> void:
    if _place != _stage.db.area:
        _place = _stage.db.area
        _reset_visit()
        _cooldown = .0
        _startle.fill(0.)
        _last_hero = Vector2.INF
    var outside: bool = _stage.db.outdoors(_place)
    set_process(outside)
    visible = outside
    if not outside:
        return
    habitat.rebuild()
    if visit_state != AWAY and not habitat.flight_clear(_landing,_bearing):
        _reset_visit()
    _process(0.)


func relight(amount: float) -> void:
    _night = clampf(amount,.0,1.)
    if not _stage:
        return
    _sea.set_shader_parameter("dusk",_night)
    _wings.set_shader_parameter("dusk",_night)
    guest.brush.set_shader_parameter("dusk",_night)
    for bird in birds:
        bird.brush.set_shader_parameter("dusk",_night)


func _process(delta: float) -> void:
    var showing: bool = not _stage.editing and not get_viewport().disable_3d and Config.preferred(_stage.db.settings,"preferences.world","wildlife",true)
    if visible != showing:
        visible = showing
        if not showing:
            _reset_visit()
    if not showing:
        return
    var dt := minf(.066,delta)
    _time += dt
    _butterfly_time += dt*_butterfly_speed
    var hero := Vector2(_stage.player.position.x,_stage.player.position.z)
    if _last_hero != hero:
        _last_hero = hero
        _sea.set_shader_parameter("walker",hero)
    if _quality != _stage.light.quality:
        _quality = clampi(_stage.light.quality,0,3)
        shoal.multimesh.visible_instance_count = CHANNELS.size()*[2,3,3,4][_quality]
    if _weather != _stage.weather.mode:
        _weather = _stage.weather.mode
        _sea.set_shader_parameter("weather",.0 if _weather == "Clear" else 1.)
    for i in birds.size():
        var bird := birds[i]
        bird.visible = _show_shorebirds and _night<.803 and _weather != "Rain" and i<2+int(_quality>=2)
        if not bird.visible: continue
        var watcher := _nearest_bird_watcher(bird,hero)
        if bird.state != Piper.REST or watcher.distance_squared_to(Vector2(bird.position.x,bird.position.z))<400.:
            bird.forage(dt,watcher)
    var calm := _weather == "Clear" and _night<.632
    for i in butterflies.size():
        var available: bool = _show_butterflies and calm and i<habitat.blooms.size() and i<COUNTS[_quality]
        butterflies[i].visible = available
        if available:
            _flutter(i,hero,dt)
    if calm and _show_shorebirds and _show_visits:
        _visit(dt,hero)
    elif visit_state != AWAY or _quiet>.0:
        _reset_visit()


func _nearest_bird_watcher(bird: Piper, hero: Vector2) -> Vector2:
    var at := Vector2(bird.position.x,bird.position.z)
    var nearest := hero
    var best := minf(9.,hero.distance_squared_to(at))
    for visitor: Dictionary in _stage.visitors.values():
        if not visitor.actor.visible or not visitor.has("work") or visitor.work.outing.wildlife!=bird: continue
        var actor: Vector3 = visitor.actor.position
        var point := Vector2(actor.x,actor.z)
        var distance := point.distance_squared_to(at)
        if distance<best:
            best = distance
            nearest = point
    return nearest

func _flutter(index: int, hero: Vector2, dt: float) -> void:
    var bud := habitat.blooms[index]
    var at := Vector2(bud.x,bud.z)
    var insect := butterflies[index]
    var near := hero.distance_squared_to(at)<2.464 or habitat.near_walker(at,1.266)
    _startle[index] = move_toward(_startle[index],1. if near else .0,dt*(6.98 if near else .711))
    var escape := _startle[index]
    var phase := _butterfly_time*(1.362+.092*index)+1.22*index
    var rest := smoothstep(.437,.884,sin(phase*.533+.203*index))*(1.-escape)
    var radius := .343-.301*rest
    var h := (.262+.139*sin(phase*2.06)+.039*sin(phase*5.25))*(1.-rest)
    var rise := lerpf(h,2.016-bud.y+.112*sin(phase*3.617),escape)
    var angle := atan2(cos(phase),1.49*cos(phase*2.))
    insect.position = bud+Vector3(radius*sin(phase),rise,.744*radius*sin(phase*2.))
    insect.rotation = Vector3(-.29*cos(2.*phase)*(1.-rest),angle,.217*sin(phase))
    insect.set_instance_shader_parameter("rest",rest)


func _reset_visit() -> void:
    guest.hide()
    visit_state = AWAY
    _rest_spot = Vector2.INF
    _quiet = .0
    _chair = ""


# Sit quietly on a bench, or pause for longer in a clearing. A shy local
# sanderling tries one unobstructed approach, then turns to watch the player.
func _visit(dt: float, hero: Vector2) -> void:
    _cooldown = maxf(.0,_cooldown-dt)
    var changed: bool = _chair != _stage.sit or hero.distance_squared_to(_rest_spot)>.116
    if changed:
        _rest_spot = hero
        _chair = _stage.sit
        _quiet = .0
    else:
        _quiet += dt
    match visit_state:
        AWAY:
            if _cooldown>.0 or _quiet<(3.62 if _chair else 21.34):
                return
            var turn: float = _stage.player.rotation.y if _chair else _stage.yaw
            var offer := habitat.landing_near(hero,turn,1. if _visits%2 == 0 else -1.)
            if offer.is_empty():
                _cooldown = 7.31
                return
            _landing = offer[0]
            _bearing = offer[1]
            _leg = 1.
            visit_state = LANDING
            guest.show()
        LANDING, VISITING:
            if changed or _quiet>(15.6 if _chair else 28.42) or habitat.near_walker(Vector2(_landing.x,_landing.z),1.14):
                visit_state = LEAVING
            elif visit_state == LANDING:
                _leg = maxf(.0,_leg-dt*(.243+.774*sqrt(_leg)))
                if _leg<=.0:
                    visit_state = VISITING
                    _visits += 1
                    if _stage.sound:
                        _stage.sound.cue("bird")
        LEAVING:
            _leg = minf(1.,_leg+dt*.854)
            if _leg>=1.:
                _reset_visit()
                _cooldown = 26.5
                return
    var at := Habitat.flight_at(_landing,_bearing,_leg)
    var dir := _bearing if visit_state == LEAVING else -_bearing
    var look := atan2(dir.x,dir.y)
    if visit_state == VISITING:
        look += .51*sin(_time*1.24)
    guest.visit(dt,at,at.y-_landing.y,look,visit_state == VISITING)
