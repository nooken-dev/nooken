extends RefCounted
## One shared wooden or woven frame, one independently printed surface.
## Nothing needs a per-frame script. Only the banner flexes, in the shader.
const IDS = ["crest_rug", "garden_flag", "studio_sign"]
const Design = preload("res://features/patterns/design.gd")
const Hardware = preload("res://features/interiors/interiors.gd")
const Objects = preload("res://features/objects/kit.gd")
const Weave = preload("res://features/patterns/weave.gdshader")
# The cut-outs are orthographic renders of the three actual 3D frames.
# Each pocket icon needs one 2D blit on a cache miss, no scene or viewport.
const POCKET_ATLAS = "res://features/patterns/frames.png"
const ICON = 192
const WINDOWS = [Rect2i(18,18,156,156), Rect2i(63,37,66,66), Rect2i(48,32,96,96)]
const ICON_LIMIT = 48
static var _atlas: Image
static var _icons := {}
static var _frames := {}
static var _panels := {}
static var _defaults := {}


static func _frame(kind: String) -> Mesh:
    if not _frames.has(kind):
        var scene := load("res://features/patterns/%s.glb" % kind) as PackedScene
        if not scene:
            return null
        var root := scene.instantiate()
        var source := root as MeshInstance3D
        if not source:
            source = root.find_children("*", "MeshInstance3D", true, false).front()
        _frames[kind] = source.mesh
        root.free()
    return _frames[kind]


static func _panel(kind: String) -> PlaneMesh:
    if not _panels.has(kind):
        var plane := PlaneMesh.new()
        plane.orientation = PlaneMesh.FACE_Y if kind == "crest_rug" else PlaneMesh.FACE_Z
        plane.size = Vector2.ONE * float([1.64, .864, .84][IDS.find(kind)])
        if kind == "garden_flag":
            plane.subdivide_width = 21
            plane.subdivide_depth = 13
        _panels[kind] = plane
    return _panels[kind]


static func sample(kind: String) -> Dictionary:
    return Design.Motifs.DESIGNS[[1, 0, 3][IDS.find(kind)]]


static func make(kind: String, style: int = 0) -> Node3D:
    var root := MeshInstance3D.new()
    if kind not in IDS:
        return root
    root.name = kind.to_pascal_case()
    root.set_meta("kind", kind)
    root.mesh = _frame(kind)
    var patch := MeshInstance3D.new()
    patch.name = "Weave"
    patch.mesh = _panel(kind)
    match kind:
        "garden_flag":
            patch.extra_cull_margin = .116
            patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
            patch.position = Vector3(0., 1.383, .024)
        "studio_sign":
            patch.rotation.x = -.116
            patch.position = Vector3(0., .876, .067) + patch.basis.z * .061
            patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _:
            patch.position = Vector3(0., .039, 0.)
            patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var print_material := ShaderMaterial.new()
    print_material.shader = Weave
    print_material.set_shader_parameter("piece", IDS.find(kind))
    patch.material_override = print_material
    root.add_child(patch)
    trim(root, style)
    update_model(null, root, {})
    return root


static func trim(root: MeshInstance3D, style: int) -> void:
    var tint := posmod(style, 6)
    root.material_override = Hardware._paint(tint)
    var panel: MeshInstance3D = root.get_node("Weave")
    var edging := Color(Objects.DYES[tint].split(" ")[5])
    panel.material_override.set_shader_parameter("edging", edging)


static func _mip_chain(image: Image) -> Image:
    var size := Design.N * 4
    image.resize(size, size, Image.INTERPOLATE_NEAREST)
    image.generate_mipmaps()
    return image


static func _imprint(node: Node3D, panel: MeshInstance3D, image: Image) -> void:
    var texture := node.get_meta("ink") as ImageTexture if node.has_meta("ink") else null
    if texture:
        texture.update(_mip_chain(image))
    else:
        texture = ImageTexture.create_from_image(_mip_chain(image))
        node.set_meta("ink", texture)
        panel.material_override.set_shader_parameter("embroidery", texture)


static func preview(node: Node3D, image: Image) -> void:
    _imprint(node, node.get_node("Weave"), image.duplicate())


static func update_model(_db, node: Node3D, item: Dictionary) -> void:
    var panel := node.get_node_or_null("Weave") as MeshInstance3D
    if not panel:
        return
    var value = item.get("pattern")
    if Design.valid(value):
        _imprint(node, panel, Design.picture(value))
    else:
        var kind: String = node.get_meta("kind")
        if not _defaults.has(kind):
            _defaults[kind] = ImageTexture.create_from_image(_mip_chain(Design.picture(sample(kind))))
        if node.has_meta("ink"):
            node.remove_meta("ink")
        panel.material_override.set_shader_parameter("embroidery", _defaults[kind])


static func pocket(item: Dictionary) -> Texture2D:
    var kind: int = IDS.find(item.get("kind"))
    if kind < 0 or not Design.valid(item.get("pattern")):
        return null
    var style := posmod(int(item.get("style",0)),6)
    var pattern: Dictionary = item.pattern
    var key: String = str(kind) + str(style) + pattern.palette + pattern.pixels
    if _icons.has(key):
        return _icons[key]
    if not _atlas:
        if not ResourceLoader.exists(POCKET_ATLAS):
            return null
        var resource := load(POCKET_ATLAS) as Texture2D
        if not resource:
            return null
        _atlas = resource.get_image()
        if not _atlas:
            return null
        if _atlas.is_compressed() and _atlas.decompress() != OK:
            _atlas = null
            return null
        _atlas.convert(Image.FORMAT_RGBA8)
    var panel: Rect2i = WINDOWS[kind]
    var img := _atlas.get_region(Rect2i(kind*ICON,style*ICON,ICON,ICON))
    var print_layer := Design.picture(pattern)
    print_layer.convert(Image.FORMAT_RGBA8)
    print_layer.resize(panel.size.x,panel.size.y,Image.INTERPOLATE_NEAREST)
    img.blit_rect(print_layer, Rect2i(Vector2i.ZERO,panel.size),panel.position)
    img.generate_mipmaps()
    var tex := ImageTexture.create_from_image(img)
    if _icons.size() >= ICON_LIMIT:
        _icons.erase(_icons.keys().front())
    _icons[key] = tex
    return tex
