extends Node3D
## Local +Z faces the user. Both views sample the same native pixel region.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const SIZE := Vector2(3.2, 1.8)
const RIM := .038
const BACK_RIM := .017
const MIN_SCALE := .18
const MAX_SCALE := 4.
const PIXELS_PER_METRE := 222.
const MAX_TILT_DEGREES := 20.
const MAX_TILT := deg_to_rad(MAX_TILT_DEGREES)
const FINISHES := ["43b6a4", "f58c64", "68a1d9", "d6a0c4", "f5b853"]
signal case_deferred(screen)

var id: int
var area: String
var pixels := Vector2i.ZERO
var region := Rect2i()
var aperture := SIZE
var content := SIZE
# Matching frames fit the client. Previously reshaped frames keep their fill.
var frame := Vector2.ZERO
var stretch_content := false
var placed := false
var flat_size := Vector2.ZERO
var preview := false
var recalled_at: Vector3:
    get: return _surface.recalled_at()
    set(value): _surface.recall(value)
# Dropped into the world: it stands where it was put, headset or not.
var dropped := false
# A plugin screen (a board, projector or display) shows this window
# instead: its name. The window then has no frame of its own in the world.
var hosted := ""
var _visual := Node3D.new()
var foreground := false
var shell := MeshInstance3D.new()
var _enamel := ShaderMaterial.new()
var _back_size: Vector2
var _bevel: Color
var _case_pending := false
var _window_icon: Callable
var _logo_app := ""
var _logo_revision := -1
var panel := MeshInstance3D.new()
var video := StandardMaterial3D.new()
var state := ""
var _calculator := false
var _dpi := 96.
# The island also warms the case shader in the desktop-free public trial.
var _surface:
    get:
        if not _surface: _surface = ClassDB.instantiate(&"NookenMonitorSurface")
        return _surface

# Godot's YXZ order turns around world up, then tilts around the screen's
# own horizontal edge. Old free-rotation layouts can contain a third angle.
static func upright_angles(axes: Basis) -> Vector3:
    return ClassDB.class_call_static(&"NookenMonitorSurface", &"upright_angles", axes)

func setup(slot: int, room: String, window_icon: Callable) -> void:
    id = slot
    area = room
    _window_icon = window_icon
    name = "Screen%d" % (id + 1)
    add_child(_visual)
    _visual.add_child(shell)
    _visual.add_child(panel)
    shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _enamel.shader = preload("res://desktop/monitor_case.gdshader")
    shell.material_override = _enamel
    # Native text must stay pin-sharp: the island's depth of field keeps this screen in focus.
    panel.add_to_group("sharp_screens")
    panel.name = "Client"
    panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    panel.mesh = QuadMesh.new()
    # Opaque RGB, no glass, lights or reflections across native text.
    video.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    video.disable_fog = true
    video.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
    video.texture_repeat = false
    panel.material_override = video
    panel.hide()
    visibility_changed.connect(finish_case)
    # Showing a detached screen does not emit visibility_changed.
    tree_entered.connect(finish_case)
    _resize_case()
    panel.mesh.size = content

func warm(image: Texture2D) -> void:
    video.albedo_texture = image
    panel.show()

# Scale the visuals about the eye to preserve every projected pixel and
# relative depth while keeping scenery out of the layout. The physical
# transform, saved pose and pointer mapping stay in the original plane.
func project_view(camera: Camera3D, arranging: bool) -> void:
    var pose = _surface.projection(global_transform, camera.global_transform, camera.near, arranging)
    if pose != null:
        if _visual.transform != pose: _visual.transform = pose
    elif foreground:
        _visual.transform = Transform3D.IDENTITY
    foreground = pose != null

func present(info: Dictionary, image: Texture2D) -> void:
    state = info.get("state", "")
    var empty := state in ["", "closed", "error"]
    if empty:
        image = null
    if empty or preview:
        if _logo_app: _update_logo({})
    elif visible:
        _update_logo(info)
    var size := Vector2i.ZERO
    if image:
        size = Vector2i(info.get("width", 0), info.get("height", 0))
        if size.x <= 0 or size.y <= 0:
            image = null
            size = Vector2i.ZERO
    if video.albedo_texture != image:
        video.albedo_texture = image
    panel.visible = not preview and image != null
    var calculator: bool = info.get("calculator", false)
    var dpi := float(info.get("dpi", 96)) if calculator else 96.
    if pixels == size and _calculator == calculator and _dpi == dpi: return
    _calculator = calculator
    _dpi = dpi
    var crop := source_rect(info, size)
    if pixels != size or region != crop:
        pixels = size
        region = crop
        if pixels != Vector2i.ZERO:
            var extent := Vector2(region.size) / Vector2(pixels)
            var offset := Vector2(region.position) / Vector2(pixels)
            video.uv1_scale = Vector3(extent.x, extent.y, 1.)
            video.uv1_offset = Vector3(offset.x, offset.y, 0.)
        _fit()

# Resolve once per app or catalog refresh. A stream of new frames, titles or
# resizes must never reload the icon or put any client pixels on the back.
func _update_logo(info: Dictionary) -> void:
    var key: String = info.get("kind", "")
    if key.is_empty(): key = info.get("exe", "")
    if key == _logo_app and _logo_revision == Apps.revision: return
    _logo_app = key
    _logo_revision = Apps.revision
    var icon: Texture2D = _window_icon.call(info) if key else null
    var rect := Vector4.ZERO
    if icon:
        var size := icon.get_size()
        _enamel.set_shader_parameter("logo_scale", Vector2.ONE * maxf(size.x, size.y) / size)
        rect = Vector4(0., 0., 1., 1.)
        if icon is AtlasTexture:
            var atlas_size: Vector2 = icon.atlas.get_size()
            var offset: Vector2 = icon.region.position / atlas_size
            var extent: Vector2 = icon.region.size / atlas_size
            rect = Vector4(offset.x, offset.y, extent.x, extent.y)
            icon = icon.atlas
    _enamel.set_shader_parameter("logo", icon)
    _enamel.set_shader_parameter("logo_rect", rect)

static func source_rect(info: Dictionary, full: Vector2i) -> Rect2i:
    return ClassDB.class_call_static(&"NookenMonitorSurface", &"source_rect", full,
        info.get("calculator", false), float(info.get("dpi", 96)))

func set_frame(extent: Vector2, stretch := false) -> void:
    if frame == extent and stretch_content == stretch: return
    frame = extent
    stretch_content = stretch
    _fit()

func limited_scale(original: float, factor: float) -> float:
    return _surface.limited_scale(stretch_content, original, factor)

func size_label() -> String:
    if not stretch_content: return "%d%%" % roundi(scale.x * 100.)
    var size := aperture * Vector2(global_basis.x.length(), global_basis.y.length())
    return "%.2f × %.2f m" % [size.x, size.y]

func _fit() -> void:
    var size: Vector2 = _surface.fit(region, frame, stretch_content)
    if size != aperture:
        aperture = size
        _resize_case()
    content = _surface.content()
    panel.mesh.size = content

# Keep the fitted geometry and the palette from this resize. Only the molded
# mesh can wait, and the initial case must be ready for the startup draw.
func _resize_case() -> void:
    _back_size = aperture + 2. * Vector2.ONE * BACK_RIM
    _enamel.set_shader_parameter("back_aspect", _back_size / minf(_back_size.x, _back_size.y))
    _bevel = U.color(U.PAPER)
    if _case_pending: return
    _case_pending = true
    if visible or not shell.mesh or not is_inside_tree(): finish_case()
    else: case_deferred.emit(self)

func finish_case() -> void:
    if _case_pending:
        _case_pending = false
        shell.mesh = _case_mesh()

func point_for(pixel: Vector2) -> Vector3:
    return to_global(_surface.local_point(pixel))

func consider(picker) -> void:
    picker.consider(id, _surface, global_transform, foreground)

func ray(origin: Vector3, direction: Vector3, drag := false, two_sided := false) -> Dictionary:
    return _surface.ray(id, global_transform, origin, direction, drag, two_sided)

# Build a molded rim in one draw call. Each rounded contour traces the same
# seam, from the back of the enamel case to the recessed charcoal screen mat.
func _case_mesh() -> ArrayMesh:
    var color := Color(FINISHES[id % FINISHES.size()])
    var ink := Color("182c33")
    var rings := [
        [BACK_RIM, -.079, color.darkened(.31)], [.029, -.072, color.darkened(.15)],
        [RIM, -.057, color], [RIM, -.036, color],
        [.035, -.022, color.lightened(.13)], [.029, -.010, _bevel],
        [.013, -.010, _bevel], [.010, -.014, ink], [.006, -.015, ink]
    ]
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var linear := RenderingServer.get_current_rendering_method() != "gl_compatibility"
    var last := PackedVector3Array()
    for i in rings.size():
        var r: float = rings[i][0]
        var z: float = rings[i][1]
        var points := PackedVector3Array()
        for corner in 4:
            var center := Vector2(1 if corner in [0, 3] else -1, 1 if corner < 2 else -1) * (aperture * .5 - Vector2(.014, .014))
            for n in 9:
                var p := center + Vector2.from_angle((corner + n / 8.) * PI * .5) * (r + .014)
                points.append(Vector3(p.x, p.y, z))
        var tint: Color = rings[i][2]
        tool.set_color(tint.srgb_to_linear() if linear else tint)
        # Keep the curved rim's normals out of the flat rear panel.
        tool.set_smooth_group(1 if i == 0 else 0)
        tool.set_uv(Vector2(-1., -1.))
        for j in points.size():
            var k := (j + 1) % points.size()
            if i == 0:
                # The rear is seen along +Z, so right is local -X.
                for point: Vector3 in [Vector3(0., 0., z), points[j], points[k]]:
                    tool.set_uv(Vector2(.5, .5) - Vector2(point.x, point.y) / _back_size)
                    tool.add_vertex(point)
            else:
                tool.add_vertex(last[j])
                tool.add_vertex(points[j])
                tool.add_vertex(points[k])
                tool.add_vertex(last[j])
                tool.add_vertex(points[k])
                tool.add_vertex(last[k])
            if i == rings.size() - 1:
                tool.add_vertex(Vector3(0., 0., z))
                tool.add_vertex(points[k])
                tool.add_vertex(points[j])
        last = points
    tool.generate_normals()
    tool.index()
    return tool.commit()
