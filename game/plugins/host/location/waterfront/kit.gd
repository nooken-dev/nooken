extends RefCounted
## Geometry is shared between the room, Builder ghosts and all six finishes.
## A lift has its own sliding leaves and a pair of illuminated floor indicators.
const Host := preload("res://features/objects/kit.gd")
const IDS := [
    "office_elevator", "office_reception", "office_desk", "office_chair",
    "office_conference", "office_kitchen", "office_coffee", "office_cooler",
    "office_toilet", "office_sink", "office_cabinet", "office_plant",
    "office_copier", "office_divider", "office_whiteboard", "office_supplies",
]
const ATTACHMENTS := {
    "office_elevator": ["Left", "Right", "First", "Second"],
    "office_divider": ["Glass"],
}
# The last six slots replace the host's keyboard dyes with Office finishes.
const EXTRA_DYES := ["abc4cb", "70ebcf", "ffdf83", "298763", "85c465", "7bc3da"]
const SHADE := 6
const INK := 10
# Green, terracotta, slate, plum, steel blue and walnut trim for the six finishes.
const TRIM_DYES := ["537b71", "986354", "687a92", "846d90", "5e8193", "9a724e"]
const COLUMNS := 8
const ROWS := 2
static var _root_names: Dictionary[String, StringName] = {}
static var _meshes := {}
static var _materials := {}
static var _glass: StandardMaterial3D
static var _portraits: Texture2D


static func _static_init() -> void:
    for kind: String in IDS:
        _root_names[kind] = StringName(kind.to_pascal_case())


static func material(style: int) -> ShaderMaterial:
    style = posmod(style, Host.DYES.size())
    if not _materials.has(style):
        var colors := PackedColorArray()
        var swatches: PackedStringArray = Host.DYES[style].split(" ").slice(0, 15)
        swatches.append_array(PackedStringArray(EXTRA_DYES))
        var trim := Color(TRIM_DYES[style]).srgb_to_linear()
        for slot in swatches.size():
            var dye := Color(swatches[slot]).srgb_to_linear()
            var luminance := dye.get_luminance()
            var gain := lerpf(2.94, 1., smoothstep(.019, .233, luminance))
            var finish_color := dye * Color(gain, gain, gain)
            var is_ink := slot == INK
            if is_ink or slot == SHADE:
                # Lift near-black frames and hardware while keeping the finish's bright accents.
                var amount := .82 * (1. - smoothstep(.035, .15, luminance))
                finish_color = finish_color.lerp(trim * (.72 if is_ink else 1.), amount)
            colors.append(finish_color)
        _materials[style] = Host.glaze(colors)
    return _materials[style]


# Each Blender library has one surface per rigid part. Extract the meshes
# once so an individual item never instantiates the rest of its collection.
static func mesh(library: String, key: String) -> ArrayMesh:
    if not _meshes.has(library):
        var source := load("res://plugins/host/location/waterfront/meshes/%s.glb" % library) as PackedScene
        var scene := source.instantiate()
        var parts: Dictionary[String, ArrayMesh] = {}
        for item: MeshInstance3D in scene.get_children():
            parts[String(item.name)] = item.mesh
        scene.free()
        _meshes[library] = parts
    return _meshes[library][key]


static func part(library: String, key: String, style: int) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = "Craft" if key in _root_names else key
    node.mesh = mesh(library, key)
    if key == "Glass":
        if not _glass:
            _glass = StandardMaterial3D.new()
            _glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
            _glass.albedo_color = Color("92dce938")
            _glass.roughness = .17
        node.material_override = _glass
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    else:
        node.material_override = material(style)
        # Match the host door's protection against MSAA extrapolation at bevels.
        node.set_instance_shader_parameter(&"underpaint_floor", .20)
        if key == "office_plant":
            node.set_instance_shader_parameter(&"first_leaf_dye",18)
    return node


static func make(kind: String, style := 0) -> Node3D:
    var root := Node3D.new()
    if kind not in _root_names:
        push_error("Unknown office furnishing " + kind)
        return root
    root.name = _root_names[kind]
    root.add_child(part("furnishings", kind, style))
    if kind in ATTACHMENTS:
        for key: String in ATTACHMENTS[kind]:
            root.add_child(part("furnishings", key, style))
    if kind == "office_elevator":
        set_floor(root, 1)
        set_open(root, 0.)
    return root


static func set_floor(node: Node3D, level: int) -> void:
    node.get_node("First").visible = level == 1
    node.get_node("Second").visible = level == 2


static func set_open(node: Node3D, amount: float) -> void:
    var offset := lerpf(.375, 1.12, clampf(amount, 0., 1.))
    node.get_node("Left").position.x = -offset
    node.get_node("Right").position.x = offset


static func icon(kind: String, style := 0) -> Texture2D:
    var slot := IDS.find(kind)
    if slot == -1: return null
    if not _portraits:
        _portraits = load("res://plugins/host/location/waterfront/miniatures.png")
    var cell := float(_portraits.get_width()) / COLUMNS
    var portrait := AtlasTexture.new()
    portrait.atlas = _portraits
    var row := floori(float(slot) / COLUMNS) + posmod(style, Host.DYES.size()) * ROWS
    portrait.region = Rect2(Vector2(slot % COLUMNS, row) * cell, Vector2.ONE * cell)
    portrait.filter_clip = true
    return portrait
