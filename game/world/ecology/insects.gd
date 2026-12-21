extends Node3D
## One instanced surface per species. Only the habitat scan depends on the
## player. Each path, coat and gait belongs to a particular patch of island.

const SKIN := preload("res://world/ecology/insects.gdshader")
const CONTACT := preload("res://world/scenery/contact.gdshader")
const VIEW_RADIUS := 8.
# Hoverflies, crickets, ants per trail (two trails), ladybirds.
const COUNTS := [Vector4i(1,1,2,1),Vector4i(2,2,2,2),Vector4i(3,2,3,2),Vector4i(4,3,3,2)]

class Batch extends MultiMeshInstance3D:
    var homes: Array[Vector3] = []
    var colors: Array[Color] = []

    func select(sites: Array[Vector3], hero: Vector2, limit: int, group_size := 1) -> void:
        homes.clear()
        if limit:
            for site in sites:
                if hero.distance_squared_to(Vector2(site.x,site.z))<VIEW_RADIUS*VIEW_RADIUS:
                    homes.append(site)
            if homes.size()>limit:
                homes.sort_custom(func(a: Vector3, b: Vector3) -> bool:
                    return hero.distance_squared_to(Vector2(a.x,a.z))<hero.distance_squared_to(Vector2(b.x,b.z)))
                homes.resize(limit)
        multimesh.visible_instance_count = homes.size()*group_size
        visible = not homes.is_empty()

    func pose(index: int, at: Vector3, yaw: float, variation: float, action := 0.) -> void:
        var size := .90+.18*variation
        var basis := Basis(Vector3.UP,yaw).scaled(Vector3.ONE*size)
        multimesh.set_instance_transform(index,Transform3D(basis,at))
        var paint := colors[int(variation*colors.size())]
        paint.a = action
        multimesh.set_instance_custom_data(index,paint)


var flies := Batch.new()
var crickets := Batch.new()
var ants := Batch.new()
var ladybirds := Batch.new()
var _brush := ShaderMaterial.new()
var _shadows := MultiMeshInstance3D.new()
var _shadow_index := 0
var _scan := 0.
var _time := 0.


func setup(fly: Mesh, cricket: Mesh, ant: Mesh, ladybird: Mesh) -> void:
    name = "Small insects"
    _brush.shader = SKIN
    var capacity: Vector4i = COUNTS.back()
    _batch(flies,"Hoverflies",fly,capacity.x,["ffb321","37d3c1","ff7840"])
    _batch(crickets,"Crickets",cricket,capacity.y,["16aa75","1e9096","a56533"])
    _batch(ants,"Ants",ant,capacity.z*2,["ac4232","783649","e4612e"])
    _batch(ladybirds,"Ladybirds",ladybird,capacity.w,["ed2735","ff8e12","ee3869"])
    var shade := ShaderMaterial.new()
    shade.shader = CONTACT
    var plane := PlaneMesh.new()
    plane.size = Vector2(2.5,2.5)
    plane.material = shade
    _instances(_shadows,"Contact",plane,capacity.y+capacity.z*2+capacity.w,false)
    hide()


func _batch(batch: Batch, label: String, shape: Mesh, capacity: int, palette: Array) -> void:
    _instances(batch,label,shape,capacity,true)
    batch.material_override = _brush
    batch.extra_cull_margin = .12
    for tone: String in palette:
        batch.colors.append(Color(tone).srgb_to_linear())


func _instances(batch: MultiMeshInstance3D, label: String, shape: Mesh, capacity: int, paint: bool) -> void:
    batch.name = label
    batch.multimesh = MultiMesh.new()
    batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
    batch.multimesh.use_custom_data = paint
    batch.multimesh.mesh = shape
    batch.multimesh.instance_count = capacity
    batch.multimesh.visible_instance_count = 0
    batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    batch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    add_child(batch)


func relight(night: float) -> void:
    _brush.set_shader_parameter("dusk",night)
    refresh()


func refresh() -> void:
    _scan = 0.


func update(dt: float, habitat, hero: Vector2, quality: int, night: float) -> void:
    _time += dt
    _scan -= dt
    var counts: Vector4i = COUNTS[quality]
    if _scan<=0.:
        _scan = .43
        flies.select(habitat.blooms,hero,counts.x if night<.64 else 0)
        crickets.select(habitat.cricket_sites,hero,counts.y)
        ants.select(habitat.ant_trails,hero,2 if night<.81 else 0,counts.z)
        ladybirds.select(habitat.ladybird_sites,hero,counts.w if night<.64 else 0)
        visible = flies.visible or crickets.visible or ants.visible or ladybirds.visible
    if not visible:
        return
    _shadow_index = 0
    for i in flies.homes.size():
        _hover(i,flies.homes[i])
    for i in crickets.homes.size():
        _jump(i,crickets.homes[i],habitat.stage)
    for i in ants.homes.size():
        _trail(i,ants.homes[i],counts.z,habitat.stage)
    for i in ladybirds.homes.size():
        _amble(i,ladybirds.homes[i],habitat.stage)
    _shadows.multimesh.visible_instance_count = _shadow_index


func _shadow(at: Vector3, yaw: float, width: float, length: float) -> void:
    var basis := Basis(Vector3.UP,yaw).scaled_local(Vector3(width,1.,length))
    _shadows.multimesh.set_instance_transform(_shadow_index,Transform3D(basis,at+Vector3(.009,.005,-.006)))
    _shadow_index += 1


func _variation(home: Vector3) -> float:
    return fposmod(home.x*.713+home.z*.379,1.)


func _hover(index: int, home: Vector3) -> void:
    var v := _variation(home)
    var t := _time*(1.13+.45*v)+TAU*v
    var angle := t+.46*sin(t*1.84)
    var reach := .43+.10*sin(t*.71)
    var offset := Vector3(reach*sin(angle),.27+.09*sin(2.68*t),reach*cos(angle))
    flies.pose(index,home+offset,angle+PI*.5,v)


func _perch(cycle: float, v: float) -> Vector2:
    var angle := cycle*(2.2+.7*v)+TAU*v
    return Vector2.from_angle(angle)*(.35+.15*sin(2.49*cycle+v))


func _jump(index: int, home: Vector3, stage) -> void:
    var v := _variation(home)
    var t := _time*(.16+.12*v)+v*9.
    var cycle := floorf(t)
    var beat := t-cycle
    var start := _perch(cycle,v)
    var end := _perch(cycle+1.,v)
    var before := start-_perch(cycle-1.,v)
    var after := end-start
    var yaw := lerp_angle(atan2(before.x,before.y),atan2(after.x,after.y),smoothstep(.0,.06,beat))
    var jump := clampf((beat-.06)/.105,0.,1.)
    var lift := 4.*jump*(1.-jump)
    var p := Vector2(home.x,home.z)+start.lerp(end,jump)
    var at := Vector3(p.x,stage.altitude(p),p.y)
    crickets.pose(index,at+Vector3.UP*lift*(.21+.14*v),yaw,v,lift)
    _shadow(at,yaw,.104-.046*lift,.152-.079*lift)


func _trail(index: int, home: Vector3, count: int, stage) -> void:
    # Bounded changes in pace let each forager investigate the trail without
    # catching its neighbour. The tangent keeps the face leading around bends.
    var seed_value := _variation(home)
    for member in count:
        var v := fposmod(seed_value+member/3.,1.)
        var t := _time*(.40+.17*seed_value)+TAU*(seed_value+float(member)/count)
        var a := t+.18*sin(t*5.3+v*17.)
        var bend := .065*sin(2.*a)
        var offset := Vector2(.55*cos(a),.32*sin(a)+bend).rotated(TAU*seed_value)
        var tangent := Vector2(-.55*sin(a),.32*cos(a)+.13*cos(2.*a)).rotated(TAU*seed_value)
        var p := Vector2(home.x,home.z)+offset
        var yaw := atan2(tangent.x,tangent.y)+.11*sin(t*13.+v*19.)
        var at := Vector3(p.x,stage.altitude(p),p.y)
        ants.pose(index*count+member,at,yaw,v,float(member==0))
        _shadow(at,yaw,.061,.106)


func _amble(index: int, home: Vector3, stage) -> void:
    var v := _variation(home)
    var t := _time*(.29+.15*v)+v*TAU
    var a := t+.37*sin(2.6*t)
    var p := Vector2(home.x,home.z)+Vector2(.36*sin(a),.21*sin(2.*a)).rotated(v*TAU)
    var at := Vector3(p.x,stage.altitude(p),p.y)
    var yaw := atan2(.36*cos(a),.42*cos(2.*a))-v*TAU
    ladybirds.pose(index,at,yaw,v)
    _shadow(at,yaw,.084,.096)
