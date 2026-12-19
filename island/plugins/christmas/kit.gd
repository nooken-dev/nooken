extends RefCounted
## Saved models remain available even when their Builder collection is off.
const Pieces := preload("res://scenery/pieces.gd")
const SKIN := preload("res://plugins/christmas/christmas.gdshader")
const DEPTH := preload("res://plugins/christmas/depth.gdshader")
const SECTION := "Christmas"
const HOUSES := ["gingerbread_house", "winter_chalet"]
const WALL := ["holly_wreath", "light_garland"]
# Stable order for the portrait atlas. Keep older cells when adding pieces.
const IDS := [
    "christmas_tree", "gingerbread_house", "winter_chalet", "reindeer",
    "sleigh_sofa", "holly_chair", "yule_table", "snowflake_rug",
    "stocking_hearth", "holiday_gifts", "snowman", "winter_lantern",
    "holly_wreath", "light_garland", "tabletop_fir", "bauble_stand",
    "gingerbread", "cookie_plate", "holiday_cocoa", "candy_canes",
    "snow_globe", "toy_train", "midnight_clock", "new_year_stars",
]
const ARRANGEMENTS := ["christmas_square", "christmas_cocoa", "christmas_eve"]
const PORTRAITS := IDS + ARRANGEMENTS
const COLUMNS := 9
const ROWS := 3
const FINISHES := [
    ["116958", "D62E4A"], ["BB3440", "238573"], ["24518E", "65D7DF"],
    ["51753C", "F69F38"], ["553B78", "ED82A2"], ["D98827", "852E47"],
]
static var _meshes := {}
static var _paints := {}
static var _glass: SphereMesh
static var _animate := false
static var _hands := Vector2(.63, -.86)
static var _night := 0.
static var _depth: ShaderMaterial


static func set_time(value: float) -> void:
    _night = value
    for paint: ShaderMaterial in _paints.values():
        paint.set_shader_parameter("evening", value)


static func motion(enabled: bool, hands: Vector2) -> void:
    _animate = enabled
    _hands = hands
    for paint: ShaderMaterial in _paints.values():
        _pose(paint)
    if _depth: _pose(_depth)


static func _pose(paint: ShaderMaterial) -> void:
    paint.set_shader_parameter("animate", _animate)
    paint.set_shader_parameter("hands", _hands)


static func set_depth_pass(paint: ShaderMaterial) -> void:
    _depth = paint
    _pose(_depth)


static func _material(style: int) -> ShaderMaterial:
    style = posmod(style, FINISHES.size())
    if not _paints.has(style):
        var paint := ShaderMaterial.new()
        paint.shader = SKIN
        paint.set_shader_parameter("dye", Color(FINISHES[style][0]))
        paint.set_shader_parameter("ribbon", Color(FINISHES[style][1]))
        paint.set_shader_parameter("evening", _night)
        _pose(paint)
        _paints[style] = paint
    return _paints[style]


static func make(kind: String, style: int) -> MeshInstance3D:
    if not _meshes.has(kind):
        var scene := load("res://plugins/christmas/meshes/%s.glb" % kind) as PackedScene
        var root := scene.instantiate()
        var part := root as MeshInstance3D
        if not part: part = root.find_children("*", "MeshInstance3D", true, false).front()
        _meshes[kind] = part.mesh
        root.free()
    var model := MeshInstance3D.new()
    model.name = kind.to_pascal_case()
    model.mesh = _meshes[kind]
    model.material_override = _material(style)
    model.extra_cull_margin = 5.5 if kind == "new_year_stars" else .24
    if kind in HOUSES:
        model.set_meta(&"bay_entry", true)
        Pieces.add_chimney(model)
        Pieces.add_lamp(model, Vector3(0., 1.981, 2.571), .62, 2.914)
    elif kind == "winter_lantern":
        Pieces.add_lamp(model, Vector3(0., 2.04, 0.), 1.38, 4.66)
    elif kind == "stocking_hearth":
        Pieces.add_lamp(model, Vector3(0., .61, .53), 1.14, 2.82)
    elif kind == "snow_globe":
        _dome(model)
    return model


static func _dome(model: MeshInstance3D) -> void:
    if not _glass:
        var glass := StandardMaterial3D.new()
        glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        glass.albedo_color = Color("BCEAFF32")
        glass.roughness = .14
        glass.rim_enabled = true
        glass.rim = .86
        _glass = SphereMesh.new()
        _glass.radius = .222
        _glass.height = .444
        _glass.material = glass
    var dome := MeshInstance3D.new()
    dome.mesh = _glass
    dome.position.y = .308
    dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    model.add_child(dome)
