extends RefCounted
## A file is sometimes a whole Blender library. Keep its path loadable and use
## the fragment of the catalogue ID to identify an assembly within it.
const Wardrobe := preload("res://world/people/agent_wardrobe.gd")
const Holiday := preload("res://world/holiday_content.gd")
const Motifs := preload("res://features/patterns/motifs.gd")
const EXTERNAL := "res://plugins/external/"
const SAMPLES := "res://assets/art/samples/addons/"
const GROUPS := {
    "features/objects/meshes": "Objects", "features/objects/furniture": "Conference",
    "features/objects/assets": "Workshop", "features/workshop/meshes": "Workshop",
    "features/interiors": "Interiors", "features/garden": "Garden",
    "features/patterns": "Patterns", "world/props": "Building",
    "world/ecology": "Wildlife", "world/regions": "Regions", "world/streams": "Streams",
    "world/scenery": "Scenery", "world/scenery/coast": "Coast",
}
const BUILDING := ["arch", "gate", "wall", "door", "window", "house", "shop", "fence"]
const DEVICES := ["tv", "computer", "lamp_desk", "keyboard", "tuner", "fan", "hub", "radio"]
const FIXED_PAINT := ["fence", "printer", "dinghy", "pier", "lamp", "shingle", "sloop",
    "starfish", "cloud", "parcel", "waterline"]
const ANGLES := {
    "wristwatch": Vector2(-66., 17.), "pushpin": Vector2(67., 24.),
    "terminal": Vector2(-151., 28.), "throat": Vector2(0., 0.),
    "firmament": Vector2(162., 7.), "tide": Vector2(0., 70.),
    "gull": Vector2(34., 28.), "new_year_stars": Vector2(12., 8.),
}
const LABELS := {
    "cabinet": "Index cabinet", "enamel": "Enamel compass", "link": "Link compass",
    "nas": "Network storage", "wall_cinema": "Wall cinema", "tv": "Television",
    "meeting_tv": "Meeting TV", "usb": "USB drive", "pdf": "PDF document",
    "model": "Model display", "lamp_desk": "Desk lamp", "mist": "Misty Inlet",
    "peaks": "Alpine peaks", "pier": "Ferry pier", "spring": "Waterfall",
    "pear_tree_near": "Pear tree · near", "wristwatch": "Landside Watch",
    "visor": "VR headset", "pendant": "Tailscale pendant", "print_bed": "Snapmaker print bed",
    "messenger": "Hermes", "kitt_portal": "Kitt · courier", "harbor-robot": "Harbor Robot",
    "harbor-notes": "Harbor Notes · marker", "glass_tap": "Glass tap",
    "office_teleport": "Teleport doorway", "regolith": "Moon surface",
    "control": "Request buttons", "review": "Review button", "tide": "Ocean",
    "moon_solar": "Solar panel", "moon_dish": "Relay dish", "tread": "Rover track",
    "visor_fit": "Visor clearance", "office_coffee": "Coffee station",
    "office_conference": "Conference table", "office_cooler": "Water cooler",
    "office_supplies": "Desk supplies", "lamp": "Street lamp", "disc": "Optical disc",
}
const TOP := ["rug", "crest_rug", "snowflake_rug", "toy_train", "cookie_plate", "keypad",
    "keyboard", "waterline", "meadow", "tide", "usb", "disc", "handout", "koi_pond",
    "stepping_stones", "picnic", "shoal", "starfish", "shingle", "flowers", "basket",
    "sloop", "dinghy", "butterfly", "leaf", "print_bed", "foundation", "tread",
    "cabin_base", "deck", "waterfront", "relay_pad", "parcel"]
const FRONT := ["photo", "wall_frame", "meeting_banner", "board", "whiteboard", "frame",
    "tv", "meeting_tv", "link", "enamel", "code", "code_pin", "paper", "tape", "messenger",
    "calendar", "wall_clock", "studio_sign", "garden_flag", "wall_cinema", "harbor-robot",
    "kitt_portal", "glass_tap", "control", "review", "throat", "pendant", "hanging_vines"]

static var _entries: Dictionary[String, Dictionary] = {}


static func catalog() -> Array[Dictionary]:
    if _entries.is_empty():
        _build()
    var result: Array[Dictionary] = []
    for entry: Dictionary in _entries.values():
        result.append(entry.duplicate())
    result.sort_custom(func(a, b):
        if a.group != b.group: return a.group < b.group
        return a.label.naturalnocasecmp_to(b.label) < 0)
    return result


static func find(id: String) -> Dictionary:
    if _entries.is_empty():
        _build()
    return _entries.get(id, {})


static func _add(path: String, group: String, styles := 1, part := "", label := "") -> void:
    path = "res://" + path.trim_prefix("res://")
    if path.ends_with(".zip"):
        if not FileAccess.file_exists(path): return
    elif not ResourceLoader.exists(path, "PackedScene"):
        return
    var kind := path.get_file().get_basename() if part.is_empty() else part
    var id := path if part.is_empty() else path + "#" + part
    if label.is_empty():
        label = LABELS.get(kind, kind.trim_prefix("office_").trim_prefix("moon_").capitalize())
    var angle := Vector2(29., 21.)
    if kind in TOP or kind.ends_with("_foam") or kind.begins_with("roof") or group == "Streams":
        angle = Vector2(27., 52.)
    elif kind in FRONT or group in ["Wardrobe", "Office walls"]:
        angle = Vector2(15., 12.)
    elif group == "Wildlife":
        angle = Vector2(44., 31.)
    _entries[id] = {"id": id, "label": label, "path": path, "group": group,
        "styles": styles, "kind": kind, "angle": ANGLES.get(kind, angle)}


static func _build() -> void:
    for folder: String in GROUPS:
        var base := "res://" + folder
        for file in ResourceLoader.list_directory(base):
            if not file.ends_with(".glb") or file == "panels.glb": continue
            var kind := file.get_basename()
            var group: String = GROUPS[folder]
            var styles := 6
            if kind in BUILDING or kind.begins_with("roof"): group = "Building"
            if kind in DEVICES: group = "Devices"
            if kind in ["gull", "butterfly"]: group = "Wildlife"
            if group in ["Regions", "Streams", "Wildlife", "Coast"] or kind in FIXED_PAINT:
                styles = 1
            if folder == "world/ecology":
                styles = {"sanderling":4, "fritillary":6}.get(kind, 3)
            _add(base.path_join(file), group, styles)
    _add("features/board/board.glb", "Workshop", 6)
    _add("features/board/pushpin.glb", "Workshop")
    _add("features/archive/cabinet.glb", "Workshop", 6)
    _add("features/cinema/frame.glb", "Devices", 6, "wall_cinema")
    _add("features/keypad/keypad.glb", "Devices", 6)
    _add("ui/debug_console/console.glb", "Devices", 6, "debug_console")
    for kind: String in ["crest_rug", "garden_flag", "studio_sign"]:
        _add("features/patterns/panels.glb", "Patterns", Motifs.DESIGNS.size(), kind, kind.capitalize() + " · print")
    _add("world/scenery/effects/mist.glb", "Effects", 1, "smoke", "Chimney smoke")
    _add("world/gust.glb", "Effects", 2, "leaf", "Wind leaf")
    _add("world/gust.glb", "Effects", 1, "throat", "Wormhole")
    for kind: String in ["scarf", "spectacles", "beret", "headset"]:
        _add("world/people/agent_wardrobe.glb", "Wardrobe", Wardrobe.PALETTE_COUNT, kind)
    for kind: String in ["lens", "folder", "terminal", "control", "review"]:
        _add("world/people/field_kit.glb", "Field kit", 1, kind)
    for kind: String in ["umbrella", "balloons", "lantern", "harness", "fairy", "bottle", "glass_tap", "cinder", "sweat_drop"]:
        _add("world/people/attention_props.glb", "Attention", 1, kind)
    _add("world/people/kitt_portal.glb", "Visitors")
    _add("plugins/bundled/visor/visor.glb", "Wardrobe")
    _add("plugins/bundled/watch/wristwatch.glb", "Wardrobe", 4)
    _add(SAMPLES + "harbor-notes.zip", "Samples")
    _add(SAMPLES + "harbor-robot.zip", "Visitors")
    _plugins()


static func _plugins() -> void:
    # Discover only the shipped extensions staged for this build. Never
    # enumerate the person's installed ZIPs or initialise a plugin service.
    if ResourceLoader.exists(EXTERNAL + "hermes/character/hermes.gd"):
        _add(EXTERNAL + "hermes/character/messenger.glb", "Visitors")
    if ResourceLoader.exists(EXTERNAL + "tailscale/pendant.gd"):
        _add(EXTERNAL + "tailscale/pendant.glb", "Wardrobe", 2)
    if ResourceLoader.exists(EXTERNAL + "snapmaker/bed.gdshader"):
        _add(EXTERNAL + "snapmaker/print_bed.glb", "Workshop")
    if ResourceLoader.exists(EXTERNAL + "christmas/kit.gd"):
        for kind: String in Holiday.IDS:
            _add(EXTERNAL + "christmas/meshes/" + kind + ".glb", "Christmas", 6)
        _add(EXTERNAL + "christmas/meshes/snow_globe_glass.glb", "Christmas")
    if ResourceLoader.exists(EXTERNAL + "office/kit.gd"):
        var office: GDScript = load(EXTERNAL + "office/kit.gd")
        var path := EXTERNAL + "office/meshes/"
        for kind: String in office.IDS:
            _add(path + "furnishings.glb", "Office", 6, kind)
        for kind: String in ["wall2", "wall10", "wall15", "arch2", "window4", "window6", "window12"]:
            _add(path + "building.glb", "Office walls", 6, kind, kind.rstrip("0123456789").capitalize() + " · %s m" % kind.to_int())
        for span: int in [4, 6, 12]:
            _add(path + "curtains.glb", "Office walls", 1, "curtain" + str(span), "Curtains · %s m" % span)
        _add(path + "building.glb", "Office walls", 2, "deck", "Office floor")
        _add(path + "building.glb", "Office walls", 6, "sign", "Door plaque")
        _add(path + "building.glb", "Office walls", 6, "office_teleport")
        _add(path + "waterfront.glb", "Office")
    if ResourceLoader.exists(EXTERNAL + "moon/kit.gd"):
        var moon: GDScript = load(EXTERNAL + "moon/kit.gd")
        var path := EXTERNAL + "moon/lunar.glb"
        for kind: String in moon.IDS + ["rocket", "cabin_window", "cabin_locker", "cabin_base"]:
            _add(path, "Moon", 6, kind)
        for kind: String in ["relay_pad", "helmet", "basalt", "exhaust", "ember", "dust_clump"]:
            _add(path, "Moon", 1, kind)
        for kind: String in ["regolith", "firmament", "conduit", "tread", "visor_fit"]:
            _add(EXTERNAL + "moon/horizon.glb", "Moon", 1, kind)
