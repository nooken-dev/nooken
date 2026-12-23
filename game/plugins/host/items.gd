extends RefCounted
## First-party item models remain registered when their plugin is disabled.
static var _kits: Dictionary[String, GDScript] = {}


# First-party kits stay available to read saved objects across disable/enable.
# Catalog availability is checked per profile by State.
static func register_kit(kit: GDScript) -> void:
    for kind: String in kit.IDS: _kits[kind] = kit


static func make(kind: String, style: int) -> Node3D:
    if _kits.has(kind): return _kits[kind].make(kind, style)
    return null


static func portrait(kind: String, style: int) -> Texture2D:
    if _kits.has(kind): return _kits[kind].icon(kind, style)
    return null
