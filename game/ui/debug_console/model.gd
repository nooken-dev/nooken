extends RefCounted

const Kit = preload("res://features/objects/kit.gd")
static var models: Dictionary = {}


static func make(style: int) -> Node3D:
    style = posmod(style, Kit.DYES.size())
    if not models.has(style):
        var prop := _build(style)
        var packed := PackedScene.new()
        packed.pack(prop)
        prop.free()
        models[style] = packed
    return models[style].instantiate()


static func _build(style: int) -> Node3D:
    var dyes: PackedStringArray = Kit.DYES[style].split(" ")
    var root := Node3D.new()
    var shell := _finish(Color(dyes[5]))
    var shade := _finish(Color(dyes[6]))
    var ivory := _finish(Color(dyes[9]))
    var rubber := _finish(Color("233539"))
    var screen := _finish(Color("102d2b"))
    var phosphor := _finish(Color("a3efaf"), true)
    var orange := _finish(Color(dyes[8]))

    _box(root, root, Vector3(0,.019,0), Vector3(.49,.038,.31), rubber)
    _box(root, root, Vector3(0,.055,0), Vector3(.55,.070,.35), shade)
    _box(root, root, Vector3(0,.086,.011), Vector3(.53,.038,.32), shell)
    _box(root, root, Vector3(-.045,.107,.094), Vector3(.38,.016,.117), rubber)
    for row in 2:
        for column in 7:
            var key := Vector3(-.203 + column*.052,.119,.068 + row*.049)
            _box(root, root, key, Vector3(.042,.019,.037), ivory)
    _box(root, root, Vector3(.189,.116,.102), Vector3(.057,.027,.064), orange)

    var lid := Node3D.new()
    root.add_child(lid)
    lid.owner = root
    lid.position = Vector3(0,.155,-.101)
    lid.rotation.x = -.30
    _box(lid, root, Vector3.ZERO, Vector3(.54,.18,.081), shell)
    _box(lid, root, Vector3(0,0,.043), Vector3(.48,.143,.010), rubber)
    _box(lid, root, Vector3(-.022,0,.050), Vector3(.405,.114,.008), screen)
    for angle in [-.63,.63]:
        var stroke := _box(lid, root, Vector3(-.165,.021 + angle*.017,.056), Vector3(.038,.008,.004), phosphor)
        stroke.rotation.z = angle
    _box(lid, root, Vector3(-.109,.006,.056), Vector3(.043,.007,.004), phosphor)
    _box(lid, root, Vector3(-.089,-.028,.056), Vector3(.178,.006,.004), phosphor)
    _box(lid, root, Vector3(.205,-.029,.051), Vector3(.015,.010,.006), phosphor)
    return root


static func _box(parent: Node3D, root: Node3D, at: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
    var box := BoxMesh.new()
    box.size = size
    box.material = mat
    var part := MeshInstance3D.new()
    part.mesh = box
    part.position = at
    parent.add_child(part)
    part.owner = root
    return part


static func _finish(tint: Color, lit := false) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = tint
    material.roughness = .66
    if lit:
        material.emission_enabled = true
        material.emission = tint
    return material
