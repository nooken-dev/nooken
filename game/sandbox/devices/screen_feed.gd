extends MeshInstance3D
## An opaque, unlit view of the native Wayland buffer. The same fitted rectangle
## and client crop are used for pixels and pointer input.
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


func intersection(origin: Vector3, ray: Vector3) -> Variant:
    if ray.dot(global_basis.z) >= -.001: return null
    return Plane(global_basis.z, global_position).intersects_ray(origin, ray)


func pixel_at(world: Vector3, clamp_to_screen := false) -> Variant:
    if not visible or not _source.has_area(): return null
    var local := to_local(world)
    var uv := Vector2(local.x, -local.y) / _quad.size + Vector2(.5, .5)
    if not clamp_to_screen and not Rect2(0., 0., 1., 1.).has_point(uv): return null
    var pixel := Vector2i((uv * Vector2(_source.size)).floor())
    return _source.position + pixel.clamp(Vector2i.ZERO, _source.size - Vector2i.ONE)
