extends MeshInstance3D
## An opaque, unlit view of the native Wayland buffer, fitted to the face.
const NativeSurface := preload("res://desktop/monitor_surface.gd")

var _aperture: Vector2
var _quad := QuadMesh.new()
var _source := Rect2i()
var _video := StandardMaterial3D.new()


func setup(aperture: Vector2) -> void:
    _aperture = aperture
    name = "LiveBrowser"
    mesh = _quad
    _video.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _video.disable_fog = true
    _video.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
    _video.texture_repeat = false
    cast_shadow = SHADOW_CASTING_SETTING_OFF
    material_override = _video
    hide()


func present(info: Dictionary, texture: Texture2D) -> void:
    if texture == null or info.get("state") != "live":
        hide()
        _video.albedo_texture = null
        return
    var size_px := Vector2i(texture.get_size())
    var source := NativeSurface.source_rect(info, size_px)
    if source != _source:
        _source = source
        var size_m := Vector2(source.size)
        _quad.size = size_m * minf(_aperture.x / size_m.x, _aperture.y / size_m.y)
        var extent := size_m / Vector2(size_px)
        var offset := Vector2(source.position) / Vector2(size_px)
        _video.uv1_scale = Vector3(extent.x, extent.y, 1.)
        _video.uv1_offset = Vector3(offset.x, offset.y, 0.)
    if _video.albedo_texture != texture: _video.albedo_texture = texture
    show()
