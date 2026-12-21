extends RefCounted

const U := preload("res://ui/paint.gd")

static func paint(role: StringName, glow := .0) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.roughness = .48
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

static func rod(parent: Node3D, label: String, start: Vector3, end: Vector3, radius: float,
        material: Material) -> MeshInstance3D:
    var mesh := CylinderMesh.new()
    mesh.top_radius = radius
    mesh.bottom_radius = radius
    mesh.height = start.distance_to(end)
    mesh.radial_segments = 8
    var model := piece(parent, label, mesh, material)
    model.position = (start + end) * .5
    model.quaternion = Quaternion(Vector3.UP, (end - start).normalized())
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
