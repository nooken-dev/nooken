extends RefCounted
## The fitted faces share their idle print. Each placed prop can override it
## independently with live content, even after a style change or a rename.
const Kit := preload("res://features/objects/kit.gd")
const Cabinet := preload("res://features/archive/cabinet.gd")
const IDLE := preload("res://plugins/bundled/meetings/idle.gdshader")
const SURFACE := preload("res://assets/shaders/surface.gdshader")
const IDS := ["whiteboard", "meeting_tv", "conference_table", "meeting_banner", "handout", "slide_deck"]
const PORTRAITS := IDS + ["files_drawer"]
const KINDS := PORTRAITS
const CATALOG := "res://plugins/bundled/meetings/catalog.json"

# Local centre and usable dimensions in metres. The booklet opens toward +Z.
const SCREENS := {
    "whiteboard": [Vector3(0, 1.48, .073), Vector2(2.304, 1.296)],
    "meeting_tv": [Vector3(0, 1.352, .106), Vector2(2.208, 1.242)],
    "meeting_banner": [Vector3(0, 1.112, .034), Vector2(.88, 1.76)],
    "handout": [Vector3(.007, .025, 0), Vector2(.304, .228)],
}
static var _models := {}
static var _faces := {}
static var _deck: Mesh
static var _miniatures: Texture2D

static func portrait(kind: String, style: int, cell: int) -> Texture2D:
    if not _miniatures: _miniatures = load("res://plugins/bundled/meetings/miniatures.png")
    var tile := AtlasTexture.new()
    tile.atlas = _miniatures
    tile.region = Rect2(Vector2(PORTRAITS.find(kind), style) * cell, Vector2.ONE * cell)
    tile.filter_clip = true
    return tile

static func item_portrait(item: Dictionary) -> String:
    if item.kind == "pdf" and item.get("filename","").get_extension().to_lower() == "pptx":
        return "slide_deck"
    return ""

static func item_size(item: Dictionary, desc: Dictionary) -> Array:
    if item.kind != "meeting_banner" or not item.has("meeting"): return desc.size
    var stretch := banner_scale(item.meeting)
    return [desc.size[0] * stretch.x, desc.size[1], desc.size[2] * stretch.y]

static func update_model(node: Node3D, item: Dictionary) -> bool:
    if item.kind == "meeting_banner":
        resize_banner(node, item.get("meeting", {}))
    elif item_portrait(item) == "slide_deck":
        deck_cover(node)
    else:
        return false
    return true

static func banner_face(content: Dictionary) -> Vector2:
    return Vector2(content.get("width",.88),content.get("height",1.76))

static func banner_scale(content: Dictionary) -> Vector3:
    var ratio := banner_face(content) / Vector2(.88,1.76)
    return Vector3(ratio.x,ratio.y,1.)

static func resize_banner(node: Node3D, content: Dictionary) -> void:
    # Keep the root transform in metres for picking, attachments and previews.
    var stretch := banner_scale(content)
    for child in node.get_children():
        if not child is Node3D: continue
        if not child.has_meta(&"original"): child.set_meta(&"original",child.transform)
        var original: Transform3D = child.get_meta(&"original")
        child.transform = original.scaled(stretch)

static func deck_cover(node: Node3D) -> void:
    if not _deck:
        var binder := make("slide_deck")
        _deck = binder.get_node("Craft").mesh
        binder.free()
    node.get_node("Craft").mesh = _deck

static func make(kind: String, style := 0) -> Node3D:
    if kind == "files_drawer":
        var cabinet := Node3D.new()
        Cabinet.build(cabinet, style)
        return cabinet
    if kind not in IDS:
        return Node3D.new()
    if not _models.has(kind):
        _models[kind] = load("res://plugins/bundled/meetings/%s.glb" % kind)
    var model := (_models[kind] as PackedScene).instantiate() as Node3D
    Kit.set_style(model, style)
    if SCREENS.has(kind):
        var panel := MeshInstance3D.new()
        panel.name = "Screen"
        panel.mesh = _face(kind)
        panel.position = SCREENS[kind][0]
        if kind == "handout":
            panel.rotation.x = -PI / 2
        panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        model.add_child(panel)
    return model

static func _face(kind: String) -> QuadMesh:
    if not _faces.has(kind):
        var face := QuadMesh.new()
        face.size = SCREENS[kind][1]
        var print_material := ShaderMaterial.new()
        print_material.shader = IDLE
        print_material.set_shader_parameter("size_m", face.size)
        match kind:
            "whiteboard":
                print_material.set_shader_parameter("enamel", true)
            "meeting_tv":
                print_material.set_shader_parameter("display", true)
                print_material.set_shader_parameter("artwork", load("res://features/cinema/cove.png"))
            "meeting_banner":
                print_material.set_shader_parameter("blank", true)
            _:
                print_material.set_shader_parameter("artwork", load("res://features/cinema/regatta.png"))
        face.material = print_material
        _faces[kind] = face
    return _faces[kind]

static func display(node: Node3D, texture: Texture2D) -> void:
    if not is_instance_valid(node):
        return
    var panel := node.get_node_or_null("Screen") as MeshInstance3D
    if not panel:
        return
    if not texture or texture.get_width() <= 0 or texture.get_height() <= 0:
        panel.material_override = null
        return
    var material := panel.material_override as ShaderMaterial
    if not material or material.shader != SURFACE:
        material = ShaderMaterial.new()
        material.shader = SURFACE
        panel.material_override = material
    var tv: bool = panel.mesh == _faces.get("meeting_tv")
    var size: Vector2 = panel.mesh.size
    if panel.mesh == _faces.get("meeting_banner"):
        size *= Vector2(panel.scale.x,panel.scale.y)
    var client_top := float(texture.get_meta(&"windows_client", 0)) / texture.get_height()
    material.set_shader_parameter("artwork", texture)
    material.set_shader_parameter("windows_bgra", texture.has_meta(&"windows_client"))
    material.set_shader_parameter("client_top", client_top)
    material.set_shader_parameter("ratio", size.aspect() * (1. - client_top) / texture.get_size().aspect())
    material.set_shader_parameter("display", tv)
    material.set_shader_parameter("mat", Color("142d36") if tv else Color("fffefa"))
