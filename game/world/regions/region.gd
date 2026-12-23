extends Node3D
## Replace only the offshore composition. The common coast, sand, jetty,
## gameplay map, height sampler and existing paths stay exactly where they are.

const Config := preload("res://config/game_config.gd")
const Pieces := preload("res://world/scenery/pieces.gd")
const Garden := preload("res://features/garden/garden.gd")
const WASH := preload("res://world/scenery/shorewash.gdshader")
const DRIFT := preload("res://world/regions/drift.gdshader")
const IDS := ["bay", "coral", "alpine", "autumn", "mist"]
const ANCHOR := Vector3(.0,.0,-31.575)
const STYLE_NAMES := ["Puffin Bay","Coral Cove","Alpine Lake","Autumn Headland","Misty Inlet"]
static var _meshes := {}
var style := "bay"
var _cars: Array[MeshInstance3D] = []
var _wash := ShaderMaterial.new()
var _veil := ShaderMaterial.new()
var _time := .0
var _district := Node3D.new()


static func key(value: String) -> String:
    var id := value.strip_edges().to_lower()
    return id if id in IDS else "bay"


static func _shape(label: String) -> Mesh:
    if not _meshes.has(label):
        var asset: PackedScene = load("res://world/regions/%s.glb" % label)
        var root := asset.instantiate()
        var part := root as MeshInstance3D
        if not part:
            part = root.find_children("*","MeshInstance3D",true,false).front()
        _meshes[label] = part.mesh
        root.free()
    return _meshes[label]


## A standalone thumbnail, +Z toward its viewer. Use mesh.get_aabb() for
## framing. Keep this independent of dusk and weather in the active region.
static func landmark(value: String) -> MeshInstance3D:
    var id := key(value)
    var icon := MeshInstance3D.new()
    icon.name = id.to_pascal_case()
    icon.mesh = Pieces.mesh_for("headland") if id=="bay" else _shape(id)
    var paint := Pieces.material_for(0).duplicate() as ShaderMaterial
    paint.set_shader_parameter("region_id",IDS.find(id))
    paint.set_shader_parameter("precipitation",Vector2.ZERO)
    paint.set_shader_parameter("evening",.0)
    icon.material_override = paint
    icon.set_instance_shader_parameter("canopy",5.)
    return icon


func setup() -> void:
    name = "Region"
    _district.name = "Offshore"
    add_child(_district)
    _wash.shader = WASH
    _configure_ocean()
    Config.watch(self,["world.ocean"],_configure_ocean)
    _veil.shader = DRIFT
    set_process(false)
    Pieces.set_region(0)
    Garden.set_region(0)


func _configure_ocean() -> void:
    _wash.set_shader_parameter("wave_speed",Config.number("world.ocean","wave_speed",1.,0.,4.))
    _wash.set_shader_parameter("wave_height",Config.number("world.ocean","wave_height",1.,0.,2.))


func _exit_tree() -> void:
    if style!="bay":
        Pieces.set_region(0)
        Garden.set_region(0)


func set_region(id: String) -> void:
    id = key(id)
    if style==id:
        return
    style = id
    _cars.clear()
    for child in _district.get_children():
        child.free()
    var index := IDS.find(id)
    Pieces.set_region(index)
    Garden.set_region(index)
    set_process(id=="alpine")
    if id=="bay":
        return
    var main := _body(id,ANCHOR)
    main.name = id.to_pascal_case()
    var breaker := _body(id+"_foam",ANCHOR+Vector3.UP*(-.83+.041))
    breaker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    breaker.material_override = _wash
    if id=="alpine":
        for i in 2:
            _cars.append(_body(L10n.text("gondola"),ANCHOR))
        _process(.0)
    _horizon(index)
    if id in ["autumn","mist"]:
        _drift(id=="mist")


func set_time(amount: float) -> void:
    _wash.set_shader_parameter("evening",amount)
    _veil.set_shader_parameter("evening",amount)


func set_weather(amount: Vector2) -> void:
    _veil.set_shader_parameter("precipitation",amount)


func _body(label: String, at: Vector3, size := 1., turn := .0) -> MeshInstance3D:
    var shape := MeshInstance3D.new()
    shape.name = label.to_pascal_case()
    shape.mesh = Pieces.mesh_for("ridge") if label=="ridge" else _shape(label)
    shape.material_override = Pieces.material_for(0)
    shape.set_instance_shader_parameter("canopy",5.)
    shape.scale = Vector3.ONE*size
    shape.rotation.y = turn
    shape.position = at
    _district.add_child(shape)
    return shape


func _horizon(index: int) -> void:
    var rnd := RandomNumberGenerator.new()
    rnd.seed = index*16663
    var high := style=="alpine"
    for i in 14:
        var heading := TAU*i/14.+.148
        var distance_out := rnd.randf_range(53.,65.) if high else rnd.randf_range(71.,88.)
        var size := rnd.randf_range(.878,1.216)
        var p := Vector3(cos(heading),.0,sin(heading))*distance_out
        var ridge := _body(L10n.text("peaks") if high else L10n.text("ridge"),p,size,PI*.5-heading)
        ridge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        ridge.scale.x *= 1.24
        ridge.scale.y *= rnd.randf_range(.784,1.226) if high else (.644 if style=="coral" else .881)
    for i in 13:
        var a := TAU*i/13.+.118
        var pos := Vector3(cos(a),.0,sin(a))*rnd.randf_range(39.1,45.65)
        if pos.z<.0 and absf(pos.x)<10.5:
            continue
        var island := _body(style+"_cay",pos,rnd.randf_range(.872,1.353),PI*.5-a+rnd.randf_range(-.38,.38))
        island.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    if high:
        for side in [-1.,1.]:
            var peak := _body(L10n.text("peaks"),Vector3(side*11.9,.0,-52.4),1.036,side*-.313)
            peak.scale.y = 1.187 if side<.0 else .983
            peak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _drift(mist: bool) -> void:
    var cloud := MultiMesh.new()
    var sprite := QuadMesh.new()
    sprite.size = Vector2.ONE
    _veil.set_shader_parameter("mist",mist)
    sprite.material = _veil
    cloud.mesh = sprite
    cloud.transform_format = MultiMesh.TRANSFORM_3D
    cloud.use_custom_data = true
    cloud.instance_count = 27 if mist else 124
    var rng := RandomNumberGenerator.new()
    rng.seed = 28637
    var bay := get_parent()
    for i in cloud.instance_count:
        var a := TAU*(i+rng.randf_range(-.41,.41))/cloud.instance_count
        var pos: Vector2 = bay._coast(a)
        if mist:
            pos += pos.normalized()*rng.randf_range(8.12,16.42)
        else:
            var offset := rng.randf_range(-.51,.205)
            pos += pos.normalized()*offset
        var height := rng.randf_range(-.446,.92) if mist else -.112
        if mist and i<4:
            pos = Vector2(-8.2+i*5.82,-26.968 if i%2==0 else -28.327)
            height = -.41+.127*i
        cloud.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(pos.x,height,pos.y)))
        cloud.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
    cloud.custom_aabb = AABB(Vector3(-57.,-3.,-55.),Vector3(114.,8.,110.))
    var shape := MultiMeshInstance3D.new()
    shape.name = "SeaMist" if mist else "TurningLeaves"
    shape.multimesh = cloud
    shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _district.add_child(shape)


func _process(dt: float) -> void:
    if not is_visible_in_tree():
        return
    _time += dt
    for i in _cars.size():
        var t := _time*.24+PI*i+.457
        var x := 5.758*sin(t)
        var y := 4.519+1.017*(x/6.724)*(x/6.724)
        _cars[i].position = ANCHOR+Vector3(x,y,1.442+1.005*i)
        _cars[i].rotation.z = .036*sin(t*8.17)+.041*sin(t)
