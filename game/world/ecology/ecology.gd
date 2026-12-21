extends Node3D
## Near-shore wildlife. Nothing here consumes input, participates in collisions,
## owns save records or moves the player. All positions live in island metres.

const Config := preload("res://config/game_config.gd")
const Habitat := preload("res://world/ecology/habitat.gd")
const Piper := preload("res://world/ecology/sanderling.gd")
const Fritillary := preload("res://world/ecology/fritillary.gd")
const Insects := preload("res://world/ecology/insects.gd")
const BRIMSTONE := preload("res://world/ecology/fritillary.gdshader")
const SHOAL := preload("res://world/ecology/shoal.gdshader")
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
var butterflies: Array[Fritillary] = []
var guest := Piper.new()
var visit_state := AWAY
var shoal := MultiMeshInstance3D.new()
var insects := Insects.new()
var _stage
var _rng := RandomNumberGenerator.new()
var _night := .0
var _weather := ""
var _butterfly_speed := 1.
var _show_butterflies := true
var _show_shorebirds := true
var _show_visits := true
var _show_insects := true
var _place := ""
var _quality := -1
var _sea := ShaderMaterial.new()
var _wings := ShaderMaterial.new()
var _quiet := .0
var _wait := .0
var _guest_rest := .0
var _cooldown := .0
var _rest_spot := Vector2.INF
var _chair := ""
var _landing := Vector3.ZERO
var _bearing := Vector2.ZERO
var _leg := .0
var _recent_landings := PackedVector2Array()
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
        bird.setup(habitat,plumage,i,.953+.047*i,_rng.randi())
        bird.begin(habitat.waypoints[i])
        birds.append(bird)
    add_child(guest)
    guest.setup(habitat,plumage,3,1.076,_rng.randi())
    guest.name = "Visitor"
    guest.hide()
    _wings.shader = BRIMSTONE
    var wing_shape := _mesh("fritillary")
    for i in WING_COLORS.size():
        var insect := Fritillary.new()
        insect.seed_motion(_rng.randi())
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
    insects.setup(_mesh("hoverfly"),_mesh("cricket"),_mesh("ant"),_mesh("ladybird"))
    add_child(insects)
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
    _show_insects = Config.flag("world.wildlife","insects",true)
    insects.cricket_flee_radius = Config.number("world.wildlife","cricket_flee_radius",1.55,0.,3.)
    insects.refresh()
    _butterfly_speed = Config.number("world.wildlife","butterfly_speed",1.,0.,4.)
    _wings.set_shader_parameter("motion_speed",_butterfly_speed)
    shoal.visible = Config.flag("world.wildlife","fish",true)
    _sea.set_shader_parameter("fish_speed",Config.number("world.wildlife","fish_speed",1.,0.,4.))


func _mesh(kind: String) -> Mesh:
    var root: Node = load("res://world/ecology/%s.glb" % kind).instantiate()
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
        _recent_landings.clear()
        _last_hero = Vector2.INF
    var outside: bool = _stage.db.outdoors(_place)
    set_process(outside)
    visible = outside
    if not outside:
        return
    habitat.rebuild()
    insects.resettle(habitat.cricket_sites)
    if visit_state != AWAY and not habitat.flight_clear(_landing,_bearing):
        _reset_visit()
    _process(0.)


func relight(amount: float) -> void:
    _night = clampf(amount,.0,1.)
    if not _stage:
        return
    _sea.set_shader_parameter("dusk",_night)
    _wings.set_shader_parameter("dusk",_night)
    insects.relight(_night)
    guest.brush.set_shader_parameter("dusk",_night)
    for bird in birds:
        bird.brush.set_shader_parameter("dusk",_night)


func _process(delta: float) -> void:
    var showing: bool = not _stage.editing and not get_viewport().disable_3d and Config.preferred(_stage.db.settings,"preferences.world","wildlife",true)
    _stage.bay._seascape.set_wildlife(showing)
    if visible != showing:
        visible = showing
        if not showing:
            _reset_visit()
        else:
            insects.refresh()
    if not showing:
        return
    var dt := minf(.066,delta)
    var hero := Vector2(_stage.player.position.x,_stage.player.position.z)
    if _last_hero != hero:
        _last_hero = hero
        _sea.set_shader_parameter("walker",hero)
    if _quality != _stage.light.quality:
        _quality = clampi(_stage.light.quality,0,3)
        shoal.multimesh.visible_instance_count = CHANNELS.size()*[2,3,3,4][_quality]
        insects.refresh()
    if _weather != _stage.weather.mode:
        _weather = _stage.weather.mode
        _sea.set_shader_parameter("weather",.0 if _weather == "Clear" else 1.)
        insects.refresh()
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
            var bud := habitat.blooms[i]
            var watcher := habitat.nearest_walker(Vector2(bud.x,bud.z),hero,1.57)
            butterflies[i].flutter(bud,watcher,dt*_butterfly_speed)
    if _show_insects and _weather == "Clear":
        insects.update(dt,habitat,hero,_quality,_night)
    else:
        insects.hide()
    if calm and _show_shorebirds and _show_visits:
        _visit(dt,hero)
    elif visit_state != AWAY or _quiet>.0:
        _reset_visit()


func _nearest_bird_watcher(bird: Piper, hero: Vector2) -> Vector2:
    var visitors: Dictionary = _stage.visitors
    if visitors.is_empty():
        return hero
    var at := Vector2(bird.position.x,bird.position.z)
    var nearest := hero
    var best := minf(9.,hero.distance_squared_to(at))
    for id: String in visitors:
        var visitor: Dictionary = visitors[id]
        if not visitor.actor.visible or not visitor.has("work") or visitor.work.outing.wildlife!=bird: continue
        var actor: Vector3 = visitor.actor.position
        var point := Vector2(actor.x,actor.z)
        var distance := point.distance_squared_to(at)
        if distance<best:
            best = distance
            nearest = point
    return nearest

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
        _wait = _rng.randf_range(3.2,4.5) if _chair else _rng.randf_range(18.7,22.)
    else:
        _quiet += dt
    match visit_state:
        AWAY:
            if _cooldown>.0 or _quiet<_wait:
                return
            var turn: float = _stage.player.rotation.y if _chair else _stage.yaw
            var offer := habitat.landing_near(hero,turn,_rng,_recent_landings)
            if offer.is_empty():
                _cooldown = _rng.randf_range(5.8,9.5)
                return
            _landing = offer[0]
            _bearing = offer[1]
            _leg = 1.
            visit_state = LANDING
            guest.show()
        LANDING, VISITING:
            if visit_state == VISITING:
                _guest_rest -= dt
            if changed or (visit_state == VISITING and _guest_rest<=0.) or habitat.near_walker(Vector2(_landing.x,_landing.z),1.14):
                visit_state = LEAVING
            elif visit_state == LANDING:
                _leg = maxf(.0,_leg-dt*(.243+.774*sqrt(_leg)))
                if _leg<=.0:
                    visit_state = VISITING
                    _guest_rest = _rng.randf_range(6.5,13.8)
                    if _recent_landings.size()>=3:
                        _recent_landings.remove_at(0)
                    _recent_landings.append(Vector2(_landing.x,_landing.z))
                    if _stage.sound:
                        _stage.sound.cue("bird")
        LEAVING:
            _leg = minf(1.,_leg+dt*.854)
            if _leg>=1.:
                _reset_visit()
                _cooldown = _rng.randf_range(22.5,41.)
                return
    var at := Habitat.flight_at(_landing,_bearing,_leg)
    var dir := _bearing if visit_state == LEAVING else -_bearing
    var look := atan2(dir.x,dir.y)
    guest.visit(dt,at,at.y-_landing.y,look,visit_state == VISITING)
