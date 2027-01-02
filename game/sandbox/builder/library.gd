extends RefCounted
## The sandbox uses a small selection of the Builder catalog without an island save.
const Kit := preload("res://features/objects/kit.gd")

# Full local X/Z dimensions in metres, matching platform/bridge/catalog.json.
const ENTRIES := {
    "desk": {"title": "Oak workbench", "icon": "desk", "footprint": Vector2(2.52, 1.)},
    "chair": {"title": "Studio chair", "icon": "chair", "footprint": Vector2(.84, .80)},
    "lamp_desk": {"title": "Reading lamp", "icon": "lamp_desk", "footprint": Vector2(.44, .40)},
    "plant": {"title": "Potted palm", "icon": "plant", "footprint": Vector2(.62, .62)},
    "radio": {"title": "Stereo", "icon": "radio", "footprint": Vector2(.71, .38)},
}


static func make(id: String) -> Node3D:
    return Kit.make(id) if ENTRIES.has(id) else null
