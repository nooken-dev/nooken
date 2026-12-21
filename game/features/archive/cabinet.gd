extends RefCounted
## The ticket cabinet is a single surface. No processing, scripts or physics
## bodies are attached to a built item. Only the selected drawer moves.

const KIT := preload("res://features/objects/kit.gd")
const FINISH := preload("res://features/archive/cabinet.gdshader")
const DURATION := 1.46
static var _mesh: Mesh
static var _paints: Dictionary = {}


static func _body() -> Mesh:
    if _mesh == null:
        var resource := load("res://features/archive/cabinet.glb") as PackedScene
        var scene := resource.instantiate()
        var model := scene as MeshInstance3D
        if not model:
            model = scene.find_children("*", "MeshInstance3D", true, false).front()
        _mesh = model.mesh
        scene.free()
    return _mesh


static func _paint(style: int) -> Material:
    style = posmod(style, KIT.DYES.size())
    if not _paints.has(style):
        var paint := ShaderMaterial.new()
        var dyes := PackedColorArray()
        for ink: String in KIT.DYES[style].split(" "):
            dyes.append(Color(ink).srgb_to_linear())
        paint.shader = FINISH
        paint.set_shader_parameter("dyes", dyes)
        _paints[style] = paint
    return _paints[style]


static func build(root: Node3D, style: int = 0) -> void:
    var body := root.get_node_or_null("IndexCabinet") as MeshInstance3D
    if not body:
        body = MeshInstance3D.new()
        body.name = "IndexCabinet"
        body.mesh = _body()
        body.extra_cull_margin = .255
        root.add_child(body)
    body.material_override = _paint(style)


static func file(root: Node3D) -> void:
    var body := root.get_node_or_null("IndexCabinet") as MeshInstance3D
    if not body or not body.is_inside_tree() or body.has_meta(&"gliding"):
        return
    var index := int(body.get_meta(&"next_drawer", 1))
    body.set_meta(&"next_drawer", index % 6 + 1)
    body.set_meta(&"gliding", true)
    var slide := body.create_tween()
    slide.tween_method(_pose.bind(body, index), 0., DURATION, DURATION)
    slide.tween_callback(body.remove_meta.bind(&"gliding"))


static func _pose(t: float, body: MeshInstance3D, index: int) -> void:
    # First clear the overhanging lip. The tab peeks and settles before the
    # runners glide home. Both the handle and the card have a soft overshoot.
    var drawer := smoothstep(.04,.395,t) - smoothstep(1.06,1.445,t)
    var card := smoothstep(.307,.572,t) - smoothstep(.84,1.024,t)
    card += .074 * (smoothstep(.424,.542,t) - smoothstep(.542,.667,t))
    var pull := smoothstep(0.,.174,t) - smoothstep(.48,.776,t)
    pull += .38 * (smoothstep(1.078,1.28,t) - smoothstep(1.28,1.45,t))
    var pose := Vector4(index, drawer, card, pull) if t < DURATION else Vector4.ZERO
    body.set_instance_shader_parameter(&"filing", pose)

