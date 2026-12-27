extends Node3D
## Room-local atmosphere. The island weather emitter remains sheltered and
## the host keeps its own sky, fog budget and default camera environment.
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const Kit := preload("res://plugins/host/location/waterfront/kit.gd")
const MAX_DROPS := 11200
static var _drop_buffer := PackedFloat32Array()

var glass := ShaderMaterial.new()
var _city := ShaderMaterial.new()
var _sky := ShaderMaterial.new()
var _fall := ShaderMaterial.new()
var _field := MultiMeshInstance3D.new()
var _district := MeshInstance3D.new()
var _skybox := Sky.new()
var _cloth := ShaderMaterial.new()
var _shafts := ShaderMaterial.new()
var _panes: Array[MeshInstance3D] = []
var _windows: Array[Dictionary] = []
var _draw: Tween
var _opened := 1.
var _sun_energy := 0.
var _direct := false
var _lamps: Array[OmniLight3D] = []
var _stage
var _app
var _previous: Environment
var _weather := ""
var _clock := ""
var _quality := -1
var _cinematic := false
var _view := Transform3D.IDENTITY
var _projection := Projection()
var _boundary := 0.
var _clouds_visible := false
var _still := false
var _next_cloud_step := 0


func warm_graphics(camera: Camera3D, light) -> void:
    set_process(false)
    prepare_view(light.cinematic_supported, false)
    camera.environment = _environment(light)
    _district.show()


func setup(stage, app) -> void:
    _stage = stage
    _app = app
    stage.light.exterior_depth = _exterior_depth
    _previous = stage.camera.environment
    stage.light.applied.connect(_relight)
    Config.watch(self,["world.weather"],_refresh)
    fit_glazing()


func prepare_view(shafts: bool, upstairs: bool) -> void:
    glass.shader = preload("res://plugins/host/location/waterfront/window.gdshader")
    _cloth.shader = preload("res://plugins/host/location/waterfront/curtain.gdshader")
    if shafts:
        _shafts.shader = preload("res://plugins/host/location/waterfront/sunshafts.gdshader")
    _city.shader = preload("res://plugins/host/location/waterfront/skyline.gdshader")
    _fall.shader = preload("res://plugins/host/location/waterfront/precipitation.gdshader")
    _sky.shader = preload("res://plugins/host/location/waterfront/sky.gdshader")
    for paint in [_cloth, _city, _sky]:
        paint.set_shader_parameter("strokes",Kit.Host.STROKES)
    _skybox.sky_material = _sky
    _skybox.radiance_size = Sky.RADIANCE_SIZE_128
    _skybox.process_mode = Sky.PROCESS_MODE_INCREMENTAL
    _district.name = "Waterfront"
    _district.mesh = Kit.mesh("waterfront", "Waterfront")
    _district.material_override = _city
    _district.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _district.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    _district.position.y = -3.6 if upstairs else 0.
    _district.hide()
    add_child(_district)
    _field.name = "OutsideWeather"
    _field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _field.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    _field.hide()
    add_child(_field)
    # Retain the ceiling and all window mullions in the shadow map, even
    # when near walls have been hidden to keep the walking camera clear.
    var roof := BoxMesh.new()
    roof.size = Vector3(32.35,.14,24.35)
    cast_facade(roof,Transform3D(Basis.IDENTITY,Vector3(0.,3.04,0.)))
    for x in [-10.8, 0., 10.8]:
        for z in [-6.8, 6.8]:
            var lamp := OmniLight3D.new()
            lamp.position = Vector3(x,3.18,z)
            lamp.omni_range = 8.7
            lamp.omni_attenuation = 1.08
            lamp.light_specular = .14
            _lamps.append(lamp)
            add_child(lamp)


func cast_facade(mesh: Mesh, pose: Transform3D) -> void:
    var shadow := MeshInstance3D.new()
    shadow.transform = pose
    shadow.mesh = mesh
    shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
    shadow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    add_child(shadow)


func _exit_tree() -> void:
    if not _stage: return
    if is_instance_valid(_stage.camera):
        _stage.camera.environment = _previous
    if is_instance_valid(_stage.light) and is_instance_valid(_stage.light.daylight):
        _stage.light.exterior_depth = Callable()


func dress_window(pane: MeshInstance3D, width: float, pose: Transform3D) -> void:
    _panes.append(pane)
    var frame := pane.get_parent()
    var panel := Kit.mesh("curtains", "Curtain" + str(int(width)))
    for side: int in [-1,1]:
        var cloth := MeshInstance3D.new()
        cloth.name = "LeftCurtain" if side < 0 else "RightCurtain"
        cloth.mesh = panel
        cloth.material_override = _cloth
        # Mirror about the jamb. The left facing laps 8 mm in front of the right.
        cloth.scale.x = -side
        cloth.position = Vector3(side*width*.5,0.,-side*.004)
        cloth.extra_cull_margin = .09
        cloth.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
        frame.add_child(cloth)
    if not _shafts.shader: return
    var shaft := MeshInstance3D.new()
    shaft.name = "SunShaft"
    shaft.mesh = BoxMesh.new()
    shaft.material_override = _shafts
    shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    shaft.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    shaft.hide()
    add_child(shaft)
    _windows.append({"pose":pose,"width":width,"beam":shaft,"sunlit":false})


func fit_glazing() -> void:
    for pane in _panes:
        pane.visibility_changed.connect(_update_openings)
    _update_openings()


func _update_openings() -> void:
    # Use the same glass as the cutaway. Hidden near walls must never leave
    # a floating view of the street when the camera moves outside the room.
    var runs := PackedVector4Array()
    for pane in _panes:
        if not pane.is_visible_in_tree(): continue
        var pose := pane.global_transform
        var span := pose * pane.get_aabb()
        if span.size.x < span.size.z:
            runs.append(Vector4(pose.origin.x, 0., span.position.z, span.end.z))
        else:
            runs.append(Vector4(0., pose.origin.z, span.position.x, span.end.x))
    var count := runs.size()
    runs.resize(_panes.size())
    # All three widths share the same sill and head.
    var bounds := _panes[0].global_transform * _panes[0].get_aabb()
    var height := Vector2(bounds.position.y, bounds.end.y)
    for paint in [_city, _sky, _fall]:
        paint.set_shader_parameter("pane_count",count)
        paint.set_shader_parameter("panes",runs)
        paint.set_shader_parameter("glass_height",height)


func set_curtains(opened: bool, animate: bool) -> void:
    if _draw: _draw.kill()
    if not animate:
        _gather(float(opened))
        return
    _draw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
    _draw.tween_method(_gather,_opened,float(opened),.63)


func _gather(amount: float) -> void:
    _opened = amount
    _cloth.set_shader_parameter("opened",amount)
    if _shafts.shader: _shafts.set_shader_parameter("opened",amount)
    _stage.light.daylight.light_energy = _sun_energy*smoothstep(.0,.25,amount)
    for window in _windows: window.beam.visible = window.sunlit and amount > 0.


func _project_sun(direction: Vector3, sun: DirectionalLight3D) -> void:
    _sun_energy = sun.light_energy
    _direct = _quality == 3 and _stage.light.cinematic_supported and _weather == "Clear" \
        and _stage.night < .75 and _sun_energy > 0.
    if _direct:
        _shafts.set_shader_parameter("light_color",sun.light_color * Color("ffdbb3"))
        _shafts.set_shader_parameter("strength",_sun_energy*(.071 if _cinematic else .053))
    for window in _windows:
        var pose: Transform3D = window.pose
        var ray := pose.basis.inverse()*-direction
        window.sunlit = _direct and ray.z > .08
        if not window.sunlit: continue
        var axis := ray*minf(7.,2.56/-ray.y)
        var shape := Basis(Vector3.RIGHT*window.width,Vector3.UP*2.12,axis)
        window.beam.transform = pose*Transform3D(shape,Vector3(0.,1.49,.0)+axis*.5)
    _gather(_opened)


func _exterior_depth() -> float:
    var camera: Camera3D = _stage.camera
    var pose := camera.global_transform
    var projection := camera.get_camera_projection()
    if pose == _view and projection == _projection: return _boundary
    _view = pose
    _projection = projection
    # If every corner ray hits the slab, even the widest part of the view
    # is indoors. Skip the entire district, precipitation and lens pass.
    var size := camera.get_viewport().get_visible_rect().size
    var outside := false
    _clouds_visible = camera.project_ray_normal(Vector2.ZERO).y > .012
    for corner: Vector2 in [Vector2.ZERO, Vector2(size.x,0.), Vector2(0.,size.y), size]:
        var ray := camera.project_ray_normal(corner)
        if ray.y >= -.001:
            outside = true
            break
        var hit := pose.origin - ray * (pose.origin.y/ray.y)
        if absf(hit.x) >= 16. or absf(hit.z) >= 12.:
            outside = true
            break
    if _district.visible != outside:
        _district.visible = outside
        _precipitation(_stage.night)
    # Support point of the room box on the view axis, including its trim.
    var back := pose.basis.z
    _boundary = 0.
    if outside:
        _boundary = back.dot(pose.origin) + back.abs().dot(Vector3(16.5,0.,12.5)) + maxf(0.,-back.y*3.2)
    return _boundary


func _process(_delta: float) -> void:
    # Sheltered weather and graphics changes need not trigger a host light pass.
    if _stage.weather.mode != _weather or _stage.light.quality != _quality or \
            _stage.light.cinematic != _cinematic or _app.wall_clock_mode != _clock:
        _refresh()
    if _still != U.reduced_motion:
        _still = U.reduced_motion
        _cloth.set_shader_parameter("still",_still)
        _city.set_shader_parameter("still",_still)
    if _clouds_visible and not _still:
        var now := Time.get_ticks_msec()
        if now >= _next_cloud_step:
            _sky.set_shader_parameter("cloud_offset",now*.000009)
            _next_cloud_step = now+250


func _refresh() -> void:
    _stage.light.apply(_stage.night,true)


func _sun_direction(darkness: float) -> Vector3:
    # Day gives a clear morning. Local time sweeps from the eastern windows
    # to the western offices, using the game's dawn and dusk light levels.
    var azimuth := lerpf(.42,-.63,smoothstep(.0,.5,darkness))
    var altitude := lerpf(24.,8.,smoothstep(.0,.53,darkness))
    if _clock == "Local time":
        var moment := Time.get_time_dict_from_system()
        var hour: float = moment.hour + moment.minute / 60.
        var phase := clampf((hour-6.)/12.,0.,1.)
        azimuth = lerpf(1.26,-1.26,phase)
        altitude = 6.+37.*sin(phase*PI)
    if darkness > .62:
        altitude = lerpf(altitude,30.,smoothstep(.62,.97,darkness))
    return Vector3(sin(azimuth),tan(deg_to_rad(altitude)),-cos(azimuth)).normalized()


func _environment(light) -> Environment:
    # Keep the island's exposure, tone mapping and colour adjustment through the transition.
    var environment := light.env.duplicate() as Environment
    environment.sky = _skybox
    return environment


func _relight() -> void:
    var light = _stage.light
    _weather = _stage.weather.mode
    _quality = light.quality
    _clock = _app.wall_clock_mode
    _cinematic = light.cinematic
    var night: float = _stage.night
    var weather := 2 if _weather == "Snow" else int(_weather == "Rain")
    var sun := light.daylight as DirectionalLight3D
    var direction := _sun_direction(night)
    sun.basis = Basis.looking_at(-direction)
    var environment := _environment(light)
    # Soft skylight in the aisles, contrasted with the warm pools at the desks.
    environment.ambient_light_color = environment.ambient_light_color.lerp(Color("ffedcf"),.28-.19*night)
    environment.ambient_light_energy *= lerpf(1.07,1.29,night)
    # The district and sky share their own aerial perspective. Applying
    # the island fog a second time flattens the landmark silhouettes.
    environment.fog_enabled = false
    var mist := environment.fog_light_color
    var reach := Vector2(environment.fog_depth_begin,environment.fog_depth_end)
    var haze := environment.fog_density
    if weather:
        var prefix := _weather.to_lower()
        var cloudy := Color("e4eeff") if weather == 2 else Color("c6e1f2")
        var overcast := Config.color("world.weather",prefix+"_light_color",cloudy)
        var tint := Color("d3e4f1") if weather == 2 else Color("a0bacb")
        mist = Config.color("world.weather",prefix+"_fog_color",tint).lerp(Color("354469"),night)
        reach.x = Config.number("world.weather","fog_start",14.6,0.,40.)
        reach.y = Config.number("world.weather",prefix+"_fog_end",58. if weather == 2 else 52.,reach.x+1.,170.)
        haze = Config.number("world.weather","fog_density",.944,0.,1.)
        sun.light_color = sun.light_color.lerp(overcast,.71*(1.-night))
        sun.light_energy *= .31 if weather==2 else .17
        environment.ambient_light_color = environment.ambient_light_color.lerp(overcast,.38*(1.-night))
    else:
        sun.light_energy *= 2.09
    # Ambient bounce under the solid roof. Preserve the player's lamp color.
    var source: OmniLight3D = light.lamps.get_child(0)
    for lamp in _lamps:
        lamp.light_color = source.light_color
        lamp.light_energy = source.light_energy * (1.19+.61*night)
    _project_sun(direction,sun)
    _stage.camera.environment = environment
    for paint in [_city, _sky, glass, _cloth]:
        paint.set_shader_parameter("evening",night)
        paint.set_shader_parameter("weather",weather)
    for paint in [_city, _sky]:
        paint.set_shader_parameter("sun_dir",direction)
        paint.set_shader_parameter("sunlight",sun.light_color)
        paint.set_shader_parameter("mist",mist)
    _city.set_shader_parameter("visibility",reach)
    _city.set_shader_parameter("haze",haze)
    _precipitation(night)


func _precipitation(night: float) -> void:
    _field.visible = _district.visible and _weather in ["Snow","Rain"]
    if not _field.visible: return
    if not _field.multimesh:
        var mesh := MultiMesh.new()
        mesh.transform_format = MultiMesh.TRANSFORM_3D
        mesh.use_custom_data = true
        mesh.mesh = QuadMesh.new()
        mesh.instance_count = MAX_DROPS
        mesh.custom_aabb = AABB(Vector3(-33.,-15.,-31.),Vector3(66.,27.,62.))
        if _drop_buffer.is_empty():
            var rng := RandomNumberGenerator.new()
            rng.seed = 24874
            for i in MAX_DROPS:
                mesh.set_instance_transform(i,Transform3D.IDENTITY)
                mesh.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
            _drop_buffer = mesh.buffer
        else:
            mesh.buffer = _drop_buffer
        _field.multimesh = mesh
        _field.material_override = _fall
    var prefix := _weather.to_lower()
    var snow := _weather == "Snow"
    var density := Config.number("world.weather",prefix+"_density",1.,0.,1.)
    var speed := Config.number("world.weather",prefix+"_speed",1.,.05,4.)
    var amount: float = [.36,.55,.78,1.][clampi(_quality,0,3)]
    _field.multimesh.visible_instance_count = roundi(MAX_DROPS*amount*density*(.64 if snow else 1.))
    _fall.set_shader_parameter("evening",night)
    _fall.set_shader_parameter("snow",snow)
    _fall.set_shader_parameter("speed",speed)
    _fall.set_shader_parameter("size_scale",Config.number("world.weather",prefix+"_size",1.,.1,3.))
    glass.set_shader_parameter("rainfall_speed",speed)
