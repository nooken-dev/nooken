extends SubViewport
## Independent studio for a live subject or a thumbnail. All framing is in
## world units, so a lens change can dolly without changing subject scale.
const Motion := preload("motion.gd")
const Objects := preload("objects.gd")
const Inspect := preload("inspect.gd")
const FLOOR := preload("receiver.gdshader")
const LIGHTS := {
    "Window": [Color("fff0dc"), Color("dfecff"), 1.31, .69, .49],
    "Overcast": [Color("f8fbff"), Color("ecf1fa"), .85, .94, .25],
    "Sunset": [Color("ffbc7e"), Color("a7c6ef"), 1.68, .57, 1.12],
    "Raking": [Color("fff5ea"), Color("e4f0ff"), 1.64, .32, .23],
}
const FOCUS := {"body": 2.04, "head": 1.08, "face": .95, "eyes": .37, "mouth": .29,
    "hand_l": .49, "hand_r": .49, "feet": .64}

var motion := Motion.new()
var objects := Objects.new()
var inspection := Inspect.new()
var camera := Camera3D.new()
var model: Node3D
var prop := false
var framing := "body"
var orbit := Vector2(-13., 6.)
var pan := Vector2.ZERO
var magnification := 1.
var lens := 65.
var orthographic := false
var light_angle := -35.
var lighting := "Window"
var lighting_gain := 1.
var mode := "lit"
var solo := ""
var focus_pose := true
var _lights: Array[DirectionalLight3D] = []
var _floor := MeshInstance3D.new()
var _anchor := Node3D.new()
var _card := false
var _box := AABB()
var _held := Vector3.ZERO
var _extent := 1.


func setup(card := false) -> void:
    _card = card
    own_world_3d = true
    transparent_bg = true
    msaa_3d = Viewport.MSAA_4X
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    render_target_update_mode = UPDATE_DISABLED if card else UPDATE_ALWAYS
    handle_input_locally = true
    add_child(_anchor)
    add_child(camera)
    camera.current = true
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color.TRANSPARENT
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_white = 5.
    camera.environment = env
    for i in 3:
        var light := DirectionalLight3D.new()
        add_child(light)
        _lights.append(light)
    var key := _lights[0]
    key.shadow_enabled = not card
    key.light_angular_distance = 0.
    key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    key.shadow_bias = .018
    key.shadow_normal_bias = .56
    key.shadow_blur = 1.55
    if not card:
        # Soft contact on the studio floor. Never part of the inspected model.
        _floor.mesh = PlaneMesh.new()
        _floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var shade := ShaderMaterial.new()
        shade.shader = FLOOR
        _floor.material_override = shade
        add_child(_floor)
    light()


func light() -> void:
    var recipe: Array = LIGHTS[lighting]
    camera.environment.ambient_light_color = recipe[1]
    camera.environment.ambient_light_energy = recipe[3]
    camera.environment.tonemap_exposure = .85 * lighting_gain
    var height := -19. if lighting == "Raking" else -42.
    _lights[0].rotation_degrees = Vector3(height, light_angle, .0)
    _lights[0].light_color = recipe[0]
    _lights[0].light_energy = recipe[2]
    _lights[1].rotation_degrees = Vector3(-25., light_angle + 174., .0)
    _lights[1].light_color = Color("fff0d5")
    _lights[1].light_energy = recipe[4]
    _lights[2].rotation_degrees = Vector3(-11., light_angle + 97., .0)
    _lights[2].light_color = recipe[1]
    _lights[2].light_energy = .22 if lighting != "Raking" else .05


func mount(item: Dictionary, as_object: bool, style: int) -> void:
    inspection.clear()
    solo = ""
    if is_instance_valid(model): model.free()
    prop = as_object
    if prop:
        model = objects.mount(_anchor, item, style)
        _box = objects.bounds()
    else:
        model = motion.mount(_anchor, item.id, style)
        _box = AABB(Vector3(-.5, .0, -.5), Vector3(1., 1.7, 1.))
    _held = aim()
    if not _card and model:
        inspection.bind(model)
        inspection.mode(mode)
    frame_subject()


func sample(id: String, tick: int, options: Dictionary = {}) -> void:
    if not is_instance_valid(model): return
    if prop:
        objects.sample(tick / 60.)
    else:
        motion.sample(id, tick, options)
        if not options.is_empty(): _pose(options)
    if not _card:
        inspection.update()
        if solo != "" and solo not in inspection.parts(): solo = ""
    frame_subject()


# A value of zero is a real override. An absent channel follows animation.
func _pose(o: Dictionary) -> void:
    var skin := motion.actor._courier
    if not skin: return
    if o.has("hair"):
        motion.actor._part.HatPost.visible = o.hair == "Cap"
        motion.actor._part.Locks.visible = o.hair == "Cap"
        motion.actor._part.LocksFree.visible = o.hair == "Hair"
    if o.has("closed"): skin.look(o.closed, o.arch, o.gaze, o.brows)
    if o.has("jaw"): skin.mouth(o.laugh, o.ooh, o.focus, o.worry, o.jaw)
    if o.has("grip"):
        for i in 2: skin.suit.set_blend_shape_value(i, o.grip[i])


func surface(view: String, part: String) -> void:
    mode = view
    solo = part if part in inspection.parts() else ""
    inspection.isolate(solo)
    inspection.mode(mode)
    frame_subject()


func aim() -> Vector3:
    if solo != "":
        var box: AABB = inspection.summary().bounds
        return box.get_center()
    if prop: return _box.get_center()
    return motion.focus(framing)


func span() -> float:
    if solo != "":
        var box: AABB = inspection.summary().bounds
        return maxf(.002, box.size.length() * 1.19)
    if prop:
        # Enclose the eight corners on an orbit, including deep concave props.
        return maxf(.002, _box.size.length() * 1.11)
    var height: float = FOCUS[framing]
    if framing == "body" and motion.actor.kind != "player":
        height = motion.actor.pick_height() * 1.25
    return height


func follow(value: bool) -> void:
    _held = aim()
    focus_pose = value
    frame_subject()


func frame_subject() -> void:
    if not is_instance_valid(model) or not size.x or not size.y: return
    var up := deg_to_rad(orbit.y)
    var yaw := deg_to_rad(orbit.x)
    var axis := Vector3(sin(yaw) * cos(up), sin(up), cos(yaw) * cos(up))
    camera.basis = Basis.looking_at(-axis, Vector3.UP)
    var aspect := float(size.x) / size.y
    var height := span()
    _extent = height / (minf(1., aspect) * magnification)
    if not prop and framing == "body" and solo.is_empty():
        _extent = height / (minf(1., aspect * 1.46) * magnification)
    var center := aim() if focus_pose or prop or solo != "" else _held
    center += _extent * (camera.basis.x * pan.x + camera.basis.y * pan.y)
    var reach := maxf(_box.size.length(), height)
    var distance := maxf(_extent * (lens / 24.), _extent * .52)
    if orthographic: distance = maxf(distance, reach)
    var near := maxf(.001, minf(distance * .08, reach * .008))
    var far := distance + reach * 3.
    if orthographic:
        camera.set_orthogonal(_extent, near, far)
    else:
        camera.set_perspective(rad_to_deg(2. * atan(12. / lens)), near, far)
    camera.position = center + axis * distance
    _lights[0].directional_shadow_max_distance = distance + reach * 1.18
    if _card: return
    _floor.visible = mode in ["lit", "clay"] and orbit.y > .1 and solo == ""
    _floor.position = Vector3(_box.get_center().x, _box.position.y - .0005 * reach, _box.get_center().z)
    _floor.scale = Vector3(maxf(_box.size.x, reach * .18), 1., maxf(_box.size.z, reach * .18))


func translate_drag(delta: Vector2) -> void:
    pan += Vector2(-delta.x, delta.y) / size.y
    frame_subject()


func _exit_tree() -> void:
    inspection.clear()
    if not _floor.is_inside_tree() and not _floor.get_parent(): _floor.free()
