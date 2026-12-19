extends Node3D
## Local +Z faces the user. Both views sample the same native pixel region.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const SIZE := Vector2(3.2, 1.8)
const RIM := .038
const MIN_SCALE := .18
const MAX_SCALE := 4.
const PIXELS_PER_METRE := 222.
const CLIENT_LIMIT := Vector2(8192, 4320)
const MAX_TILT_DEGREES := 20.
const MAX_TILT := deg_to_rad(MAX_TILT_DEGREES)
const FINISHES := ["43b6a4", "f58c64", "68a1d9", "d6a0c4", "f5b853"]

var id: int
var area: String
var pixels := Vector2i.ZERO
var region := Rect2i()
var aperture := SIZE
var content := SIZE
# A matching frame fits the client's original aspect. A manually resized
# frame fills the aperture and keeps a stable pixel density across drags.
var frame := Vector2.ZERO
var frame_density := 0.
var requested_size := Vector2i.ZERO
var placed := false
var flat_size := Vector2.ZERO
var preview := false
var recalled_at := Vector3.INF
var _visual := Node3D.new()
var foreground := false
var shell := MeshInstance3D.new()
var _enamel := ShaderMaterial.new()
var _window_icon: Callable
var _logo_app := ""
var _logo_revision := -1
var panel := MeshInstance3D.new()
var light := MeshInstance3D.new()
var number := Label3D.new()
var video := StandardMaterial3D.new()
var status := StandardMaterial3D.new()
var state := ""

# Godot's YXZ order turns around world up, then tilts around the screen's
# own horizontal edge. Old free-rotation layouts can contain a third angle.
static func upright_angles(axes: Basis) -> Vector3:
    var angles := axes.orthonormalized().get_euler()
    return Vector3(clampf(angles.x, -MAX_TILT, MAX_TILT), angles.y, 0.)

func setup(slot: int, room: String, window_icon: Callable) -> void:
    id = slot
    area = room
    _window_icon = window_icon
    name = "Screen%d" % (id + 1)
    add_child(_visual)
    _visual.add_child(shell)
    _visual.add_child(panel)
    _visual.add_child(number)
    _visual.add_child(light)
    shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _enamel.shader = preload("res://desktop/monitor_case.gdshader")
    shell.material_override = _enamel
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
    number.font = U.font(960)
    number.text = "%02d" % (id + 1)
    number.font_size = 54
    number.pixel_size = .00039
    number.modulate = U.DARK
    number.outline_size = 0
    number.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var led := SphereMesh.new()
    led.radius = .006
    led.height = .012
    led.radial_segments = 14
    led.rings = 6
    light.mesh = led
    light.material_override = status
    status.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    status.albedo_color = U.SOFT
    _fit()

# Scale the visuals about the eye to preserve every projected pixel and
# relative depth while keeping scenery out of the layout. The physical
# transform, saved pose and pointer mapping stay in the original plane.
func project_view(camera: Camera3D, arranging: bool) -> void:
    var eye := camera.global_position
    if not arranging and recalled_at != Vector3.INF and eye.distance_squared_to(recalled_at) > .04:
        recalled_at = Vector3.INF
    var front := arranging or recalled_at != Vector3.INF
    if front:
        var ratio := clampf(camera.near * 3. / maxf(.01, -camera.to_local(global_position).z), .09, 1.)
        var pose := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * ratio), to_local(eye) * (1. - ratio))
        if _visual.transform != pose: _visual.transform = pose
    elif foreground:
        _visual.transform = Transform3D.IDENTITY
    foreground = front

func present(info: Dictionary, image: Texture2D) -> void:
    var next: String = info.get("state", "")
    if state != next:
        state = next
        match state:
            "live": status.albedo_color = Color("15e196")
            "error", "closed": status.albedo_color = U.CORAL
            "starting", "paused", "minimized": status.albedo_color = U.SUN
            _: status.albedo_color = U.SOFT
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
    # Modern Calculator draws a draggable caption *inside* the captured client.
    # Keep its toolbar. Other apps may use that space for tabs or menus.
    var rect := Rect2i(Vector2i.ZERO, full)
    if info.get("calculator", false):
        var caption := roundi(32. * float(info.get("dpi", 96)) / 96.)
        if full.y > caption + 100 and full.x >= 120:
            rect = rect.grow_individual(-3, -caption, -3, -3)
    return rect

func set_frame(extent: Vector2, density := 0.) -> void:
    if frame == extent and frame_density == density: return
    frame = extent
    frame_density = density
    _fit()

func frame_pixels() -> Vector2i:
    var border := Vector2(pixels - region.size)
    var limit := (CLIENT_LIMIT - border) / aperture
    var density := minf(frame_density, minf(limit.x, limit.y))
    return Vector2i((aperture * density + border).round().max(Vector2(64, 64)))

func size_label() -> String:
    if frame_density == 0.: return "%d%%" % roundi(scale.x * 100.)
    var size := aperture * Vector2(global_basis.x.length(), global_basis.y.length())
    return "%.2f × %.2f m" % [size.x, size.y]

func _fit() -> void:
    var source := Vector2(region.size) if region.has_area() else SIZE
    var aspect := source.aspect()
    var size := Vector2(aspect, 1.) * minf(SIZE.x / aspect, SIZE.y)
    if frame != Vector2.ZERO: size = frame
    if not shell.mesh or not size.is_equal_approx(aperture):
        aperture = size
        shell.mesh = _case_mesh()
        number.position = Vector3(-size.x * .5 + .031, -size.y * .5 - .022, -.003)
        light.position = Vector3(size.x * .5 - .024, number.position.y, -.003)
    content = aperture if frame_density > 0. else Vector2(aspect, 1.) * minf(aperture.x / aspect, aperture.y)
    panel.mesh.size = content

func ray(origin: Vector3, direction: Vector3, drag := false, two_sided := false) -> Dictionary:
    var inv := global_transform.affine_inverse()
    var eye := inv * origin
    var local := inv.basis * direction
    if eye.z < 0. and not two_sided: return {}
    if absf(local.z) < .00001 or eye.z * local.z >= 0.:
        return _rim_hit(eye, local) if two_sided and not drag else {}
    # Keep the unnormalized local vector so t stays in world units, including
    # under scaled parents. The top row of the captured client is UV.y = 0.
    var t := -eye.z / local.z
    var hit := eye + local * t
    var xy := Vector2(hit.x, -hit.y)
    var bounds := Rect2(-aperture * .5, aperture).grow(RIM)
    if not drag and not bounds.has_point(xy):
        return _rim_hit(eye, local) if two_sided else {}
    if eye.z < 0.: return _case_hit(t)
    var uv := xy / content + Vector2(.5, .5)
    var inside := Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv)
    var pixel := Vector2i(-1, -1)
    if pixels != Vector2i.ZERO and (inside or drag):
        pixel = region.position + Vector2i((uv * Vector2(region.size)).floor()).clamp(Vector2i.ZERO, region.size - Vector2i.ONE)
    return {"id":id, "distance":t, "uv":uv, "pixel":pixel, "inside":inside}

# Even edge-on, the case can be grabbed and turned back. The rear and
# rim are layout targets only and never provide a native app pixel.
func _rim_hit(eye: Vector3, local: Vector3) -> Dictionary:
    var half := aperture * .5 + Vector2.ONE * RIM
    var bounds := AABB(Vector3(-half.x, -half.y, -.079), Vector3(half.x * 2., half.y * 2., 0.079))
    var hit = bounds.intersects_ray(eye, local)
    if hit == null: return {}
    return _case_hit(eye.distance_to(hit) / local.length())

func _case_hit(distance: float) -> Dictionary:
    return {"id":id, "distance":distance, "uv":Vector2.ZERO, "pixel":Vector2i(-1,-1), "inside":false, "case":true}

# Build a molded rim in one draw call. Each rounded contour traces the same
# seam, from the back of the enamel case to the recessed charcoal screen mat.
func _case_mesh() -> ArrayMesh:
    var color := Color(FINISHES[id % FINISHES.size()])
    var ink := Color("182c33")
    var rings := [
        [.017, -.079, color.darkened(.31)], [.029, -.072, color.darkened(.15)],
        [RIM, -.057, color], [RIM, -.036, color],
        [.035, -.022, color.lightened(.13)], [.029, -.010, U.PAPER],
        [.013, -.010, U.PAPER], [.010, -.014, ink], [.006, -.015, ink]
    ]
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var back_size := aperture + 2. * Vector2.ONE * float(rings[0][0])
    _enamel.set_shader_parameter("back_aspect", back_size / minf(back_size.x, back_size.y))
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
                    tool.set_uv(Vector2(.5, .5) - Vector2(point.x, point.y) / back_size)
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
