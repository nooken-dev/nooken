extends TextureRect
## A private scene for local, inert geometry. Render on demand, even when
## the island is ticking underneath. The controls and XYZ guide are omitted
## from images captured directly from this scene.

const U = preload("res://ui/paint.gd")
const Colors = preload("res://plugins/external/snapmaker/colors.gd")
const Axis = preload("res://plugins/external/snapmaker/studio/axis.gd")
const HOME_YAW := -0.56
const HOME_PITCH := 0.39
const DEPTH := 0.173
const UP_Y := Basis(Vector3.RIGHT, PI * 0.5)

signal updated
signal measured

var viewport: SubViewport
var lens: Camera3D
var rotor: Node3D
var object: MeshInstance3D
var podium: Node3D
var gauge: Control
var ruler: Control
var picker: TriangleMesh
var corners: PackedVector3Array
var marks := PackedVector3Array()
var measuring := false
var rounded := true
var grab := Vector2.ZERO
var traveled := 0.0
var back: ColorRect
var glaze := ShaderMaterial.new()
var paper := preload("res://features/models/backdrop.gd").material(Colors.GROUP)
var dims: Vector3
var half: Vector3
var radius := 1.0
var yaw := HOME_YAW
var pitch := HOME_PITCH
var zoom := 1.0
var offset_view := Vector2.ZERO
var auto_spin := false
var show_stage := true
var edges := false
var y_up := false
var dragging := 0

func setup(mesh: ArrayMesh, vectors: Dictionary, bounds: Array, pigment: Variant, toolpath := false) -> void:
    set_process(false)
    picker = vectors.get("picker")
    corners = vectors.get("points",PackedVector3Array())
    rounded = not vectors.get("normals",PackedVector3Array()).is_empty()
    show_stage = not toolpath
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    expand_mode = EXPAND_IGNORE_SIZE
    stretch_mode = STRETCH_SCALE
    mouse_filter = Control.MOUSE_FILTER_STOP
    mouse_default_cursor_shape = Control.CURSOR_DRAG
    texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    material = ShaderMaterial.new()
    material.shader = preload("res://features/models/window.gdshader")
    viewport = SubViewport.new()
    viewport.world_3d = World3D.new()
    viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    viewport.handle_input_locally = false
    viewport.gui_disable_input = true
    viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
    viewport.msaa_3d = Viewport.MSAA_4X
    add_child(viewport)
    var environment := Environment.new()
    environment.background_mode = Environment.BG_CANVAS
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color("f4f5ff")
    environment.ambient_light_energy = 0.39
    environment.ssao_enabled = true
    environment.ssao_radius = 0.17
    environment.ssao_intensity = 1.8
    environment.ssao_power = 1.4
    viewport.world_3d.environment = environment
    back = ColorRect.new()
    back.material = paper
    viewport.add_child(back)
    _softbox(Vector3(3.0, -4.0, -2.3), Color("fff1d9"), 1.27, true)
    _softbox(Vector3(-2.4, -1.0, -2.0), Color("c6e5fe"), 0.42, false)
    _softbox(Vector3(-1.5, -2.0, 3.7), Color("fff6cc"), 1.34, false)
    lens = Camera3D.new()
    lens.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    lens.projection = Camera3D.PROJECTION_ORTHOGONAL
    lens.near = 0.1
    lens.far = 12.0
    viewport.add_child(lens)
    rotor = Node3D.new()
    rotor.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    viewport.add_child(rotor)
    object = MeshInstance3D.new()
    object.mesh = mesh
    if toolpath:
        var line := StandardMaterial3D.new()
        line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        U.bind_color(line,^"albedo_color",pigment)
        object.material_override = line
        object.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    else:
        glaze.shader = preload("res://plugins/external/snapmaker/studio/finish.gdshader")
        glaze.set_shader_parameter("rounded", rounded)
        U.bind_color(glaze,^"shader_parameter/pigment",pigment)
        object.material_override = glaze
        object.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    rotor.add_child(object)
    dims = Vector3(bounds[0], bounds[1], bounds[2])
    dims /= dims[dims.max_axis_index()]
    texture = viewport.get_texture()
    ruler = preload("res://plugins/external/snapmaker/studio/ruler.gd").new()
    add_child(ruler)
    gauge = Axis.new()
    add_child(gauge)
    U.anchor(gauge, Control.PRESET_BOTTOM_LEFT, Vector2(122, 122), Vector2(16, -14))
    resized.connect(_resize)
    _stand()
    _resize()
    U.watch_palette(self,refresh)

func _softbox(direction: Vector3, tint: Color, power: float, shadows: bool) -> void:
    var source := DirectionalLight3D.new()
    source.light_color = tint
    source.light_energy = power
    source.light_angular_distance = 4.1 if shadows else 0.0
    source.shadow_enabled = shadows
    source.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    source.directional_shadow_max_distance = 10.0
    source.shadow_normal_bias = 0.82
    source.shadow_opacity = 0.66
    source.basis = Basis.looking_at(direction)
    viewport.add_child(source)

func _disc(top: float, bottom: float, height: float, center: float, tint: Color) -> MeshInstance3D:
    var disc := MeshInstance3D.new()
    var cylinder := CylinderMesh.new()
    cylinder.top_radius = top
    cylinder.bottom_radius = bottom
    cylinder.height = height
    cylinder.rings = 1
    cylinder.radial_segments = 128
    disc.mesh = cylinder
    disc.position.y = center
    var finish := StandardMaterial3D.new()
    finish.albedo_color = tint
    finish.roughness = 0.45
    disc.material_override = finish
    podium.add_child(disc)
    return disc

func _stand() -> void:
    object.basis = UP_Y if y_up else Basis.IDENTITY
    half = dims if y_up else Vector3(dims.x, dims.z, dims.y)
    radius = maxf(0.91, Vector2(half.x, half.z).length() * 1.08)
    if is_instance_valid(podium):
        podium.free()
    podium = Node3D.new()
    podium.position.y = -half.y - 0.001
    rotor.add_child(podium)
    var top := _disc(radius - 0.012, radius, 0.026, -0.013, U.color(&"plugins.puffin.snapmaker.pedestal_top"))
    var dial := ShaderMaterial.new()
    dial.shader = preload("res://plugins/external/snapmaker/studio/plate.gdshader")
    dial.set_shader_parameter("radius", radius)
    top.material_override = dial
    _disc(radius, radius - 0.004, 0.014, -0.033, Color("e5b458"))
    _disc(radius - 0.004, radius - 0.004, 0.084, -0.082, Color("239383"))
    _disc(radius - 0.004, radius - 0.025, 0.023, -0.1355, Color("14776c"))
    _disc(radius - 0.038, radius - 0.050, 0.026, -0.160, Color("305657"))

func _resize() -> void:
    if size.x < 10.0 or size.y < 10.0:
        return
    material.set_shader_parameter("extent", size)
    var pixels := clampf(U.pixel_rect(self).size.x * 1.18, 1440.0, 2048.0)
    viewport.size = Vector2i(Vector2(pixels, size.y * pixels / size.x).round())
    back.size = viewport.size
    _pose()

func _pose() -> void:
    if size.x < 10.0 or size.y < 10.0:
        return
    # Orthographic framing uses the swept bounds of a full turn. The zoom
    # stays fixed when a long narrow piece rotates through its short side.
    rotor.rotation.y = yaw
    podium.visible = show_stage and pitch >= -0.001
    var thickness := DEPTH if podium.visible else 0.0
    var width := radius if podium.visible else Vector2(half.x, half.z).length()
    var projected := cos(pitch) * (2.0 * half.y + thickness) + absf(sin(pitch)) * 2.0 * width
    var span := maxf(maxf(2.35, projected * 1.18), 2.42 * width * size.y / size.x)
    lens.size = span / zoom
    lens.rotation.x = -pitch
    lens.position = lens.basis * Vector3(offset_view.x, offset_view.y - 0.5 * thickness * cos(pitch), 5.5)
    rotor.force_update_transform()
    object.force_update_transform()
    lens.force_update_transform()
    var bed := podium.position - Vector3.UP * DEPTH
    var center := lens.unproject_position(bed) / Vector2(viewport.size)
    var extent := Vector2(radius * size.y / size.x, radius * maxf(0.066, sin(pitch))) / lens.size
    paper.set_shader_parameter("contact", center)
    paper.set_shader_parameter("footprint", extent)
    paper.set_shader_parameter("plinth", podium.visible)
    gauge.basis = lens.basis.inverse() * rotor.basis * object.basis * UP_Y.inverse()
    gauge.queue_redraw()
    _move_marks()
    refresh()

func refresh() -> void:
    viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func spin(value: bool) -> void:
    auto_spin = value
    set_process(auto_spin)
    updated.emit()

func _process(dt: float) -> void:
    yaw = wrapf(yaw + minf(dt, 0.05) * 0.68, -PI, PI)
    _pose()

func paint(tint: Variant) -> void:
    U.bind_color(glaze,^"shader_parameter/pigment",tint)
    refresh()

func smooth() -> void:
    rounded = not rounded
    glaze.set_shader_parameter("rounded", rounded)
    refresh()
    updated.emit()

func measure() -> void:
    measuring = not measuring
    marks.clear()
    mouse_default_cursor_shape = Control.CURSOR_CROSS if measuring else Control.CURSOR_DRAG
    _move_marks()
    measured.emit()
    spin(false)

func _screen(point: Vector3) -> Vector2:
    return lens.unproject_position(object.global_transform * point) * size / Vector2(viewport.size)

func _move_marks() -> void:
    if marks.is_empty() and ruler.points.is_empty():
        return
    var visible_points := PackedVector2Array()
    for point in marks:
        visible_points.append(_screen(point))
    ruler.points = visible_points
    ruler.queue_redraw()

func _pick(at: Vector2) -> void:
    var pixel := at * Vector2(viewport.size) / size
    var inverse := object.global_transform.affine_inverse()
    var origin := inverse * lens.project_ray_origin(pixel)
    var ray := inverse.basis * lens.project_ray_normal(pixel)
    var hit := picker.intersect_ray(origin, ray)
    if hit.is_empty():
        return
    var point: Vector3 = hit.position
    var closest := 8.0
    for i in 3:
        var corner := corners[int(hit.face_index) * 3 + i]
        var delta := at.distance_to(_screen(corner))
        if delta < closest:
            closest = delta
            point = corner
    if marks.size() == 2:
        marks.clear()
    marks.append(point)
    _move_marks()
    measured.emit()

func wire() -> void:
    edges = not edges
    glaze.set_shader_parameter("edges", edges)
    refresh()
    updated.emit()

func stage() -> void:
    show_stage = not show_stage
    _pose()
    updated.emit()

func orient(vertical_y: bool) -> void:
    y_up = vertical_y
    _stand()
    preset("Studio")

func preset(which: String) -> void:
    spin(false)
    zoom = 1.0
    offset_view = Vector2.ZERO
    match which:
        "Front":
            yaw = 0.0
            pitch = 0.0
        "Side":
            yaw = -PI * 0.5
            pitch = 0.0
        "Top":
            yaw = 0.0
            pitch = PI * 0.5
        _:
            yaw = HOME_YAW
            pitch = HOME_PITCH
    _pose()
    updated.emit()

func magnify(step: float, focus := Vector2.ZERO) -> void:
    var amount := clampf(zoom * step, 0.55, 14.0)
    var units := lens.size * (1.0 - zoom / amount) / maxf(size.y, 1.0)
    offset_view += Vector2(focus.x, -focus.y) * units
    zoom = amount
    if zoom <= 1.0:
        offset_view = Vector2.ZERO
    _pose()
    updated.emit()

func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton:
        if not event.pressed:
            if measuring and dragging == MOUSE_BUTTON_LEFT and traveled < 4.0:
                _pick(grab)
            dragging = 0
            mouse_default_cursor_shape = Control.CURSOR_CROSS if measuring else Control.CURSOR_DRAG
        elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            var step := 1.18 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.18
            magnify(pow(step, event.factor if event.factor > 0.0 else 1.0), event.position - size * 0.5)
        elif event.button_index == MOUSE_BUTTON_LEFT and event.double_click and not measuring:
            preset("Studio")
        elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
            grab = event.position
            traveled = 0.0
            dragging = event.button_index
            mouse_default_cursor_shape = Control.CURSOR_MOVE
            spin(false)
        accept_event()
    elif event is InputEventMouseMotion and dragging:
        traveled += event.relative.length()
        if measuring and traveled < 4.0:
            return
        if dragging == MOUSE_BUTTON_LEFT:
            yaw = wrapf(yaw + event.relative.x * 0.009, -PI, PI)
            pitch = clampf(pitch + event.relative.y * 0.008, -PI * 0.5, PI * 0.5)
        else:
            offset_view += Vector2(-event.relative.x, event.relative.y) * lens.size / maxf(size.y, 1.0)
            offset_view = offset_view.clamp(Vector2(-1.65, -1.65), Vector2(1.65, 1.65))
        _pose()
        accept_event()
