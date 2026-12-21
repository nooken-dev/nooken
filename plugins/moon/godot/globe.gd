extends Node3D
## Map x and z are arc lengths at the equator and along a meridian. Keep
## the avatar at the origin of its local tangent plane and roll one common
## frame under it. Furnishings and their pick volumes are projected once.
const Kit := preload("res://plugins/external/moon/kit.gd")
const Terrain := preload("res://plugins/external/moon/terrain.gd")
const Heavens := preload("res://plugins/external/moon/heavens.gd")
const Suit := preload("res://plugins/external/moon/suit.gd")
const Dust := preload("res://plugins/external/moon/dust.gd")
const RADIUS := 60. / PI
var dishes: Array[Node3D] = []
var _stage
var _ground: ShaderMaterial
var _sky: MeshInstance3D
var _time := 0.
var _still := false
var _last_focus := Vector2.INF
var _dust := Dust.new()
var _blur_limit := 0.


static func axes(at: Vector2) -> Basis:
    return Basis(Vector3.FORWARD,at.x / RADIUS) * Basis(Vector3.RIGHT,at.y / RADIUS)


static func coordinates(n: Vector3) -> Vector2:
    return Vector2(atan2(n.x,n.y), atan2(n.z,Vector2(n.x,n.y).length())) * RADIUS


# Affine change of basis around a map anchor. A tabletop and all of its
# contents share one frame, so they stay rigid when carried round a curve.
static func frame(at: Vector3) -> Transform3D:
    var tilt := axes(Vector2(at.x,at.z))
    return Transform3D(tilt, tilt * Vector3(-at.x,RADIUS+Terrain.elevation(tilt.y),-at.z))


func build(stage, spec: Dictionary) -> void:
    _stage = stage
    name = "LunarGlobe"
    _ground = Terrain.build(self, RADIUS, Vector2(spec.build[0],spec.build[1]))
    _sky = Heavens.build(self)
    add_child(_dust)
    Suit.equip(stage.player)
    _motion()
    GameConfig.watch(self,["preferences.display","profile","world.lighting"],_motion)


static func warm_graphics(samples: Node3D, spec: Dictionary) -> void:
    var terrain := Node3D.new()
    samples.add_child(terrain)
    terrain.position = Vector3(-42.,0.,0.)
    Terrain.build(terrain,RADIUS,Vector2(spec.build[0],spec.build[1]))
    var sky := Heavens.build(samples)
    sky.scale = Vector3.ONE*.08
    sky.position = Vector3(37.,0.,0.)
    var helmet := Suit.helmet()
    samples.add_child(helmet)
    helmet.position = Vector3(6.,0.,0.)
    var dust := Dust.new()
    samples.add_child(dust)
    dust.kick(Transform3D.IDENTITY,3.)


func _motion() -> void:
    _still = GameConfig.preferred(_stage.db.settings,"preferences.display","reduced_motion",false)
    _dust.visible = not _still
    # The horizon is only a few metres beyond the outpost at this scale.
    _blur_limit = GameConfig.number("world.lighting","cinematic_focus_amount",.20,0.,.24)*.42


func focus_lens(light) -> void:
    var lens: CameraAttributesPractical = light.lens
    if light.cinematic and lens.dof_blur_near_enabled and lens.dof_blur_amount>_blur_limit:
        lens.dof_blur_amount = _blur_limit


func footfall(speed: float) -> void:
    if _still or _stage.editing or speed < .1: return
    var p: Vector2 = _stage.db.player
    var base := axes(p)
    _dust.kick(Transform3D(base * Basis(Vector3.UP,_stage.db.heading),base.y*(RADIUS+Terrain.elevation(base.y))),speed)


func _exit_tree() -> void:
    if is_instance_valid(_stage.player): _stage.player.detach_accessory(&"LunarHelmet")


func relight() -> void:
    var light = _stage.light
    light.lamps.visible = false
    light.env.fog_density = 0.
    light.env.ambient_light_color = Color("afbeff")
    light.env.ambient_light_energy = .53
    light.env.tonemap_exposure = .96
    light.daylight.light_energy = 1.63
    light.daylight.light_color = Color("fff1dd")
    light.daylight.rotation_degrees = Vector3(-35.,-43.,0.)
    light.bounce.light_color = Color("90cfff")
    light.bounce.light_energy = .42


func reset_view() -> void:
    _stage.pitch = 14.
    _stage.zoom = _stage.clamp_zoom(11.)


func grid(active: bool, spacing: float) -> void:
    _ground.set_shader_parameter("spacing",spacing if active else 0.)


func _process(delta: float) -> void:
    if _still: return
    _time += delta
    _sky.material_override.set_shader_parameter("elapsed", _time)
    for i in range(dishes.size()-1,-1,-1):
        if not is_instance_valid(dishes[i]): dishes.remove_at(i)
        else: Kit.set_azimuth(dishes[i], .48 * sin(_time * .37 + i))


func focus() -> void:
    var p: Vector2 = _stage.db.player
    if p != _last_focus:
        var tilt := axes(p)
        transform = Transform3D(tilt.transposed(),Vector3(p.x,-RADIUS-Terrain.elevation(tilt.y),p.y))
        _stage.table.transform = transform
        _stage.ground.transform = transform
        _stage.footpath.transform = transform
        _last_focus = p
    var camera: Camera3D = _stage.camera
    if _stage.editing or _stage.free_cam or _stage.screen_view:
        camera.transform = transform * frame(_stage.look) * camera.transform
    _sky.global_position = camera.global_position


static func bearing(at: Vector2, to: Vector2) -> Vector2:
    var local := axes(at).transposed()*axes(to).y
    var tangent := Vector2(local.x,local.z)
    return tangent.normalized()*(RADIUS*atan2(tangent.length(),local.y))


# A point just across a seam can be many map metres away. Take the short
# arc only when clear. Occupied routes still go through the native planner.
func clear_crossing(at: Vector2, to: Vector2) -> bool:
    if absf(at.x-to.x)<PI*RADIUS and maxf(absf(at.y),absf(to.y))<14.: return false
    var start := axes(at).y
    var end := axes(to).y
    var steps := ceili(start.angle_to(end)*RADIUS/.15)
    var db = _stage.db
    for i in range(1,steps):
        var p := coordinates(start.slerp(end,float(i)/steps))
        if absf(p.y)<15. and not db.native.can_stand(db.area,p,_stage.RADIUS): return false
    return true


# Parallel transport of the view along a great circle keeps "forward"
# continuous across the longitude seam and both poles. Native collision
# resolves the short step in the occupied, buildable part of the map.
func advance(at: Vector2, step: Vector2, radius: float) -> Vector2:
    var before := axes(at)
    var axis := Vector3(step.y,0.,-step.x).normalized()
    var moved := before * Basis(axis,step.length()/RADIUS)
    var to := coordinates(moved.y)
    var db = _stage.db
    if absf(to.y)<15. and absf(to.x-at.x)<1.:
        to = db.native.walk(db.area,at,to-at,radius)
    var after := axes(to)
    var turn := atan2(moved.z.dot(after.x),moved.z.dot(after.z))
    _stage.orbit += turn
    _stage.yaw += turn
    db.heading += turn
    _stage.velocity = _stage.velocity.rotated(-turn)
    if absf(to.x-at.x)>1. or absf(turn)>.1:
        var offset: Vector3 = _stage.look-Vector3(at.x,0.,at.y)
        _stage.look = Vector3(to.x,0.,to.y)+offset.rotated(Vector3.UP,turn)
    return to


static func ground_distance(eye: Vector3, ray: Vector3, height := 0.) -> float:
    var along := -eye.dot(ray)
    var r := RADIUS + height
    var h := along*along + r*r - eye.length_squared()
    if h < 0. or along < 0.: return INF
    var distance := along - sqrt(h)
    for i in 3:
        var extra := Terrain.elevation((eye + ray*distance).normalized())
        if extra == 0.: break
        distance = along - sqrt(h + extra*(2.*r+extra))
    return distance


func point(eye: Vector3, ray: Vector3, height: float) -> Variant:
    var local := transform.affine_inverse()
    eye = local*eye
    ray = local.basis*ray
    var d := ground_distance(eye,ray,height)
    if not is_finite(d): return null
    var at := coordinates(eye+ray*d)
    return Vector3(at.x,height,at.y)
