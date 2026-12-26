extends RefCounted
## One mesh per prop, six shared palette materials. +Y up, +Z faces the player.
## The water, fish, wind, petals and mill sails move entirely on the GPU.
const Config := preload("res://config/game_config.gd")
const IDS: Array = [
    "koi_pond", "cherry_tree", "rose_arch", "garden_bench",
    "parasol", "hedge", "tulips", "sunflowers", "stepping_stones",
    "picnic", "stone_lantern", "windmill"
]
const SKIN = preload("res://features/garden/garden.gdshader")
const CONTACT = preload("res://world/scenery/contact.gdshader")
const DYES := ["dye", "trim", "bloom", "sakura", "sunpetal", "paving"]
const PALETTES := [
    ["22978d", "955531", "ff8190", "ffb4c7", "ffbc2d", "c6cbd2", Vector3(1., 1., 1.)],
    ["e96543", "307575", "fff3cd", "ffebde", "ff8744", "e2baa5", Vector3(.84, .96, 1.16)],
    ["437db6", "b26637", "ff7750", "ff885e", "ffdc69", "97afc5", Vector3(1.18, 1.05, .87)],
    ["66943d", "f3ce8b", "ffaece", "fce0f3", "fff1ce", "b0c692", Vector3(.81, .93, .94)],
    ["9469b7", "455e83", "c198fd", "d89fff", "f4789e", "b3a2b7", Vector3(.96, .89, 1.24)],
    ["efa734", "df6539", "ffcc3b", "ffd677", "ef7b25", "e4c08a", Vector3(1.29, 1.04, .77)]
]
const SHADOWS := {
    "koi_pond": Vector2(2.08, 1.68), "cherry_tree": Vector2(.901, .757),
    "garden_bench": Vector2(1.24, .568), "parasol": Vector2(.473, .438),
    "hedge": Vector2(1.29, .428), "tulips": Vector2(.445, .421),
    "sunflowers": Vector2(.537, .453), "stone_lantern": Vector2(.492, .442),
    "windmill": Vector2(1.017, .998)
}
static var _meshes := {}
static var _palettes := {}
static var _plane: PlaneMesh
static var _lamps: Array[WeakRef] = []
static var _limit := 32
static var _time := 0.
static var _region := 0


static func _mesh(kind: String) -> Mesh:
    if not _meshes.has(kind):
        var scene := load("res://features/garden/%s.glb" % kind) as PackedScene
        if scene == null:
            return null
        var root := scene.instantiate()
        var shape := root as MeshInstance3D
        if not shape:
            shape = root.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
        _meshes[kind] = shape.mesh
        root.free()
    return _meshes[kind]


static func _material(style: int) -> ShaderMaterial:
    style = posmod(style, PALETTES.size())
    if not _palettes.has(style):
        var skin := ShaderMaterial.new()
        skin.shader = SKIN
        skin.set_shader_parameter("strokes", preload("res://world/scenery/strokes.res"))
        var row: Array = PALETTES[style]
        for i in DYES.size():
            skin.set_shader_parameter(DYES[i], Color(row[i]))
        skin.set_shader_parameter("foliage", row.back())
        skin.set_shader_parameter("island_time", _time)
        skin.set_shader_parameter("region_id", _region)
        _configure_material(skin)
        _palettes[style] = skin
    return _palettes[style]


static func _configure_material(skin: ShaderMaterial) -> void:
    skin.set_shader_parameter("pond_speed",Config.number("world.garden","pond_surface_speed",1.,0.,4.))


static func configure() -> void:
    for skin: ShaderMaterial in _palettes.values():
        _configure_material(skin)
    _refresh()


static func set_region(value: int) -> void:
    _region = value
    for mat: ShaderMaterial in _palettes.values():
        mat.set_shader_parameter("region_id", value)


static func make(kind: String, style: int = 0) -> Node3D:
    var node := MeshInstance3D.new()
    if kind not in IDS:
        push_error("Unknown garden prop " + kind)
        return node
    node.name = kind.to_pascal_case()
    node.mesh = _mesh(kind)
    node.material_override = _material(style)
    if kind in ["hedge","cherry_tree"]:
        node.set_instance_shader_parameter("canopy", 3. if kind=="cherry_tree" else 1.)
    node.extra_cull_margin = .35 if kind == "cherry_tree" else .136
    if SHADOWS.has(kind):
        _shade(node, SHADOWS[kind])
    if kind == "rose_arch":
        node.lod_bias = 3.
        var feet := Node3D.new()
        feet.name = "Contact"
        node.add_child(feet)
        for side in [-.849, .849]:
            _shade(feet, Vector2(.226, .201), side)
    if kind == "stone_lantern":
        var glow := OmniLight3D.new()
        glow.name = "Light"
        glow.position.y = .962
        glow.omni_attenuation = 1.09
        node.add_child(glow)
        if _lamps.size() >= _limit:
            _refresh()
        _lamps.append(weakref(glow))
        _lamp(glow, _time)
    return node


static func _shade(root: Node3D, size: Vector2, offset: float = 0.) -> void:
    if not _plane:
        _plane = PlaneMesh.new()
        var shadow := ShaderMaterial.new()
        shadow.shader = CONTACT
        _plane.material = shadow
    var stamp := MeshInstance3D.new()
    stamp.name = "Contact"
    stamp.mesh = _plane
    stamp.position = Vector3(offset, .006, .0)
    stamp.scale = Vector3(size.x, 1., size.y)
    stamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    root.add_child(stamp)


static func _lamp(glow: OmniLight3D, value: float) -> void:
    glow.visible = value > .035
    glow.light_color = Config.color("world.garden","lantern_color",Color("ffae65"))
    glow.omni_range = Config.number("world.garden","lantern_radius",2.846,.1,12.)
    glow.light_energy = Config.number("world.garden","lantern_energy",.88,0.,5.) * value


static func _refresh() -> void:
    for i in range(_lamps.size() - 1, -1, -1):
        var light := _lamps[i].get_ref() as OmniLight3D
        if light:
            var own: float = light.get_meta("personal_time", -1.)
            _lamp(light, own if own >= 0. else _time)
        else:
            _lamps.remove_at(i)
    _limit = _lamps.size() + 32


## Normal island lighting. Includes any new instances made after nightfall.
static func set_time(amount: float) -> void:
    _time = clampf(amount, 0., 1.)
    for skin: ShaderMaterial in _palettes.values():
        skin.set_shader_parameter("island_time", _time)
    _refresh()


## Optional independent lighting for a preview. Pass -1 to follow the island.
static func night(node: Node3D, amount: float) -> void:
    if not is_instance_valid(node) or not node is MeshInstance3D:
        return
    var value := -1. if amount < 0. else clampf(amount, 0., 1.)
    node.set_instance_shader_parameter("personal_time", value)
    var glow := node.get_node_or_null("Light") as OmniLight3D
    if glow:
        glow.set_meta("personal_time", value)
        _lamp(glow, _time if value < 0. else value)

