extends RefCounted
## Only explicit overrides are saved. Switching quality can still change all
## untouched effects, and viewing the preset never writes to the profile.
const Config := preload("res://config/game_config.gd")
const SECTION := "preferences.graphics_effects"
const KEY := "graphics_effects"
const GROUPS := ["Lighting", "Surfaces", "Nature", "Camera"]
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
    {"id": "vertex_wind", "label": "Vertex wind", "group": "Nature", "hint": "Sway grass and foliage in the breeze.", "amount": "Sway"},
    {"id": "gerstner_waves", "label": "Gerstner waves", "group": "Nature", "hint": "Raise rolling crests on the sea.", "amount": "Wave height"},
    {"id": "caustics", "label": "Caustics", "group": "Nature", "hint": "Cast ripples of light in shallow water.", "amount": "Brightness"},
    {"id": "planar_reflections", "label": "Planar reflections", "group": "Nature", "hint": "Mirror the island in the sea. Higher GPU cost.", "amount": "Reflection"},
    {"id": "gpu_particles", "label": "GPU particles", "group": "Nature", "hint": "Drift pollen across the meadow.", "amount": "Density"},
    {"id": "tone_mapping", "label": "Tone mapping", "group": "Camera", "hint": "Compress bright highlights with the ACES curve.", "amount": "White point"},
    {"id": "color_grading", "label": "Color grading", "group": "Camera", "hint": "Adjust contrast and saturation together.", "amount": "Strength"},
    {"id": "depth_of_field", "label": "Depth of field", "group": "Camera", "hint": "Blur distant scenery. Overrides Distance blur.", "amount": "Blur"},
    {"id": "camera_damping", "label": "Camera damping", "group": "Camera", "hint": "Smooth camera turns, zoom and follow movement.", "amount": "Smoothing"}
]


static func groups() -> Array:
    return GROUPS


static func entries() -> Array:
    return ENTRIES


static func saved(settings: Dictionary) -> Dictionary:
    var stored: Variant = settings.get(KEY)
    var result := {}
    if stored is Dictionary:
        for effect: Dictionary in ENTRIES:
            var value: Variant = stored.get(effect.id)
            if (value is int or value is float) and is_finite(value) and value >= 0:
                result[effect.id] = roundi(minf(value, 100.))
    return result


static func managed(id: String) -> bool:
    return Config.prefers_file(SECTION, id) and Config.integer(SECTION, id, -1) >= 0


static func values(settings: Dictionary) -> Dictionary:
    var result := saved(settings)
    for effect: Dictionary in ENTRIES:
        var level := Config.integer(SECTION, effect.id, -1, -1, 100)
        if level >= 0 and (not result.has(effect.id) or Config.prefers_file(SECTION, effect.id)):
            result[effect.id] = level
    return result


static func defaults(stage) -> Dictionary:
    var blur: bool = Config.preferred(stage.db.settings, "preferences.display", "focus", true)
    var result: Dictionary = stage.light.effect_defaults(blur)
    result.merge({
        "pbr_materials": 50, "normal_mapping": 50, "procedural_noise": 50,
        "subsurface_scattering": 0, "fresnel_rim_light": 0, "decals": 0,
        "vertex_wind": 50, "gerstner_waves": 0, "caustics": 50 if stage.bay.region == "coral" else 0,
        "planar_reflections": 0, "gpu_particles": 0, "camera_damping": 50,
    })
    return result


static func unavailable(stage, id: String) -> String:
    if managed(id): return L10n.text("Managed by the game configuration.")
    if id == "decals" and stage.light.compatibility:
        return L10n.text("Requires Forward+ or Mobile.")
    if id in ["gpu_particles", "vertex_wind"] and Config.preferred(stage.db.settings, "preferences.display", "reduced_motion", false):
        return L10n.text("Turn off Reduce motion to try this effect.")
    if id in ["decals", "gpu_particles", "gerstner_waves", "caustics", "planar_reflections"] and not stage.bay.visible:
        return L10n.text("Try this outdoors on an island.")
    return stage.light.effect_unavailable(id)
