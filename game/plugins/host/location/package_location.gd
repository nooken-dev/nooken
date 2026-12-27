extends RefCounted
## The package supplies gameplay data. All saved records and actions are owned by Nooken.
const INVALID := "The package has an invalid location, floor, or starter furnishing."
const ENVIRONMENTS := ["room", "waterfront"]
const KINDS_WITH_LABELS := ["computer", "door"]
const COMPUTER_PARTS := ["keyboard", "chair", "desk_chair", "office_chair"]
const ROUTE_TYPES := ["photo", "paper", "code", "model", "audio", "video", "other"]


static func read(paths: Variant, files: Dictionary, full: bool) -> Dictionary:
    if not paths is Array or paths.size() > 1: return {"error": L10n.text(INVALID)}
    if paths.is_empty(): return {}
    var path: Variant = paths[0]
    if not path is String or not path.begins_with("locations/") or not path.ends_with(".json") or path.length() > 180:
        return {"error": L10n.text(INVALID)}
    if not full: return {}
    if not files.has(path): return {"error": L10n.text(INVALID)}
    var location: Variant = JSON.parse_string(files[path].get_string_from_utf8())
    if not _location(location): return {"error": L10n.text(INVALID)}
    return {"location": location}


static func catalog_error(location: Dictionary, catalog: Dictionary) -> String:
    for floor: Dictionary in location.get("floors", []):
        for piece: Dictionary in floor.get("furnishings", []):
            var kind: String = piece.kind
            var spec: Dictionary = catalog.get(kind, {})
            var region: String = "office" if location.environment == "waterfront" else "island"
            if not spec.has("section") or spec.get("file", false) or spec.get("room", false) or spec.get("yard", false) \
                    or spec.has("plugin") or (spec.has("locations") and region not in spec.locations):
                return L10n.text("This furnishing isn’t available for package locations: %s.") % kind
    return ""


static func _location(value: Variant) -> bool:
    if not value is Dictionary or not _id(value.get("id")) or not _text(value.get("name"), 52) \
            or value.get("environment") not in ENVIRONMENTS:
        return false
    var floors: Variant = value.get("floors")
    if not floors is Array or floors.is_empty() or floors.size() > 4: return false
    var keys := {}
    for floor: Variant in floors:
        if not _floor(floor, value.environment) or keys.has(floor.id): return false
        keys[floor.id] = true
    if not keys.has(value.get("entrance")): return false
    for floor: Dictionary in floors:
        if floor.get("elevator_to") != null and (floor.elevator_to == floor.id or not keys.has(floor.elevator_to) \
                or value.environment != "waterfront"):
            return false
    return true


static func _floor(value: Variant, environment: String) -> bool:
    if not value is Dictionary or not _id(value.get("id")) or not _text(value.get("name"), 60) \
            or not _text(value.get("description", ""), 240, true): return false
    var size: Variant = value.get("size")
    if not _point(size, 2, 20.) or not size.all(func(n): return n == floorf(n) and n >= 3.): return false
    if environment == "waterfront" and size != [16., 12.]: return false
    var spawn: Variant = value.get("spawn")
    if not _point(spawn, 2, 20.) or absf(spawn[0]) >= size[0] - .5 or absf(spawn[1]) >= size[1] - .5: return false
    var pieces: Variant = value.get("furnishings", [])
    if not pieces is Array or pieces.size() > 200: return false
    var items := {}
    for piece: Variant in pieces:
        if not _piece(piece) or items.has(piece.id): return false
        items[piece.id] = piece
    for piece: Dictionary in pieces:
        if not _links(piece, items): return false
    return true


static func _piece(piece: Variant) -> bool:
    if not piece is Dictionary or not _id(piece.get("id")) or not _id(piece.get("kind")) \
            or not _point(piece.get("position"), 3, 24.) or not _number(piece.get("yaw", 0.), TAU):
        return false
    if piece.has("project") and (piece.kind not in ["computer", "board"] or piece.project not in ["studio", "paper"]):
        return false
    var style: Variant = piece.get("style", 0)
    var name: Variant = piece.get("name", "")
    return _number(style, 15.) and style >= 0. and style == floorf(style) and _text(name, 60, true) \
        and (name == "" or piece.kind in KINDS_WITH_LABELS) and piece.get("open", false) is bool \
        and (not piece.get("open", false) or piece.kind == "door")


static func _links(piece: Dictionary, items: Dictionary) -> bool:
    var support: Variant = piece.get("on")
    if support != null and (not _id(support) or support == piece.id or not items.has(support) or items[support].has("on")):
        return false
    var computer: Variant = piece.get("computer")
    if computer != null and (not _id(computer) or piece.kind not in COMPUTER_PARTS or items.get(computer, {}).get("kind") != "computer"):
        return false
    var routes: Variant = piece.get("routes", {})
    if not routes is Dictionary or routes.size() > ROUTE_TYPES.size(): return false
    if not routes.is_empty() and piece.kind != "sorter": return false
    for kind: String in routes:
        var target: Variant = routes[kind]
        if kind not in ROUTE_TYPES or not _id(target) or items.get(target, {}).get("kind") not in ["nas", "plotter"]:
            return false
    return true


static func _point(value: Variant, length: int, limit: float) -> bool:
    return value is Array and value.size() == length and value.all(func(n): return _number(n, limit))


static func _number(value: Variant, limit: float) -> bool:
    return (value is float or value is int) and absf(value) <= limit


static func _text(value: Variant, limit: int, empty := false) -> bool:
    return value is String and value.length() <= limit and value == value.strip_escapes() \
        and (empty or not value.strip_edges().is_empty())


static func _id(value: Variant) -> bool:
    if not value is String or value.is_empty() or value.length() > 40: return false
    for index in value.length():
        var byte: int = value.unicode_at(index)
        if byte >= 97 and byte <= 122: continue
        if index > 0 and ((byte >= 48 and byte <= 57) or byte in [45, 95]): continue
        return false
    return true
