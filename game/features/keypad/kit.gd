extends RefCounted
## One tinted shell and a MultiMesh of nine independent, spring-loaded keys.
const Kit = preload("res://features/objects/kit.gd")
const Ink = preload("res://ui/ink.gd")
const Layout = preload("res://features/keypad/layout.gd")
const Surface = preload("res://features/keypad/switch.gdshader")
const IDS := ["keypad"]
const TILT := 0.15
const FACE := Vector3(0.0, 0.082, 0.0)
const TOP := 0.041
static var model: PackedScene
static var print_material: ShaderMaterial

static func _enamel() -> ShaderMaterial:
    if print_material:
        return print_material
    var text := '<svg xmlns="http://www.w3.org/2000/svg" width="768" height="384" viewBox="0 0 192 96">'
    text += '<g stroke="#fff" stroke-width="2.6" fill="none" stroke-linecap="round" stroke-linejoin="round">'
    for i in Layout.ICONS.size():
        text += '<path transform="translate(%d %d)" d="%s"/>' % [
            (i % 8) * 24, 24 * floori(i / 8.0), Ink.STROKES[Layout.ICONS[i]]]
    var stamps := Image.new()
    stamps.load_svg_from_string(text + "</g></svg>")
    stamps.generate_mipmaps()
    print_material = ShaderMaterial.new()
    print_material.shader = Surface
    print_material.set_shader_parameter("stamps", ImageTexture.create_from_image(stamps))
    return print_material

static func _seat(index: int, depth: float = 0.0) -> Transform3D:
    var slope := Basis(Vector3.RIGHT, TILT)
    var place := Vector3((index % 3 - 1) * 0.116, TOP - depth, (floori(index / 3.0) - 1) * 0.104 + 0.009)
    return Transform3D(slope, FACE + slope * place)

static func make(kind: String, style := 0) -> Node3D:
    if kind != "keypad":
        return Node3D.new()
    if not model:
        model = load("res://features/keypad/keypad.glb") as PackedScene
    var item := model.instantiate() as Node3D
    var prototype := item.get_node("Switch") as MeshInstance3D
    var caps := MultiMeshInstance3D.new()
    caps.name = "Caps"
    caps.multimesh = MultiMesh.new()
    caps.multimesh.transform_format = MultiMesh.TRANSFORM_3D
    caps.multimesh.use_custom_data = true
    caps.multimesh.mesh = prototype.mesh
    caps.multimesh.instance_count = 9
    caps.material_override = _enamel()
    for i in 9:
        caps.multimesh.set_instance_transform(i, _seat(i))
    prototype.free()
    item.add_child(caps)
    Kit.set_style(item, style)
    apply_bank(item, Layout.bank({}))
    return item

static func update_model(db, node: Node3D, item: Dictionary) -> void:
    apply_bank(node, Layout.bank(db.projects[Layout.corner_for(db, item)]))

static func apply_bank(node: Node3D, keys: Array) -> void:
    var caps := node.get_node_or_null("Caps") as MultiMeshInstance3D
    if not caps:
        return
    for i in 9:
        var ink := Layout.tint(keys[i]).srgb_to_linear()
        ink.a = float(Layout.ICONS.find(keys[i].icon))
        caps.multimesh.set_instance_custom_data(i, ink)

static func _travel(depth: float, mesh: MultiMesh, index: int) -> void:
    mesh.set_instance_transform(index, _seat(index, depth))

static func press(node: Node3D, index: int) -> void:
    if index < 0 or index > 8 or not node.is_inside_tree():
        return
    var caps := node.get_node_or_null("Caps") as MultiMeshInstance3D
    if not caps:
        return
    var key := StringName("spring_%d" % index)
    if caps.has_meta(key):
        var previous: Tween = caps.get_meta(key)
        if previous and previous.is_valid():
            previous.kill()
    var spring := caps.create_tween()
    caps.set_meta(key, spring)
    var move := _travel.bind(caps.multimesh, index)
    spring.tween_method(move, 0.0, 0.014, 0.069).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
    spring.tween_method(move, 0.014, 0.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
    spring.tween_callback(caps.remove_meta.bind(key))
