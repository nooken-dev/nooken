extends Node3D
## A temporary doorway in the walking view. Only the avatar's visual pose
## moves, so a save during the spell keeps the last valid walking position.
signal finished

const Craft := preload("res://plugins/external/office/solids.gd")
const Kit := preload("res://plugins/external/office/kit.gd")
const GOLD_LIGHT := preload("res://plugins/external/office/portal.gdshader")
const WIDTH := 1.30
const HEIGHT := 2.22
const CAST_SECONDS := .37
const AUTO_ENTER_SECONDS := .88
const CROSS_SECONDS := .40
const ARRIVE_SECONDS := .60

var _stage
var _player: Node3D
var _leaf := Node3D.new()
var _light: MeshInstance3D
var _veil: ShaderMaterial
var _rest: Transform3D
var _direction: Vector3
var _pace: Vector2
var _reach: float
var _was_visible := true
var _landing: Callable
var _elapsed := 0.
var _crossing := false
var _requested := false
var _hovered := false
var _rate := 1.


func _ready() -> void:
    name = "OfficeTeleport"
    _build()
    hide()


func _build() -> void:
    var frame := Craft.new()
    for side: float in [-1., 1.]:
        frame.box(side * .72, 1.10, 0., .14, 2.20, .23, Craft.OAK, .035)
        frame.box(side * .655, 1.10, .13, .028, 2.17, .03, Craft.GOLD)
        frame.box(side * .72, .10, 0., .21, .20, .27, Craft.GOLD)
    frame.box(0., 2.22, 0., 1.60, .17, .25, Craft.OAK, .04)
    frame.box(0., 2.309, .0, 1.69, .055, .27, Craft.GOLD)
    frame.box(0., .031, 0., 1.47, .062, .40, Craft.HONEY)
    add_child(_part(frame))
    _leaf.position.x = -WIDTH * .5
    add_child(_leaf)
    var door := Craft.new()
    door.box(.5 * WIDTH, 1.112, -.045, WIDTH - .025, 2.12, .09, Craft.LEAF, .032)
    for side: float in [-1., 1.]:
        door.box(.5 * WIDTH, .57, side * .058 - .045, .97, .77, .035, Craft.LEAF)
        door.box(.5 * WIDTH, 1.54, side * .058 - .045, .97, .85, .035, Craft.BLUE)
        for x: float in [.345, .65, .955]:
            door.box(x, 1.54, side * .08 - .045, .025, .84, .025, Craft.GOLD)
        door.disc(1.177, 1.05, side * .115 - .045, .067, .05, Craft.GOLD)
    _leaf.add_child(_part(door))
    _light = MeshInstance3D.new()
    var quad := QuadMesh.new()
    quad.size = Vector2(WIDTH, HEIGHT)
    _light.mesh = quad
    _light.position.z = .008
    _light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _veil = ShaderMaterial.new()
    _veil.shader = GOLD_LIGHT
    _light.material_override = _veil
    add_child(_light)


func _part(craft: Craft) -> MeshInstance3D:
    var part := MeshInstance3D.new()
    part.mesh = craft.finish()
    part.material_override = Kit.material(0)
    part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    return part


func warm_graphics(rack: Node3D) -> void:
    var sample := Node3D.new()
    sample.position = Vector3(.21, .08, 0.)
    sample.scale = Vector3.ONE * .065
    rack.add_child(sample)
    for part: Node3D in get_children():
        # The warm-up copy uses the same meshes and materials as the spell.
        sample.add_child(part.duplicate(0))


func start(stage, land: Callable) -> void:
    _stage = stage
    _landing = land
    _elapsed = 0.
    _crossing = false
    _requested = false
    _hovered = false
    _rate = GameConfig.number("world.animation", "travel_speed", 1., .5, 3.)
    var standing_up: bool = not stage.sit.is_empty() or stage._seating.moving
    stage.stand(true)
    stage.velocity = Vector2.ZERO
    if standing_up:
        stage.player.pose(0., "carry" if stage.hands else "", .016, false, 0.)
    stage.travel_director = self
    _player = stage.player
    _rest = _player.transform
    _was_visible = _player.visible
    _place_door()
    stage.player.gesture("tap", to_global(Vector3(.52, 1.05, 0.)))
    _draw(.03, 0., 0.)
    show()
    stage.sound.cue("star_chime")


func _place_door() -> void:
    var right: Vector3 = _stage.camera.basis.x
    right = Vector3(right.x, 0., right.z).normalized()
    var away := Vector3.UP.cross(right)
    var size: float = maxf(.82, _stage.player.pick_height() / 1.66)
    _reach = 1.12 * size
    var at := Vector2(_rest.origin.x, _rest.origin.z)
    var native = _stage.db.native
    for choice: Vector2 in [Vector2(.73, -.68), Vector2(-.73, -.68), Vector2(0., -1.)]:
        _pace = choice.normalized()
        _direction = right * _pace.x - away * _pace.y
        var step := Vector2(_direction.x, _direction.z) * _reach
        if native.can_stand(_stage.db.area, at + step, .46) and native.can_stand(_stage.db.area, at + step * .5, .31):
            break
    var entry := at + Vector2(_direction.x, _direction.z) * _reach
    var height: float = _stage.altitude(entry)
    transform = Transform3D(Basis.looking_at(_direction).scaled(Vector3.ONE * size), Vector3(entry.x, height, entry.y))


func travel_input(event: InputEvent) -> bool:
    if not _landing.is_valid() or _crossing or not event is InputEventMouse: return false
    var camera: Camera3D = _stage.camera
    var local := global_transform.affine_inverse()
    var from := local * camera.project_ray_origin(event.position)
    var ray := local.basis * camera.project_ray_normal(event.position)
    var hit: Variant = Plane(Vector3.BACK, 0.).intersects_ray(from, ray)
    _hovered = hit != null and Rect2(-WIDTH * .5 - .13, 0., WIDTH + .26, (HEIGHT + .15) * _light.scale.y).has_point(Vector2(hit.x, hit.y))
    if _hovered and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        _requested = true
        return true
    return false


func advance(delta: float, move: Vector2) -> void:
    _elapsed += minf(delta, .075) * _rate
    if _landing.is_valid():
        if not _crossing:
            _requested = _requested or move.dot(_pace) > .3
            var rise := smoothstep(0., CAST_SECONDS, _elapsed)
            _draw(rise, 0., 0.)
            _walk(0., smoothstep(0., .28, _elapsed), false, delta)
            if _elapsed >= CAST_SECONDS and (_requested or _elapsed >= AUTO_ENTER_SECONDS) and _stage.arrival_prepared():
                _crossing = true
                _elapsed = 0.
                _stage.sound.cue("door")
            return
        if _elapsed < CROSS_SECONDS:
            var step := _elapsed / CROSS_SECONDS
            _draw(1., smoothstep(0., .66, step), smoothstep(.55, 1., step))
            _walk(smoothstep(.02, 1., step), 1., false, delta)
            return
        # Hide the live avatar only at the threshold. The host lands and
        # saves the resting pose before the same rig steps out of the door.
        _player.hide()
        _player.transform = _rest
        var land := _landing
        _landing = Callable()
        land.call()
        if not _stage: return
        _rest = _player.transform
        _elapsed = 0.
        _place_door()
    if _elapsed < ARRIVE_SECONDS:
        var step := _elapsed / ARRIVE_SECONDS
        _draw(1. - smoothstep(.73, 1., step), 1. - smoothstep(.52, .83, step), 1. - smoothstep(0., .30, step))
        _player.visible = _was_visible
        _walk(smoothstep(0., .76, step), 1. - smoothstep(.46, .93, step), true, delta)
    else:
        finish()


func _draw(rise: float, open: float, flash: float) -> void:
    var height := maxf(.02, rise)
    for part: Node3D in get_children(): part.scale.y = height
    _light.position.y = HEIGHT * .5 * height
    _leaf.rotation.y = open * 1.68
    _veil.set_shader_parameter("strength", rise * (.24 + .24 * float(_hovered and not _crossing) + flash * .8))
    _veil.set_shader_parameter("opening", open)


func _walk(step: float, look: float, arriving: bool, delta: float) -> void:
    var through := 1. - step if arriving else step
    var stride := sin(step * PI)
    var rise := .13 * stride + (position.y - _rest.origin.y) * through
    var facing := atan2(_direction.x, _direction.z) + (PI if arriving else 0.)
    var yaw := lerp_angle(_rest.basis.get_euler().y, facing, look)
    var offset := _direction * (_reach * through) + Vector3.UP * rise
    _player.transform = Transform3D(Basis(Vector3.UP, yaw), _rest.origin)
    _stage.player.pose(2.7 * stride, "carry" if _stage.hands else "", delta)
    _player.position = _rest.origin + offset


func finish() -> void:
    if not _stage: return
    _reset()
    finished.emit()


func _reset() -> void:
    hide()
    if is_instance_valid(_player):
        _player.transform = _rest
        _player.visible = _was_visible
    if is_instance_valid(_stage) and _stage.travel_director == self:
        _stage.travel_director = null
    _stage = null
    _player = null
    _landing = Callable()


func _exit_tree() -> void:
    if is_instance_valid(_stage): _reset()
