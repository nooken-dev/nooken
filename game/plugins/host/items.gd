extends RefCounted
## Bundled item definitions also serve existing saves when a plugin is disabled.
const Meetings := preload("res://plugins/bundled/meetings/kit.gd")
const PROVIDERS := [Meetings]
const PORTRAITS := Meetings.PORTRAITS
static var _kits: Dictionary[String, GDScript] = {}


# First-party kits stay available to read saved objects across disable/enable.
# Catalog availability is checked per profile by State.
static func register_kit(kit: GDScript) -> void:
    for kind: String in kit.IDS: _kits[kind] = kit


static func make(kind: String, style: int) -> Node3D:
    if _kits.has(kind): return _kits[kind].make(kind, style)
    for provider: GDScript in PROVIDERS:
        if kind in provider.KINDS: return provider.make(kind, style)
    return null


static func portrait(kind: String, style: int, cell: int) -> Texture2D:
    if _kits.has(kind): return _kits[kind].icon(kind, style)
    for provider: GDScript in PROVIDERS:
        if kind in provider.PORTRAITS: return provider.portrait(kind, style, cell)
    return null


static func item_portrait(item: Dictionary) -> String:
    for provider: GDScript in PROVIDERS:
        var kind: String = provider.item_portrait(item)
        if kind: return kind
    return item.kind


static func update_model(node: Node3D, item: Dictionary) -> bool:
    for provider: GDScript in PROVIDERS:
        if provider.update_model(node, item): return true
    return false


static func size(item: Dictionary, desc: Dictionary) -> Array:
    for provider: GDScript in PROVIDERS:
        if item.kind in provider.KINDS: return provider.item_size(item, desc)
    return desc.size


static func merge_catalog(catalog: Dictionary) -> void:
    for provider: GDScript in PROVIDERS:
        catalog.merge(JSON.parse_string(FileAccess.get_file_as_string(provider.CATALOG)))
