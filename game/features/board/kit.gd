extends RefCounted
## The screen is an ordinary lit sheet of cork. A board with no pins costs
## one material and one draw. Filled boards share a still image per corner.
const Kit = preload("res://features/objects/kit.gd")
const IDS = ["board"]
const FACE := Vector2(1.888, 1.18)
const CENTER := Vector3(0, 1.19, 0.0965)
# The flared cap extends 14.24 mm from the pin's axis.
const PIN_SPACING := 0.029
static var model: PackedScene
static var service: WeakRef
static var panel_mesh: QuadMesh

static func bind(controller: Node) -> void:
    service = weakref(controller)

static func make(kind: String, style := 0) -> Node3D:
    if kind != "board":
        return Node3D.new()
    if not model:
        model = load("res://features/board/board.glb") as PackedScene
    var item := model.instantiate() as Node3D
    Kit.set_style(item, style)
    var glaze := item.get_node("Craft").material_override as ShaderMaterial
    glaze.set_shader_parameter(&"board_cork", preload("res://features/board/cork.png"))
    return item

static func project_for(db, item: Dictionary) -> String:
    var corner: String = item.get("project", db.active)
    return corner if db.projects.has(corner) else db.active

static func update_model(db, node: Node3D, item: Dictionary) -> void:
    var host: Node = service.get_ref() if service else null
    if host and host.is_inside_tree() and host.db == db:
        host.apply_surface(node, project_for(db, item))

static func display(node: Node3D, texture: Texture2D, pins: PackedVector2Array) -> void:
    var face := node.get_node_or_null("BoardFace") as MeshInstance3D
    var hardware := node.get_node_or_null("Pushpins") as MultiMeshInstance3D
    if not texture:
        if face:
            face.hide()
        if hardware:
            hardware.hide()
        return
    if not panel_mesh:
        panel_mesh = QuadMesh.new()
        panel_mesh.size = FACE
    if not face:
        face = MeshInstance3D.new()
        face.name = "BoardFace"
        face.mesh = panel_mesh
        face.position = CENTER
        face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var paper := StandardMaterial3D.new()
        paper.roughness = 0.94
        paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
        face.material_override = paper
        node.add_child(face)
        hardware = MultiMeshInstance3D.new()
        hardware.name = "Pushpins"
        hardware.multimesh = MultiMesh.new()
        hardware.multimesh.transform_format = MultiMesh.TRANSFORM_3D
        hardware.multimesh.mesh = Kit.shared_mesh(preload("res://features/board/pushpin.glb"))
        node.add_child(hardware)
    face.show()
    hardware.show()
    var material := face.material_override as StandardMaterial3D
    material.albedo_texture = texture
    # Work from the front card back. Stacked papers share a tack wherever
    # two caps would intersect. The notes and their thread anchors stay put.
    var exposed := PackedVector2Array()
    for index in range(pins.size() - 1, -1, -1):
        var placement := (pins[index] - Vector2(0.5, 0.5)) * FACE
        var covered := false
        for other in exposed:
            if placement.distance_squared_to(other) < PIN_SPACING * PIN_SPACING:
                covered = true
                break
        if not covered:
            exposed.append(placement)
    hardware.multimesh.instance_count = exposed.size()
    for index in exposed.size():
        var placement := exposed[index]
        var pos := CENTER + Vector3(placement.x, -placement.y, .008)
        hardware.multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, pos))

