extends RefCounted

const U := preload("res://ui/paint.gd")
const Workshop := preload("res://world/people/worker_meshes.gd")
const PROPS := preload("res://world/people/attention_props.glb")
static var _meshes: Dictionary[StringName, Mesh] = {}

static func model_mesh(key: StringName) -> Mesh:
    if _meshes.is_empty(): _meshes = Workshop.collect(PROPS)
    return _meshes[key]

static func mount(parent: Node3D, key: StringName, material: Material) -> MeshInstance3D:
    return piece(parent, key, model_mesh(key), material)

static func paint(role: StringName, glow := .0) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.roughness = .48
    # Linear vertex colours contain the contact shade, the live role supplies the hue.
    material.vertex_color_use_as_albedo = true
    U.bind_color(material, ^"albedo_color", role)
    if glow > .0:
        material.emission_enabled = true
        material.emission_energy_multiplier = glow
        U.bind_color(material, ^"emission", role)
    return material

static func piece(parent: Node3D, label: String, mesh: Mesh, material: Material) -> MeshInstance3D:
    var model := MeshInstance3D.new()
    model.name = label
    model.mesh = mesh
    model.material_override = material
    parent.add_child(model)
    return model

static func projected(camera: Camera3D, box: AABB, pose: Transform3D) -> Rect2:
    var result := Rect2()
    for i in 8:
        var point := pose * box.get_endpoint(i)
        if camera.is_position_behind(point): return Rect2()
        var screen := camera.unproject_position(point)
        result = result.expand(screen) if i else Rect2(screen, Vector2.ZERO)
    return result

static func face_camera(camera: Camera3D, feet: Vector3) -> Basis:
    var toward := camera.global_position - feet
    return Basis(Vector3.UP, atan2(toward.x, toward.z))
