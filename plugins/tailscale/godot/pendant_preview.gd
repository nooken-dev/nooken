extends TextureRect
## Render the same pendant worn in-game. Update the thumbnail only when its pose or light changes.
const U := preload("res://ui/paint.gd")
const Pendant := preload("res://plugins/external/tailscale/pendant.gd")

var _viewport := SubViewport.new()
var _pendant: Pendant
var _connected := false
var _equipped := false
var _turn: Tween


func _ready() -> void:
    name = "TailscalePendantPreview"
    U.min_width(self, U.BADGE)
    U.min_height(self, U.BADGE)
    expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _viewport.size = Vector2i(144, 144)
    _viewport.own_world_3d = true
    _viewport.transparent_bg = true
    _viewport.msaa_3d = Viewport.MSAA_2X
    _viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
    add_child(_viewport)
    var world := WorldEnvironment.new()
    world.environment = Environment.new()
    world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    U.bind_color(world.environment, ^"ambient_light_color", &"character_preview.ambient_light")
    world.environment.ambient_light_energy = .8
    _viewport.add_child(world)
    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-32, -31, 0)
    U.bind_color(light, ^"light_color", &"character_preview.key_light")
    light.light_energy = 1.45
    _viewport.add_child(light)
    var camera := Camera3D.new()
    camera.position = Vector3(.14, .18, .48)
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = .262
    _viewport.add_child(camera)
    camera.look_at(Vector3(0., .063, -.043))
    camera.make_current()
    _pendant = Pendant.new()
    _pendant.position = Vector3.ZERO
    _viewport.add_child(_pendant)
    texture = _viewport.get_texture()
    U.watch_palette(self, _render)
    _pose(.09)


func present(connected: bool, equipped: bool, animate: bool) -> void:
    if connected == _connected and equipped == _equipped: return
    _connected = connected
    _pendant.connected(connected)
    if equipped != _equipped:
        _equipped = equipped
        if _turn: _turn.kill()
        var angle := -.20 if equipped else .09
        var duration := U.seconds(.18) if animate else 0.
        if duration > 0.:
            _turn = create_tween().set_ignore_time_scale(true).set_trans(Tween.TRANS_SINE)
            _turn.tween_method(_pose, _pendant.rotation.y, angle, duration)
        else:
            _pose(angle)
    _render()


func _pose(angle: float) -> void:
    _pendant.rotation.y = angle
    _render()


func _render() -> void:
    _viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
