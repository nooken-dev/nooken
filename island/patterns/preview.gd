extends Control
## A transparent, isolated little fitting room. The sign and rug sleep after
## each edit. A visible flag is animated by the same shader used outdoors.
const U := preload("res://ui/paint.gd")
const Kit := preload("res://patterns/kit.gd")

var studio: SubViewport
var mesh: MeshInstance3D
var kind := ""
var style := 0
var camera: Camera3D
var turning := false
var angle := .0
var pitch := .0
var _sky: StyleBoxFlat


func _ready() -> void:
    U.watch_draw(self)


func setup() -> void:
    custom_minimum_size = Vector2(300, 277)
    size_flags_vertical = U.H
    mouse_default_cursor_shape = CURSOR_DRAG
    tooltip_text = "Drag to turn  ·  Double-click to reset"
    _sky = U.plate(&"patterns.preview_background", U.R_GROUP)
    studio = SubViewport.new()
    studio.own_world_3d = true
    studio.size = Vector2i(584, 544)
    studio.transparent_bg = true
    studio.disable_3d = false
    studio.msaa_3d = Viewport.MSAA_4X
    studio.render_target_update_mode = SubViewport.UPDATE_ONCE
    add_child(studio)
    camera = Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.current = true
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("e6f2ff")
    env.ambient_light_energy = .641
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_white = 5.
    env.tonemap_exposure = .82
    camera.environment = env
    studio.add_child(camera)
    var key := DirectionalLight3D.new()
    key.rotation_degrees = Vector3(-41,-34,0)
    key.light_energy = 1.29
    key.light_color = Color("fff1d4")
    studio.add_child(key)
    var rim := DirectionalLight3D.new()
    rim.rotation_degrees = Vector3(-31,149,0)
    rim.light_color = Color("fff4e7")
    rim.light_energy = .571
    studio.add_child(rim)
    var layer := U.texture(self, studio.get_texture(), 1.)
    layer.size_flags_vertical = U.H
    U.fill(layer)


func frame(next: String, trim: int, image: Image) -> void:
    if is_instance_valid(mesh):
        mesh.free()
    kind = next
    style = trim
    mesh = Kit.make(next, trim)
    studio.add_child(mesh)
    _reset()
    paint(image)


func _reset() -> void:
    angle = -.219 if kind == "crest_rug" else .203
    pitch = -.97 if kind == "crest_rug" else -.198
    _orient()


func _orient() -> void:
    var rug := kind == "crest_rug"
    var flag := kind == "garden_flag"
    mesh.rotation.y = angle
    camera.rotation = Vector3(pitch,0.,0.)
    camera.size = 2.83 if rug else (2.51 if flag else 1.876)
    var level := .035 if rug else (1.074 if flag else .768)
    camera.position = Vector3(0.,level,0.) + camera.basis.z * 4.
    _redraw()


func paint(image: Image) -> void:
    Kit.preview(mesh, image)
    _redraw()


func set_style(trim: int) -> void:
    style = trim
    Kit.trim(mesh, style)
    _redraw()


func _redraw() -> void:
    studio.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if kind == "garden_flag" else SubViewport.UPDATE_ONCE
    queue_redraw()


func _draw() -> void:
    draw_style_box(_sky, Rect2(Vector2.ZERO, size))
    var middle := size*.5
    var span := minf(size.x/1.0735, size.y)
    for i in 7:
        for j in 5:
            var point := size * Vector2((float(i)+.5)/7.,(float(j)+.5)/5.)
            draw_circle(point, 2.,U.color(&"patterns.preview_speck"),true,-1.,true)
    draw_set_transform(middle+Vector2(0.,span*(.109 if kind == "crest_rug" else .411)), 0.,Vector2(1.,.168))
    var r := span*(.378 if kind == "crest_rug" else (.282 if kind == "studio_sign" else .19))
    for i in 6:
        draw_circle(Vector2.ZERO,r*(1.-i*.122),U.color(&"patterns.preview_shadow"),true,-1.,true)
    draw_set_transform(Vector2.ZERO)


func _gui_input(e: InputEvent) -> void:
    if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
        turning = e.pressed and not e.double_click
        if e.double_click:
            _reset()
        accept_event()
    if e is InputEventMouseMotion and turning:
        if not e.button_mask & MOUSE_BUTTON_MASK_LEFT:
            turning = false
            return
        angle += e.relative.x * .015
        pitch = clampf(pitch + e.relative.y * .006, -1.46, -.46) if kind == "crest_rug" else clampf(pitch + e.relative.y * .006,-.76,.0)
        _orient()
        accept_event()
