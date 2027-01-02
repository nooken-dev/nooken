extends Node3D
## A second view of the live surface. The browser owns the texture and playback.
const APERTURE := Vector2(4.96, 2.79)
const BOTTOM := 2.77
const GLOW_HEIGHT := .56

var plane := MeshInstance3D.new()
var _screen := QuadMesh.new()
var _video := ShaderMaterial.new()
var _glow := QuadMesh.new()
var _light := ShaderMaterial.new()
var _crop := Rect2()
var _power := -1.


func _init() -> void:
    name = "StageVideo"
    _video.shader = preload("res://sandbox/band/stage_video.gdshader")
    _mount(plane, "VideoPlane", _screen, _video)
    _light.shader = preload("res://sandbox/band/stage_glow.gdshader")
    var strip := MeshInstance3D.new()
    _mount(strip, "EdgeLight", _glow, _light)
    strip.position = Vector3(0., BOTTOM - GLOW_HEIGHT * .25, .002)
    hide()


func _mount(node: MeshInstance3D, label: String, mesh: Mesh, material: Material) -> void:
    node.name = label
    node.mesh = mesh
    node.material_override = material
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(node)


func present(texture: Texture2D, crop: Rect2, projection: float) -> void:
    if not texture or projection <= 0. or not crop.is_finite() or not crop.has_area():
        clear()
        return
    var pixels := texture.get_size() * crop.size
    if pixels.x < 1. or pixels.y < 1. or not Rect2(Vector2.ZERO, Vector2.ONE).encloses(crop):
        clear()
        return
    var size := pixels * minf(APERTURE.x / pixels.x, APERTURE.y / pixels.y)
    if not _screen.size.is_equal_approx(size):
        _screen.size = size
        plane.position.y = BOTTOM + size.y * .5
        _glow.size = Vector2(size.x, GLOW_HEIGHT)
    if _video.get_shader_parameter(&"frame") != texture:
        _video.set_shader_parameter(&"frame", texture)
    if crop != _crop:
        _crop = crop
        _video.set_shader_parameter(&"crop", Vector4(crop.position.x, crop.position.y, crop.size.x, crop.size.y))
    if _power != projection:
        _power = projection
        _video.set_shader_parameter(&"projection", projection)
        _light.set_shader_parameter(&"projection", projection)
    show()


func clear() -> void:
    hide()
    _video.set_shader_parameter(&"frame", null)
