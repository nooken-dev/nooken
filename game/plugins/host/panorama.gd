extends Node3D
## A place's painted distance, drawn the way the Atrium draws its bay: an unlit cylinder that
## rides with the camera (so it never shows parallax, warping or a seam), open sea under it,
## tinted for the time of day, fading into the fog at the horizon, and stretching with the fog
## pushed back when you fly high. The view ends at 136/63 of its radius, where the painting
## takes over from the world, and the camera's own reach returns when the place closes.
const PAINTING := preload("res://plugins/host/panorama.gdshader")
const SEA := preload("res://plugins/host/panorama_sea.gdshader")
const SEGMENTS := 96
const SUNSET := Color("ffb996")
const NIGHT := Color(.24, .3, .5)
# Camera heights above the place, in metres, between which the view counts as flying.
const SOAR := Vector2(10., 18.)
const SOAR_STRETCH := 2.3
const SOAR_FOG := 1.39
# The Atrium sees 136 m with a 63 m panorama: beyond that the painting takes over from the world.
const REACH := 136. / 63.

var _paint := ShaderMaterial.new()
var _water := ShaderMaterial.new()
var _sky: MeshInstance3D
var _sea: MeshInstance3D
var _lift := 0.
var _sea_drop := 0.
var _fog_set := -1.
var _fog_base := 0.
var _reach := 0.
var _camera: Camera3D
var _camera_far := 0.


## `spec` is a place manifest's panorama, already checked. `image` is its loaded painting.
func setup(spec: Dictionary, image: Image) -> void:
    name = "Panorama"
    var texture := ImageTexture.create_from_image(image)
    _paint.shader = PAINTING
    _paint.render_priority = -2
    _paint.set_shader_parameter("painting", texture)
    _paint.set_shader_parameter("repeat", float(spec.repeat))
    _paint.set_shader_parameter("offset", spec.offset)
    _sky = MeshInstance3D.new()
    _sky.name = "PanoramaSky"
    _sky.mesh = _cylinder(spec.radius, spec.height)
    _sky.material_override = _paint
    _lift = spec.lift
    _reach = spec.radius * REACH
    _water.shader = SEA
    _water.render_priority = -1
    _water.set_shader_parameter("sea", Color(spec.sea))
    var reach: float = spec.radius * (84. / 2.) / 63.
    _water.set_shader_parameter("feather", Vector2(reach * 28. / 42., reach * 41. / 42.))
    var plane := PlaneMesh.new()
    plane.size = Vector2.ONE * reach * 2.
    _sea = MeshInstance3D.new()
    _sea.name = "PanoramaSea"
    _sea.mesh = plane
    _sea.material_override = _water
    # The Atrium's sea lies 7.63 m below the centre of a 63 m panorama.
    _sea_drop = -7.63 * spec.radius / 63.
    for node: MeshInstance3D in [_sky, _sea]:
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
        node.extra_cull_margin = 16384.
        add_child(node)
    set_time(0.)


## Tint for Nooken's time of day: 0 is noon, 1 is midnight, sunset in between.
func set_time(evening: float) -> void:
    # As in the Atrium, sunset only warms the painting; the night blue comes in after it.
    var tint := Color.WHITE.lerp(SUNSET, sin(evening * PI)).lerp(NIGHT, smoothstep(.6, 1., evening))
    _paint.set_shader_parameter("tint", tint)
    _water.set_shader_parameter("tint", tint)


## The painting's hue, for tests: the tint now applied.
func tint() -> Color:
    return _paint.get_shader_parameter("tint")


## How far the view counts as flying, from 0 on the ground to 1 high in the air.
func soaring() -> float:
    var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
    if camera == null: return 0.
    return smoothstep(SOAR.x, SOAR.y, camera.global_position.y - global_position.y)


func _process(_delta: float) -> void:
    var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
    if camera == null: return
    var high := soaring()
    var stretch := lerpf(1., SOAR_STRETCH, high)
    # The world ends where the painting begins, as in the Atrium, so far scenery never covers its hills.
    if camera != _camera:
        _release_camera()
        _camera = camera
        _camera_far = camera.far
    camera.far = minf(_camera_far, _reach)
    var at := camera.global_position
    _sky.global_position = Vector3(at.x, global_position.y + _lift, at.z)
    _sky.scale = Vector3(1., stretch, 1.)
    _sea.global_position = Vector3(at.x, global_position.y + _lift + _sea_drop / stretch, at.z)
    var env := get_world_3d().environment if get_world_3d() else null
    if env == null: return
    _paint.set_shader_parameter("horizon", env.fog_light_color)
    _water.set_shader_parameter("horizon", env.fog_light_color)
    # Push the fog back while flying, as the Atrium does, without fighting the place's own fog setting.
    if not is_equal_approx(env.fog_depth_begin, _fog_set): _fog_base = env.fog_depth_begin
    _fog_set = minf(_fog_base * lerpf(1., SOAR_FOG, high), env.fog_depth_end - 1.)
    env.fog_depth_begin = _fog_set


func _release_camera() -> void:
    if is_instance_valid(_camera): _camera.far = _camera_far
    _camera = null


func _exit_tree() -> void:
    _release_camera()
    var env := get_world_3d().environment if get_world_3d() else null
    if env and is_equal_approx(env.fog_depth_begin, _fog_set): env.fog_depth_begin = _fog_base


# An open cylinder with the painting wrapped once around (u) from top (v 0) to bottom (v 1),
# laid out like three.js' CylinderGeometry so the Atrium's offset lands the same way.
func _cylinder(radius: float, height: float) -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in SEGMENTS:
        var corners := []
        for step in [i, i + 1]:
            var u := float(step) / SEGMENTS
            var theta := u * TAU
            var side := Vector3(sin(theta), 0., cos(theta)) * radius
            corners.append([Vector2(u, 0.), side + Vector3.UP * height * .5])
            corners.append([Vector2(u, 1.), side - Vector3.UP * height * .5])
        for index: int in [0, 1, 2, 2, 1, 3]:
            tool.set_uv(corners[index][0])
            tool.add_vertex(corners[index][1])
    return tool.commit()
