extends RefCounted
## A wall cinema centered on its back-to-front axis like a wall frame.
## Front is +Z. Overall bounds are 1.740 × 1.100 × 0.096 m in XYZ order.

const FRAME := preload("res://features/cinema/frame.gdshader")
const PAPER := preload("res://features/cinema/paper.gdshader")
const SIZE := Vector2(1.568, .882)
const CENTER := Vector3(0., .574, .040)
const TITLES := ["cove", "regatta", "beacon", "blossom", "stillwater", "harvest"]
# Stain, reveal, brass, mount board, gasket, woven speaker, pilot and inlay.
const COLORS := [
    "BC7139 308780 F9C05A FFF0CF 322339 5C4944 70E8C4 FFD581",
    "BC5540 803746 FFB171 FFE4CF 391C35 753D44 FFD699 FFCE97",
    "293452 535178 F5C375 353852 14132C 44435A 77E9FF FFF0A0",
    "F2D7BF B76381 E68D62 FDF6DA 513044 956578 C9FFCE AD5C49",
    "32637B 21465F B0D6E0 D8F5F1 18233C 3C5F72 8FF5EC D6F4F4",
    "D59739 3E7C55 F5CD76 FFF7D0 362522 655439 91FFA3 8A5227",
]

static var _carving: Mesh
static var _paints := {}
static var _prints := {}


static func _frame() -> Mesh:
    if not _carving:
        var scene := (load("res://features/cinema/frame.glb") as PackedScene).instantiate()
        var model := scene as MeshInstance3D
        if not model:
            model = scene.find_children("*", "MeshInstance3D", true, false).front()
        _carving = model.mesh
        scene.free()
    return _carving


static func _paint(style: int) -> ShaderMaterial:
    if not _paints.has(style):
        var dyes := PackedColorArray()
        for color in COLORS[style].split(" "):
            dyes.append(Color(color).srgb_to_linear())
        var paint := ShaderMaterial.new()
        paint.shader = FRAME
        paint.set_shader_parameter("dyes", dyes)
        _paints[style] = paint
    return _paints[style]


static func _print(style: int) -> QuadMesh:
    if not _prints.has(style):
        var paper := ShaderMaterial.new()
        paper.shader = PAPER
        paper.set_shader_parameter("artwork", load("res://features/cinema/%s.png" % TITLES[style]))
        var quad := QuadMesh.new()
        quad.size = SIZE
        quad.material = paper
        _prints[style] = quad
    return _prints[style]


static func make(style: int = 0) -> Node3D:
    style = posmod(style, TITLES.size())
    var unit := Node3D.new()
    unit.name = "Cinema"
    var frame := MeshInstance3D.new()
    frame.name = "Carving"
    frame.mesh = _frame()
    frame.material_override = _paint(style)
    unit.add_child(frame)
    # The idle print belongs to the shared mesh. Playback overrides only
    # this panel's material, so Props.screen(unit, null) restores the art.
    var panel := MeshInstance3D.new()
    panel.name = "Screen"
    panel.mesh = _print(style)
    panel.position = CENTER
    panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    unit.add_child(panel)
    return unit
