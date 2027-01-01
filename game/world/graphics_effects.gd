extends RefCounted
## Only explicit overrides are saved. Switching quality can still change all
## untouched effects, and viewing the preset never writes to the profile.
const Config := preload("res://config/game_config.gd")
const SECTION := "preferences.graphics_effects"
const KEY := "graphics_effects"
const GROUPS := ["Lighting", "Surfaces", "Nature", "Water", "Camera"]
const ENTRIES := [
    {"id": "hdr_lighting", "label": "HDR lighting", "group": "Lighting", "hint": "Lift sunlit highlights with adaptive exposure.", "amount": "Exposure"},
    {"id": "soft_shadows", "label": "Soft shadows", "group": "Lighting", "hint": "Soften the edges of sun shadows.", "amount": "Softness"},
    {"id": "ambient_occlusion", "label": "Ambient occlusion", "group": "Lighting", "hint": "Darken corners and contact points.", "amount": "Strength"},
    {"id": "global_illumination", "label": "Global illumination", "group": "Lighting", "hint": "Bounce light between visible surfaces. Higher GPU cost.", "amount": "Light bounce"},
    {"id": "emissive_bloom", "label": "Emissive bloom", "group": "Lighting", "hint": "Spread a soft glow around bright lights.", "amount": "Intensity"},
    {"id": "volumetric_fog", "label": "Volumetric fog", "group": "Lighting", "hint": "Catch sunlight in the mist. Higher GPU cost.", "amount": "Density"},
    {"id": "pbr_materials", "label": "PBR materials", "group": "Surfaces", "hint": "Vary highlights on painted wood, metal and fabric.", "amount": "Reflectivity"},
    {"id": "normal_mapping", "label": "Normal mapping", "group": "Surfaces", "hint": "Reveal fine relief on characters and painted objects.", "amount": "Depth"},
    {"id": "procedural_noise", "label": "Procedural noise", "group": "Surfaces", "hint": "Vary wood grain and the texture of painted surfaces.", "amount": "Grain"},
    {"id": "subsurface_scattering", "label": "Subsurface scattering", "group": "Surfaces", "hint": "Diffuse light through organic surfaces.", "amount": "Diffusion"},
    {"id": "fresnel_rim_light", "label": "Fresnel rim light", "group": "Surfaces", "hint": "Highlight silhouettes as you turn the camera.", "amount": "Brightness"},
    {"id": "decals", "label": "Decals", "group": "Surfaces", "hint": "Scatter patches of fallen leaves on the meadow.", "amount": "Opacity"},
    {"id": "ground_detail", "label": "Ground detail", "group": "Surfaces", "hint": "Bring out texture in grass, sand, paths and floors.", "amount": "Texture"},
    {"id": "vertex_wind", "label": "Vertex wind", "group": "Nature", "hint": "Sway grass and foliage in the breeze.", "amount": "Sway"},
    {"id": "gpu_particles", "label": "GPU particles", "group": "Nature", "hint": "Drift pollen across the meadow.", "amount": "Density"},
    {"id": "gerstner_waves", "label": "Gerstner waves", "group": "Water", "hint": "Raise rolling crests on the sea.", "amount": "Wave height"},
    {"id": "shoreline", "label": "Shoreline", "group": "Water", "hint": "Blend the shallows into wet sand and moving foam.", "amount": "Blend"},
    {"id": "caustics", "label": "Caustics", "group": "Water", "hint": "Cast ripples of light in shallow water.", "amount": "Brightness"},
    {"id": "planar_reflections", "label": "Planar reflections", "group": "Water", "hint": "Mirror the island in the sea. Higher GPU cost.", "amount": "Reflection"},
    {"id": "tone_mapping", "label": "Tone mapping", "group": "Camera", "hint": "Compress bright highlights with the ACES curve.", "amount": "White point"},
    {"id": "color_grading", "label": "Color grading", "group": "Camera", "hint": "Adjust contrast and saturation together.", "amount": "Strength"},
    {"id": "depth_of_field", "label": "Depth of field", "group": "Camera", "hint": "Blur distant scenery. Overrides Distance blur.", "amount": "Blur"},
    {"id": "camera_damping", "label": "Camera damping", "group": "Camera", "hint": "Smooth camera turns, zoom and follow movement.", "amount": "Smoothing"},
]

# All controls use one flat preference key so a file can lock a single slider.
const TUNING := {
    "hdr_lighting": [
        {"id": "hdr_response", "label": "Adaptation speed", "hint": "Set how quickly exposure follows a change in light.", "default": 50},
    ],
    "soft_shadows": [
        {"id": "shadow_distance", "label": "Shadow distance", "hint": "Choose how far away the sun still casts shadows.", "default": 50},
    ],
    "ambient_occlusion": [
        {"id": "ao_radius", "label": "Contact radius", "hint": "Widen the shading around objects and corners.", "default": 50},
    ],
    "global_illumination": [
        {"id": "gi_radius", "label": "Bounce radius", "hint": "Gather reflected light from a wider area.", "default": 50},
    ],
    "emissive_bloom": [
        {"id": "bloom_emission", "label": "Lamp brightness", "hint": "Brighten lit windows and lamps before glow is applied.", "default": 50},
        {"id": "bloom_threshold", "label": "Threshold", "hint": "Raise the cutoff to keep glow on the brightest lights.", "default": 50},
        {"id": "bloom_spread", "label": "Halo width", "hint": "Spread light farther from the source.", "default": 50},
    ],
    "volumetric_fog": [
        {"id": "fog_range", "label": "Fog range", "hint": "Extend the mist farther into the distance.", "default": 50},
        {"id": "fog_sunlight", "label": "Sun scattering", "hint": "Catch more sunlight in the mist.", "default": 50},
        {"id": "fog_sky", "label": "Sky coverage", "hint": "Blend the sky into the fog at the horizon.", "default": 50},
    ],
    "pbr_materials": [
        {"id": "pbr_roughness", "label": "Roughness", "hint": "Soften sharp reflections on painted surfaces.", "default": 50},
    ],
    "normal_mapping": [
        {"id": "normal_scale", "label": "Relief scale", "hint": "Adjust the size of the raised surface pattern.", "default": 50},
    ],
    "procedural_noise": [
        {"id": "noise_scale", "label": "Grain scale", "hint": "Adjust the size of the grain in painted textures.", "default": 50},
    ],
    "subsurface_scattering": [
        {"id": "scattering_depth", "label": "Light penetration", "hint": "Adjust how far light travels through the surface.", "default": 50},
    ],
    "fresnel_rim_light": [
        {"id": "rim_width", "label": "Rim width", "hint": "Widen highlights along the edges of objects.", "default": 50},
    ],
    "decals": [
        {"id": "decal_size", "label": "Patch size", "hint": "Change the area covered by each cluster of leaves.", "default": 50},
    ],
    "ground_detail": [
        {"id": "ground_scale", "label": "Texture scale", "hint": "Change the size of grain and brush marks on the ground.", "default": 50},
        {"id": "ground_wetness", "label": "Wetness", "hint": "Deepen damp colors and soften dry patches.", "default": 50},
    ],
    "vertex_wind": [
        {"id": "wind_heading", "label": "Wind direction", "hint": "Turn the breeze across the grass and trees.", "default": 50},
    ],
    "gpu_particles": [
        {"id": "pollen_size", "label": "Particle size", "hint": "Make individual pollen grains easier to see.", "default": 50},
        {"id": "pollen_speed", "label": "Drift speed", "hint": "Set how fast pollen floats across the meadow.", "default": 50},
    ],
    "gerstner_waves": [
        {"id": "wave_speed", "label": "Wave speed", "hint": "Set how fast the crests travel.", "default": 50},
        {"id": "wave_length", "label": "Wavelength", "hint": "Change the spacing between crests.", "default": 50},
    ],
    "shoreline": [
        {"id": "shore_width", "label": "Shallows width", "hint": "Widen the transition from sand to open water.", "default": 50},
        {"id": "shore_foam", "label": "Foam", "hint": "Adjust the pale foam along the waterline.", "default": 50},
    ],
    "caustics": [
        {"id": "caustic_scale", "label": "Ripple scale", "hint": "Adjust the size of the light patterns in the shallows.", "default": 50},
        {"id": "caustic_speed", "label": "Ripple speed", "hint": "Change how fast the light patterns move.", "default": 50},
    ],
    "planar_reflections": [
        {"id": "reflection_resolution", "label": "Mirror resolution", "hint": "Trade sharpness for GPU time. The midpoint suits your GPU.", "default": 50},
        {"id": "reflection_refresh", "label": "Refresh rate", "hint": "Raise for smoother turns. The mirror slows when still.", "default": 50},
    ],
    "tone_mapping": [
        {"id": "tone_exposure", "label": "Scene exposure", "hint": "Brighten or darken the scene before tone mapping.", "default": 50},
    ],
    "color_grading": [
        {"id": "grade_saturation", "label": "Saturation", "hint": "Adjust color from muted to vivid.", "default": 50},
        {"id": "grade_contrast", "label": "Contrast", "hint": "Increase the difference between light and dark tones.", "default": 50},
    ],
    "depth_of_field": [
        {"id": "focus_distance", "label": "Focus distance", "hint": "Move the sharp area closer to or beyond the player.", "default": 50},
        {"id": "focus_transition", "label": "Blur transition", "hint": "Soften the change from sharp to blurred scenery.", "default": 50},
    ],
    "camera_damping": [
        {"id": "turn_damping", "label": "Turn smoothing", "hint": "Ease camera rotation and zoom separately from walking.", "default": 50},
        {"id": "follow_damping", "label": "Follow smoothing", "hint": "Set how gently the camera follows the player.", "default": 50},
    ],
}


static func groups() -> Array:
    return GROUPS


static func entries() -> Array:
    return ENTRIES


static func tuning(id: String) -> Array:
    return TUNING.get(id, [])


static var _parent := _index_controls()
static var _file_revision := -1
static var _file_defaults := {}
static var _file_locks := {}


static func _index_controls() -> Dictionary:
    var result := {}
    for id: String in TUNING:
        result[id] = id
        for detail: Dictionary in TUNING[id]:
            result[detail.id] = id
    return result


static func saved(settings: Dictionary) -> Dictionary:
    var stored: Variant = settings.get(KEY)
    var result := {}
    if stored is Dictionary:
        for id in stored:
            if not _parent.has(id): continue
            var value: Variant = stored[id]
            if (value is int or value is float) and is_finite(value) and value >= 0:
                result[id] = roundi(minf(value, 100.))
    return result


# Slider steps share the same TOML snapshot. Replacing the config or changing
# profiles also advances its revision, even without a changed signal.
static func _read_file_levels() -> void:
    if _file_revision == Config.revision: return
    _file_defaults.clear()
    _file_locks.clear()
    for id: String in _parent:
        var level := Config.integer(SECTION, id, -1, -1, 100)
        if level < 0: continue
        if Config.prefers_file(SECTION, id): _file_locks[id] = level
        else: _file_defaults[id] = level
    _file_revision = Config.revision


static func managed(id: String) -> bool:
    _read_file_levels()
    return _file_locks.has(id)


static func values(settings: Dictionary) -> Dictionary:
    _read_file_levels()
    var result := saved(settings)
    result.merge(_file_defaults)
    result.merge(_file_locks, true)
    return result


# Keep the last tuning values while a switch is off. An inherited effect may
# also turn on or off when the quality preset changes.
static func active(settings: Dictionary, stage) -> Dictionary:
    var result := values(settings)
    var preset := {}
    for id: String in result.keys():
        var parent: String = _parent[id]
        if parent == id: continue
        if not result.has(parent):
            if preset.is_empty(): preset = defaults(stage)
            if preset[parent] > 0: result[parent] = preset[parent]
        if not result.get(parent, 0): result.erase(id)
    return result


static func defaults(stage) -> Dictionary:
    var blur: bool = Config.preferred(stage.db.settings, "preferences.display", "focus", true)
    var result: Dictionary = stage.light.effect_defaults(blur)
    result.merge({
        "pbr_materials": 50, "normal_mapping": 50, "procedural_noise": 50,
        "subsurface_scattering": 0, "fresnel_rim_light": 0, "decals": 0,
        "vertex_wind": 50, "gerstner_waves": 0, "caustics": 50 if stage.bay.region == "coral" else 0,
        "planar_reflections": 0, "gpu_particles": 0, "camera_damping": 50,
        "shoreline": 50, "ground_detail": 50,
    })
    for details: Array in TUNING.values():
        for detail: Dictionary in details:
            result[detail.id] = detail["default"]
    return result


static func unavailable(stage, id: String) -> String:
    if managed(id): return L10n.text("Managed by the game configuration.")
    var parent: String = _parent.get(id, id)
    if parent == "decals" and stage.light.compatibility:
        return L10n.text("Requires Forward+ or Mobile.")
    var motion_only := parent in ["gpu_particles", "vertex_wind"] or id in ["wave_speed", "caustic_speed"]
    if motion_only and Config.preferred(stage.db.settings, "preferences.display", "reduced_motion", false):
        return L10n.text("Turn off Reduce motion to try this effect.")
    if parent in ["decals", "gpu_particles", "gerstner_waves", "caustics", "planar_reflections", "shoreline"] and not stage.bay.visible:
        return L10n.text("Try this outdoors on an island.")
    return stage.light.effect_unavailable(parent)
