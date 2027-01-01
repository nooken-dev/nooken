extends Node3D
## World-space precipitation. One instanced draw for the drops, one for impacts.
## The 48 m shelter map is rebuilt on committed layout changes, never on orbit.

const Config := preload("res://config/game_config.gd")
const MODES := ["Clear", "Rain", "Snow"]
const FALL = preload("res://world/weather/fall.gdshader")
const IMPACT = preload("res://world/weather/impact.gdshader")
const SIZE := 256
const WIDTH := 48.
const PPM := SIZE / WIDTH
const ORIGIN := Vector2.ONE * SIZE * .5
const RAIN := [2950, 4060, 5160, 6070]
const SNOW := [1750, 2380, 3140, 3720]
const SPLASH := [384, 638, 896, 1108]

var mode := "Clear"
var _stage
var _active := false
var _quality := -1
var _mask: Image
var _cover: ImageTexture
var _plan: Array = []
var _drops: MultiMeshInstance3D
var _ripples: MultiMeshInstance3D
var _rain := ShaderMaterial.new()
var _splash := ShaderMaterial.new()
var _audio := AudioStreamPlayer.new()
var _clips := {}
var _level := 0.
var _anchor := Vector2.INF
var _cutaway := false


func setup(world: Node3D) -> void:
    if _stage:
        return
    _stage = world
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    _stage.regenerated.connect(_layout)
    _audio.name = "Weather"
    add_child(_audio)
    set_process(false)
    set_weather(str(Config.preferred(_stage.db.settings,"preferences.world","weather",mode,MODES)))
    if not _drops:
        relight()
    Config.watch(self,["world.weather"],_configure)


func _configure() -> void:
    if _drops: _configure_parameters()
    _quality = -1
    if _active: _process(0.)
    relight()


func _configure_parameters() -> void:
    _rain.set_shader_parameter("rain_speed",Config.number("world.weather","rain_speed",1.,.05,4.))
    _rain.set_shader_parameter("snow_speed",Config.number("world.weather","snow_speed",1.,.05,4.))
    _rain.set_shader_parameter("rain_size",Config.number("world.weather","rain_size",1.,.1,3.))
    _rain.set_shader_parameter("snow_size",Config.number("world.weather","snow_size",1.,.1,3.))
    _splash.set_shader_parameter("rain_speed",Config.number("world.weather","rain_speed",1.,.05,4.))


func _exit_tree() -> void:
    # The prop material cache is shared by all island instances. Don't let a
    # snowy session colour a new clear session after a scene reload.
    if _active and is_instance_valid(_stage) and _stage.is_inside_tree():
        _switch(false)


func set_weather(value: String) -> void:
    var next := value.strip_edges().capitalize()
    next = next if next in MODES else MODES[0]
    var changed := mode != next
    mode = next
    if not _stage:
        return
    var outside: bool = _stage.db.outdoors(_stage.db.area)
    var enabled: bool = outside and mode != "Clear"
    if changed or enabled != _active:
        _switch(enabled)


func _switch(enabled: bool) -> void:
    _active = enabled
    set_process(enabled)
    if enabled:
        if _drops == null:
            _build()
        _draw_plan()
        _rain.set_shader_parameter("snow", mode == "Snow")
        _drops.visible = true
        _ripples.visible = mode == "Rain"
        _quality = -1
        _anchor = Vector2.INF
        _play()
        _process(0.)
    else:
        if _drops:
            _drops.visible = false
            _ripples.visible = false
        _audio.stop()
        _audio.stream = null
        _audio.volume_db = -80.
        _level = .0
    relight()


func _layout() -> void:
    var exposed: bool = _stage.db.outdoors(_stage.db.area) and mode != "Clear"
    if _active != exposed:
        _switch(exposed)
    elif _active:
        _draw_plan()


## Stage.lighting already applied the base light and notified room providers.
## Standalone weather changes need a fresh base to avoid accumulating a tint.
func relight(base_ready := false) -> void:
    if not _stage:
        return
    var outside: bool = _stage.db.outdoors(_stage.db.area)
    var region: int = _stage.bay.Region.IDS.find(_stage.bay.region) if outside else 0
    _stage.light.atmosphere.set_shader_parameter("region_id", region)
    if not _drops:
        return
    var visible_weather := _active and outside
    var snow := mode == "Snow"
    var fx := (Vector2.DOWN if snow else Vector2.RIGHT) if visible_weather else Vector2.ZERO
    var dusk: float = _stage.night
    var lighting = _stage.light
    var env: Environment = lighting.env
    var sun: DirectionalLight3D = lighting.daylight
    # A location with its own sky has already set its light and focus.
    # Clear the rain uniforms without replacing that lighting with a room.
    if not base_ready and not _stage.surface: lighting.apply(dusk, not outside)
    if visible_weather:
        var haze := Config.color("world.weather","snow_fog_color",Color("d3e4f1")) if snow else Config.color("world.weather","rain_fog_color",Color("a0bacb"))
        var wash := Config.color("world.weather","snow_light_color",Color("e4eeff")) if snow else Config.color("world.weather","rain_light_color",Color("c6e1f2"))
        sun.light_color = sun.light_color.lerp(wash, .68 * (1. - dusk))
        sun.light_energy *= .77 if snow else .596
        env.ambient_light_color = env.ambient_light_color.lerp(wash, .348 * (1. - dusk))
        env.ambient_light_energy *= 1.071 if snow else 1.034
        env.fog_light_color = env.fog_light_color.lerp(haze.lerp(Color("354469"), dusk), .672)
        env.fog_depth_begin = Config.number("world.weather","fog_start",14.6,0.,40.)
        var minimum := env.fog_depth_begin+1.
        env.fog_depth_end = Config.number("world.weather","snow_fog_end",58.,minimum,170.) if snow else Config.number("world.weather","rain_fog_end",52.,minimum,170.)
        env.fog_density = Config.number("world.weather","fog_density",.944,0.,1.)
    lighting.atmosphere.set_shader_parameter("precipitation", fx)
    _rain.set_shader_parameter("evening", dusk)
    _splash.set_shader_parameter("evening", dusk)
    _stage.ground.material.set_shader_parameter("precipitation", fx)
    _stage.ground.material.set_shader_parameter("weather_cover", _cover)
    _stage.ground.streams.set_weather(fx, _cover)
    _stage.bay.set_weather(fx, _cover)


func _build() -> void:
    _mask = Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
    _mask.fill(Color(0.,0.,0.,0.))
    _cover = ImageTexture.create_from_image(_mask)
    _rain.shader = FALL
    _splash.shader = IMPACT
    _rain.set_shader_parameter("weather_cover", _cover)
    _splash.set_shader_parameter("weather_cover", _cover)
    _drops = _field(L10n.text("Precipitation"), RAIN.back(), _rain, 1)
    _ripples = _field(L10n.text("Impacts"), SPLASH.back(), _splash, 3)
    _configure_parameters()

func prepare_draw() -> void:
    if not _drops: _build()
    var samples: Array[MultiMeshInstance3D] = []
    if not _active: samples.append(_drops)
    if not _active or mode != "Rain": samples.append(_ripples)
    if samples.is_empty(): return
    for field in samples:
        field.multimesh.visible_instance_count = 1
        field.show()
    # No weather settings, fog, shelter map or audio change during this draw.
    await RenderingServer.frame_post_draw
    for field in samples:
        field.hide()
        field.multimesh.visible_instance_count = -1


func _field(label: String, count: int, paint: ShaderMaterial, quads: int) -> MultiMeshInstance3D:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for part in quads:
        for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ONE, Vector2.DOWN, Vector2.ZERO]:
            surface.set_uv(uv)
            surface.add_vertex(Vector3(uv.x-.5, .5-uv.y, part))
    surface.index()
    var mesh := surface.commit()
    mesh.surface_set_material(0, paint)
    var field := MultiMesh.new()
    field.mesh = mesh
    field.transform_format = MultiMesh.TRANSFORM_3D
    field.use_custom_data = true
    field.instance_count = count
    var seed_data := PackedFloat32Array()
    seed_data.resize(count*16)
    var stream := RandomNumberGenerator.new()
    # The same seeds give each ring the exact impact point of its rain stroke.
    stream.seed = 620185
    for i in count:
        var j := i*16
        seed_data[j] = 1.
        seed_data[j+5] = 1.
        seed_data[j+10] = 1.
        for k in range(12, 16):
            seed_data[j+k] = stream.randf()
    field.buffer = seed_data
    field.custom_aabb = AABB(Vector3(-76., -1.6, -76.), Vector3(152., 12.1, 152.))
    var layer := MultiMeshInstance3D.new()
    layer.name = label
    layer.multimesh = field
    layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    layer.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    add_child(layer)
    return layer


func _draw_plan() -> void:
    var next := []
    for id: String in _stage.boxes:
        var data: Dictionary = _stage.boxes[id]
        var kind: String = data.kind
        var box: AABB = data.box
        var half := Vector2(box.size.x, box.size.z)*.5
        var at := Vector2(data.center.x, data.center.z)
        var height: float = data.center.y + box.size.y*.5
        var round_base := false
        var dry := .0
        match kind:
            "roof":
                half += Vector2.ONE*.163
                dry = 1.
            "house", "shop", "winter_chalet", "gingerbread_house":
                half += Vector2(.312, .333)
                dry = 1.
            "parasol":
                half = Vector2.ONE*1.291
                height = 2.372
                dry = .914
                round_base = true
            "pear_tree", "fir", "cherry_tree":
                half = Vector2.ONE*(.929 if kind=="fir" else 1.144)
                height = 2.571
                dry = .283
                round_base = true
            "desk", "table", "tea_table", "workbench", "yule_table":
                dry = .576
            "koi_pond":
                height = .226
                round_base = true
            _:
                continue
        var pose: Transform3D = data.inv.affine_inverse()
        next.append([at, half, pose.basis.get_euler().y, height, dry, round_base, kind == "roof"])
    if _plan == next:
        return
    _plan = next
    _mask.fill(Color(0.,0.,0.,0.))
    # Fill roof cells last so a tree or table never overrides a shelter.
    for protected in [false, true]:
        for item: Array in next:
            if (item[4] == 1.) == protected:
                _stamp(item[0], item[1], item[2], item[3], item[4], item[5], item[6])
    _cover.update(_mask)


# R = obstacle height. G = dryness. B = no ground impacts. A = cutaway roof.
func _stamp(at: Vector2, half: Vector2, yaw: float, height: float, dry: float, rounded: bool, roof: bool) -> void:
    var center := at*PPM + ORIGIN
    var u := Vector2.from_angle(-yaw)
    var v := u.orthogonal()
    var ext := half*PPM
    var span := ext if rounded else u.abs()*ext.x + v.abs()*ext.y
    var lo := Vector2i((center-span).floor()).maxi(0)
    var hi := Vector2i((center+span).ceil()).mini(SIZE)
    var color := Color(clampf((height+.046)/8.,.0,1.), dry, 1., 1. if roof else .0)
    if not rounded and absf(u.x*u.y)<.0001:
        _mask.fill_rect(Rect2i(lo,hi-lo), color)
        return
    for z in range(lo.y,hi.y):
        for x in range(lo.x,hi.x):
            var point := Vector2(x+.5,z+.5)-center
            if rounded:
                if (point/ext).length_squared()>1.:
                    continue
            elif absf(point.dot(u))>ext.x+.5 or absf(point.dot(v))>ext.y+.5:
                continue
            _mask.set_pixel(x,z,color)


func is_sheltered(at: Vector2) -> bool:
    if not _active or not _mask:
        return false
    var point := Vector2i((at*PPM+ORIGIN).floor())
    return point.x>=0 and point.y>=0 and point.x<SIZE and point.y<SIZE and _mask.get_pixelv(point).g>.8


func _play() -> void:
    _audio.stop()
    _level = .0
    if not _clips.has(mode):
        var source := "winter" if mode == "Snow" else "rainfall"
        var clip := load("res://world/weather/%s.ogg" % source).duplicate() as AudioStreamOggVorbis
        clip.loop = true
        _clips[mode] = clip
    _audio.stream = _clips[mode]
    _audio.volume_db = -80.


func _under_cutaway() -> bool:
    if _stage.hide_roofs:
        return true
    for id: String in _stage.hidden:
        if _stage.boxes.has(id) and _stage.boxes[id].kind == "roof":
            return true
    return false


func _process(delta: float) -> void:
    if not _active:
        return
    var quality: int = clampi(_stage.light.quality, 0, 3)
    if quality != _quality:
        _quality = quality
        var rain := Config.number("world.weather","rain_density",1.,0.,1.)
        var snow := Config.number("world.weather","snow_density",1.,0.,1.)
        var spray := Config.number("world.weather","splash_density",1.,0.,1.)
        _drops.multimesh.visible_instance_count = roundi(SNOW[quality]*snow if mode=="Snow" else RAIN[quality]*rain)
        _ripples.multimesh.visible_instance_count = mini(roundi(SPLASH[quality]*spray),roundi(RAIN[quality]*rain))
    var rendering := not get_viewport().disable_3d
    if _drops.visible != rendering:
        _drops.visible = rendering
        _ripples.visible = rendering and mode == "Rain"
    if rendering:
        var center := Vector2(_stage.look.x, _stage.look.z)
        if center != _anchor:
            _anchor = center
            _rain.set_shader_parameter("focus", center)
            if mode == "Rain":
                _splash.set_shader_parameter("focus", center)
        var revealed := _under_cutaway()
        if _cutaway != revealed:
            _cutaway = revealed
            _rain.set_shader_parameter("cutaway", revealed)
    var gain := clampf(float(Config.preferred(_stage.db.settings,"preferences.sound","ambience",.57)), 0., 1.)
    gain *= Config.number("world.weather","ambience_gain",1.,0.,2.)
    if _stage.sound:gain*=_stage.sound.ambience_scale()
    if gain<.0001:
        if _audio.playing:
            _audio.stop()
        _level = .0
        _audio.volume_db = -80.
        return
    if is_sheltered(_stage.db.player):
        gain *= Config.number("world.weather","shelter_gain",.314,0.,1.)
    _level = lerpf(_level, gain, 1.-exp(-4.8*delta))
    _audio.volume_db = linear_to_db(maxf(.0001,_level))
    if not _audio.playing and is_inside_tree():
        _audio.play()
