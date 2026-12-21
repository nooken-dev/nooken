extends RefCounted
## One shaded sphere and a single instanced field of basalt fragments.
const SURFACE := preload("res://plugins/external/moon/regolith.gdshader")
static var _sphere: SphereMesh
static var _stones: MultiMesh


# Match the vertex displacement in regolith.gdshader. Nothing rises
# within the construction belt, where the native planner measures in metres.
static func elevation(n: Vector3) -> float:
    if absf(n.z) <= .69: return 0.
    var h := smoothstep(.69,.85,absf(n.z)) * (.52 + .22*sin(19.*n.x)*cos(26.*n.y) + .12*sin(41.*(n.x+n.y)))
    return h*h*1.58


static func build(parent: Node3D, radius: float, belt: Vector2) -> ShaderMaterial:
    var soil := MeshInstance3D.new()
    soil.name = "Regolith"
    if not _sphere:
        _sphere = SphereMesh.new()
        _sphere.radius = radius
        _sphere.height = 2.*radius
        _sphere.radial_segments = 320
        _sphere.rings = 159
    soil.mesh = _sphere
    var dust := ShaderMaterial.new()
    dust.shader = SURFACE
    dust.set_shader_parameter("radius",radius)
    dust.set_shader_parameter("build_limit",belt)
    soil.material_override = dust
    soil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(soil)
    if not _stones: _stones = _scatter(radius)
    var rocks := MultiMeshInstance3D.new()
    rocks.name = "Basalt"
    rocks.multimesh = _stones
    parent.add_child(rocks)
    return dust


static func _scatter(radius: float) -> MultiMesh:
    var rng := RandomNumberGenerator.new()
    rng.seed = 19690720
    var field := MultiMesh.new()
    field.transform_format = MultiMesh.TRANSFORM_3D
    field.use_colors = true
    var stone := SphereMesh.new()
    stone.radius = 1.
    stone.height = 2.
    stone.radial_segments = 7
    stone.rings = 4
    var mat := StandardMaterial3D.new()
    mat.vertex_color_use_as_albedo = true
    mat.roughness = .96
    stone.material = mat
    field.mesh = stone
    field.instance_count = 1750
    var n := Vector3.UP
    for i in field.instance_count:
        if i%5 == 0: n = Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()
        var normal := (n+Vector3(rng.randfn(),rng.randfn(),rng.randfn())*.035).normalized()
        var angle := Basis(Quaternion(Vector3.UP,normal)) * Basis(Vector3.UP,rng.randf()*TAU)
        var size := rng.randf_range(.032,.135)
        if i%5 == 0: size *= 1.8
        if absf(normal.z) > .72: size *= 4.6
        if normal.y > .89: size *= .55
        var shape := Vector3(1.,rng.randf_range(.45,.84),rng.randf_range(.53,.98))*size
        angle = angle * Basis.from_scale(shape)
        field.set_instance_transform(i,Transform3D(angle,normal*(radius+elevation(normal)-.12*size)))
        field.set_instance_color(i,Color("666780").lerp(Color("bbbdcf"),rng.randf()))
    return field
