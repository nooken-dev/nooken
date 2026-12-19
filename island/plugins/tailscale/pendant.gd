extends Node3D
## A rigid brass and enamel pendant that follows the courier’s torso.
static var _brass: ArrayMesh
static var _cord: ArrayMesh
static var _face: CylinderMesh
static var _links: ArrayMesh
static var _lit: StandardMaterial3D
static var _unlit: StandardMaterial3D
var _network: MeshInstance3D


func _init() -> void:
    name = &"TailscalePendant"
    position = Vector3(0., .228, .172)
    if not _brass: _build()
    _piece(_brass)
    _piece(_cord)
    _piece(_face).rotation.x = PI * .5
    _network = _piece(_links)
    connected(false)


func connected(on: bool) -> void:
    _network.material_override = _lit if on else _unlit


func _piece(value: Mesh) -> MeshInstance3D:
    var piece := MeshInstance3D.new()
    piece.mesh = value
    add_child(piece)
    return piece


static func _build() -> void:
    var bronze := _finish(Color("c59162"), .63, .36)
    var enamel := _finish(Color("13615e"), .24, .27)
    _lit = _finish(Color("84f4dd"), .18, .32)
    _lit.emission_enabled = true
    _lit.emission = _lit.albedo_color
    _lit.emission_energy_multiplier = .62
    _unlit = _finish(Color("567f78"), .48, .35)
    _face = CylinderMesh.new()
    _face.top_radius = .032
    _face.bottom_radius = .036
    _face.height = .012
    _face.radial_segments = 28
    _face.material = enamel

    var shank := SurfaceTool.new()
    shank.begin(Mesh.PRIMITIVE_TRIANGLES)
    var edge := PackedVector2Array([Vector2(0,.052), Vector2(.023,.039), Vector2(.041,.026),
        Vector2(.048,.008), Vector2(.037,-.021), Vector2(.015,-.047), Vector2(0,-.059),
        Vector2(-.015,-.047), Vector2(-.037,-.021), Vector2(-.048,.008), Vector2(-.041,.026), Vector2(-.023,.039)])
    for i in edge.size():
        var a := edge[i]
        var b := edge[(i + 1) % edge.size()]
        _quad(shank, Vector3(a.x,a.y,-.012), Vector3(b.x,b.y,-.012), Vector3(b.x,b.y,-.004), Vector3(a.x,a.y,-.004))
        _quad(shank, Vector3(a.x,a.y,-.004), Vector3(b.x,b.y,-.004), Vector3(b.x*.89,b.y*.89,.004), Vector3(a.x*.89,a.y*.89,.004))
        for point: Vector3 in [Vector3(a.x*.89,a.y*.89,.004), Vector3(b.x*.89,b.y*.89,.004), Vector3(0.,0.,.004),
                Vector3(b.x,b.y,-.012), Vector3(a.x,a.y,-.012), Vector3(0.,0.,-.012)]:
            shank.add_vertex(point)
    shank.generate_normals()
    shank.set_material(bronze)
    _brass = shank.commit()

    var cord := SurfaceTool.new()
    cord.begin(Mesh.PRIMITIVE_TRIANGLES)
    var path := PackedVector3Array([Vector3(0,.048,-.008), Vector3(.042,.077,-.015), Vector3(.082,.116,-.043),
        Vector3(.092,.158,-.101), Vector3(.072,.178,-.17), Vector3(.043,.179,-.235), Vector3(0,.176,-.262),
        Vector3(-.043,.179,-.235), Vector3(-.072,.178,-.17), Vector3(-.092,.158,-.101), Vector3(-.082,.116,-.043),
        Vector3(-.042,.077,-.015), Vector3(0,.048,-.008)])
    for i in range(1, path.size()): _tube(cord, path[i-1], path[i], .0042)
    cord.set_material(_finish(Color("362b32"), .06, .86))
    _cord = cord.commit()

    var links := SurfaceTool.new()
    links.begin(Mesh.PRIMITIVE_TRIANGLES)
    var top_l := Vector3(-.016,.016,.008)
    var top_r := Vector3(.016,.016,.008)
    var low_l := Vector3(-.016,-.016,.008)
    var low_r := Vector3(.016,-.016,.008)
    for pair: Array in [[top_l,top_r], [low_l,low_r], [top_l,low_r], [top_r,low_l]]:
        _tube(links, pair[0], pair[1], .0013)
    for center: Vector3 in [top_l,top_r,low_l,low_r,Vector3(0,0,.008)]:
        _tube(links, center, center + Vector3(0,0,.003), .0044)
    _links = links.commit()


static func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
    for point in [a,b,c,a,c,d]: tool.add_vertex(point)


static func _tube(tool: SurfaceTool, a: Vector3, b: Vector3, radius: float) -> void:
    var cylinder := CylinderMesh.new()
    cylinder.top_radius = radius
    cylinder.bottom_radius = radius
    cylinder.height = a.distance_to(b)
    cylinder.radial_segments = 8
    cylinder.rings = 0
    var y := (b - a).normalized()
    var x := y.cross(Vector3.RIGHT if absf(y.z) > .9 else Vector3.BACK).normalized()
    tool.append_from(cylinder, 0, Transform3D(Basis(x,y,x.cross(y)), (a+b)*.5))


static func _finish(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.metallic = metallic
    material.roughness = roughness
    return material
