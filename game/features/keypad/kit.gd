extends RefCounted
## Passive geometry for keypads already present in an island save.
const Kit = preload("res://features/objects/kit.gd")
const IDS := ["keypad"]
static var _model: PackedScene

static func make(style: int) -> Node3D:
    if not _model:
        _model = load("res://features/keypad/keypad.glb") as PackedScene
    var item := _model.instantiate() as Node3D
    var prototype := item.get_node("Switch") as MeshInstance3D
    var mesh := MultiMesh.new()
    mesh.transform_format = MultiMesh.TRANSFORM_3D
    mesh.mesh = prototype.mesh
    mesh.instance_count = 9
    var slope := Basis(Vector3.RIGHT, 0.15)
    var face := Vector3(0.0, 0.082, 0.0)
    for row in 3:
        for column in 3:
            var place := Vector3((column - 1) * 0.116, 0.041, (row - 1) * 0.104 + 0.009)
            mesh.set_instance_transform(row * 3 + column, Transform3D(slope, face + slope * place))
    var caps := MultiMeshInstance3D.new()
    caps.name = "Caps"
    caps.multimesh = mesh
    prototype.free()
    item.add_child(caps)
    Kit.set_style(item, style)
    # The instanced keys carry the same paint and finish channels as the case.
    caps.material_override = item.get_node("Craft").material_override
    return item
