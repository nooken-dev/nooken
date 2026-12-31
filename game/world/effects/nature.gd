extends Node3D
## Wind reaches both passes of an animated mesh, including any cutaway
## materials created after the setting changes. The other effects live outdoors.

const WIND := &"nooken_vertex_wind"
const HEADING := &"nooken_wind_heading"
const MEADOW_MASK := 1 << 18
# Stay within Mobile's eight decals per mesh. Leave the path to the pier clear.
const PATCHES := [
    Vector2(-2.1, 5.8), Vector2(3.4, 2.6), Vector2(-6.7, -1.2), Vector2(8.9, -5.8),
    Vector2(-14.3, 8.6), Vector2(12.1, 10.9), Vector2(-10.2, -10.5), Vector2(1.7, -12.4),
]

var _wind := 1.
var _heading := Vector2.RIGHT
var _patch_scale := 1.
var _pollen_scale := 1.
var _pollen_speed := 1.
var _opacity := 0.
var _density := 0.
var _bay: Node3D
var _decals: Array[Decal] = []
var _pollen: GPUParticles3D
# Share the stamp, mesh and particle material across fresh emitters and
# projections. Compare can free the nodes without rebuilding their resources.
var _leaf_stamp: Texture2D
var _drift: ParticleProcessMaterial
var _mote: QuadMesh


func apply(stage, overrides: Dictionary, reduced_motion: bool) -> void:
    var wind := clampf(float(overrides.get("vertex_wind", 50)) / 50., 0., 2.)
    if reduced_motion and overrides.has("vertex_wind"):
        wind = 0.
    if _wind != wind:
        _wind = wind
        RenderingServer.global_shader_parameter_set(WIND, wind)
    var direction := Vector2.from_angle((overrides.get("wind_heading",50)-50.) * TAU / 100.)
    if _heading != direction:
        _heading = direction
        RenderingServer.global_shader_parameter_set(HEADING, direction)
    var opacity := clampf(float(overrides.get("decals", 0)) / 100., 0., 1.)
    if RenderingServer.get_current_rendering_method() == "gl_compatibility":
        opacity = 0.
    var density := 0. if reduced_motion else clampf(float(overrides.get("gpu_particles", 0)) / 100., 0., 1.)
    # Reuse the same GPU emitter, quad and eight decal projections while tuning.
    var patch_scale := .4 + .012 * float(overrides.get("decal_size",50))
    var pollen_scale := .25 + .015 * float(overrides.get("pollen_size",50))
    var pollen_speed := .02 * float(overrides.get("pollen_speed",50))
    if _density == density and _opacity == opacity and _patch_scale == patch_scale \
            and _pollen_scale == pollen_scale and _pollen_speed == pollen_speed:
        return
    _patch_scale = patch_scale
    _pollen_scale = pollen_scale
    _pollen_speed = pollen_speed
    _density = density
    _opacity = opacity
    _bay = stage.bay
    if not stage.regenerated.is_connected(_refresh):
        stage.regenerated.connect(_refresh)
    _refresh()
    if _opacity == 0. and _density == 0.:
        stage.regenerated.disconnect(_refresh)


func _exit_tree() -> void:
    if _wind != 1.:
        RenderingServer.global_shader_parameter_set(WIND, 1.)
    if _heading != Vector2.RIGHT:
        RenderingServer.global_shader_parameter_set(HEADING, Vector2.RIGHT)


func _refresh() -> void:
    # Stage applies graphics before Bay builds the terrain on first load.
    var meadow := _bay.get_node_or_null("Meadow") as MeshInstance3D
    if not meadow:
        return
    if _bay.visible and _opacity > 0.:
        if _decals.is_empty():
            meadow.layers |= MEADOW_MASK
            _scatter_leaves()
        for i in _decals.size():
            var patch := _decals[i]
            patch.albedo_mix = _opacity
            patch.size = Vector3(3.4 * _patch_scale, .12, (2.7 + .3 * (i % 4)) * _patch_scale)
    elif not _decals.is_empty():
        meadow.layers &= ~MEADOW_MASK
        for patch in _decals:
            patch.free()
        _decals.clear()
    if _bay.visible and _density > 0.:
        if not _pollen:
            _pollen = _make_pollen()
            add_child(_pollen)
        _pollen.amount_ratio = _density
        _pollen.speed_scale = _pollen_speed
        (_mote.material as ShaderMaterial).set_shader_parameter("mote_scale", _pollen_scale)
    elif _pollen:
        _pollen.free()
        _pollen = null


func _scatter_leaves() -> void:
    if not _leaf_stamp: _leaf_stamp = _leaf_texture()
    for i in PATCHES.size():
        var at: Vector2 = PATCHES[i]
        var patch := Decal.new()
        patch.texture_albedo = _leaf_stamp
        patch.cull_mask = MEADOW_MASK
        patch.position = Vector3(at.x, 0., at.y)
        patch.rotation.y = i * 2.4
        patch.distance_fade_enabled = true
        patch.distance_fade_begin = 20.
        patch.distance_fade_length = 9.
        add_child(patch)
        _decals.append(patch)


# One shared stamp of ochre and lime leaves. A lighter half along the
# midrib keeps the folds legible against the meadow at walking distance.
func _leaf_texture() -> Texture2D:
    var image := Image.create(256, 256, false, Image.FORMAT_RGBA8)
    var rng := RandomNumberGenerator.new()
    rng.seed = 7681
    for i in 24:
        var center := Vector2i(Vector2(128., 128.) + Vector2.from_angle(i * 2.4) * rng.randf_range(24., 112.))
        var angle := rng.randf() * TAU
        var radius := rng.randf_range(5., 10.)
        var tint := Color("edaf46").lerp(Color("cad75a"), rng.randf())
        for y in range(-10, 11):
            for x in range(-10, 11):
                var p := Vector2(x, y).rotated(angle) / radius
                if p.x * p.x + absf(p.y) * 2.1 < 1.:
                    image.set_pixelv(center + Vector2i(x, y), tint if p.y > 0. else tint.darkened(.22))
    image.fix_alpha_edges()
    return ImageTexture.create_from_image(image)


func _prepare_pollen() -> void:
    _drift = ParticleProcessMaterial.new()
    _drift.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
    _drift.emission_box_extents = Vector3(20., 1.5, 16.)
    _drift.direction = Vector3(.9, .2, .3)
    _drift.spread = 25.
    _drift.initial_velocity_min = .15
    _drift.initial_velocity_max = .46
    _drift.gravity = Vector3(0., .014, 0.)
    _drift.scale_min = .55
    _drift.scale_max = 1.25
    var paint := ShaderMaterial.new()
    paint.shader = load("res://world/effects/pollen.gdshader")
    _mote = QuadMesh.new()
    _mote.size = Vector2.ONE * .085
    _mote.material = paint


func _make_pollen() -> GPUParticles3D:
    if not _drift: _prepare_pollen()
    var pollen := GPUParticles3D.new()
    pollen.name = "Pollen"
    pollen.position = Vector3(-.7, 1.9, 0.)
    pollen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    pollen.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    pollen.visibility_aabb = AABB(Vector3(-21., -3., -18.), Vector3(44., 7., 37.))
    pollen.process_material = _drift
    pollen.draw_pass_1 = _mote
    pollen.amount = 384
    pollen.lifetime = 5.
    pollen.fixed_fps = 20
    pollen.preprocess = .8
    return pollen
