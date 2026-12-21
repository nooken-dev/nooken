extends RefCounted
const SPACE := preload("res://plugins/external/moon/space.gdshader")
const LAND := preload("res://plugins/external/moon/earth.svg")
static var _sphere: SphereMesh


static func material() -> ShaderMaterial:
    var sky := ShaderMaterial.new()
    sky.shader = SPACE
    sky.set_shader_parameter("land",LAND)
    return sky


static func build(parent: Node3D) -> MeshInstance3D:
    var sky := MeshInstance3D.new()
    sky.name = "Firmament"
    if not _sphere:
        _sphere = SphereMesh.new()
        _sphere.radius = 115.
        _sphere.height = 230.
        _sphere.flip_faces = true
    sky.mesh = _sphere
    sky.material_override = material()
    sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(sky)
    return sky
