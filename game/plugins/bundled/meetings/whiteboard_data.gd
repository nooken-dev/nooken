extends RefCounted
## Shared logical coordinates and limits for saved, remote and hand-drawn boards.
const EXTENT := Vector2(1280, 720)
# Bound numeric precision and malformed input without allocating a world-sized texture.
const LIMIT := 1000000.0
const TYPES := ["rect", "ellipse", "diamond", "text", "arrow", "line", "pen", "check", "sticky"]
const FIELDS := ["type", "x", "y", "w", "h", "text", "color", "fill", "size", "checked", "points"]
const MAX_ITEMS := 256
const MAX_LABEL := 2000
const MAX_TEXT := 16000
const MAX_STROKE := 2048
const MAX_POINTS := 16384
const DEFAULT_SIZE := 28
const DEFAULT_COLOR := "#2c4545"

static func default_size(kind: String) -> Vector2:
    match kind:
        "check": return Vector2(380, 56)
        "text": return Vector2(360, 100)
        "sticky": return Vector2(230, 184)
        "diamond": return Vector2(232, 160)
        "arrow", "line": return Vector2(160, 0)
        _: return Vector2(212, 104)

static func box(item: Dictionary) -> Rect2:
    if item.type == "pen":
        var result := Rect2(point(item.points[0]), Vector2.ZERO)
        for pair in item.points:
            result = result.expand(point(pair))
        return result
    var dims := default_size(item.type)
    return Rect2(item.x, item.y, item.get("w", dims.x), item.get("h", dims.y))

static func point(pair: Array) -> Vector2:
    return Vector2(pair[0], pair[1])

static func checkbox(rect: Rect2) -> Rect2:
    var side := minf(30, minf(rect.size.x, rect.size.y) * 0.68)
    return Rect2(rect.position + Vector2(0, (rect.size.y - side) / 2), Vector2.ONE * side)

static func _number(value: Variant, limit: float) -> bool:
    return (value is float or value is int) and is_finite(value) and absf(value) <= limit

static func _coordinate(value: Variant, limit: float, infinite: bool) -> bool:
    return _number(value, LIMIT) if infinite else _number(value, limit) and value >= 0

static func framing(items: Array) -> Rect2:
    if items.is_empty(): return Rect2(Vector2.ZERO, EXTENT)
    var bounds := box(items.front()).abs()
    for item in items: bounds = bounds.merge(box(item).abs())
    return bounds.grow(36)

static func validate(items: Variant, infinite := false) -> String:
    if not items is Array or items.size() > MAX_ITEMS:
        return L10n.text("Use an array of up to %d whiteboard elements.") % MAX_ITEMS
    var chars := 0
    var points := 0
    for i in items.size():
        var item: Variant = items[i]
        var error := _validate_item(item, infinite)
        if not error.is_empty():
            return "Element %d · %s" % [i + 1, error]
        chars += item.get("text", "").length()
        points += item.get("points", []).size()
        if chars > MAX_TEXT or points > MAX_POINTS:
            return L10n.text("Use at most %d characters and %d pen points per board.") % [MAX_TEXT, MAX_POINTS]
    return ""

static func _validate_item(item: Variant, infinite: bool) -> String:
    if not item is Dictionary or not item.get("type") is String or item.type not in TYPES:
        return L10n.text("Choose a supported whiteboard type.")
    for key in item:
        # Property assignment in GDScript adds StringName keys. JSON uses String.
        if not (key is String or key is StringName) or key not in FIELDS:
            return L10n.text("Unknown whiteboard field.")
    for key in ["color", "fill"]:
        if item.has(key):
            var color: Variant = item[key]
            if not color is String or color.length() != 7 or not color.begins_with("#") or not color.is_valid_html_color():
                return L10n.text("Use #rrggbb for %s.") % key
    if item.has("text") and (not item.text is String or item.text.length() > MAX_LABEL or item.type == "pen"):
        return L10n.text("Use up to %d characters per label. Pen strokes have no label.") % MAX_LABEL
    if item.has("size") and (not _number(item.size, 120) or item.size < 10 or floorf(item.size) != item.size):
        return L10n.text("Font size must be a whole number from 10 to 120.")
    if item.has("checked") and (not item.checked is bool or item.type != "check"):
        return L10n.text("Use a boolean checked flag on checklist items.")
    if item.type == "pen":
        if not item.get("points") is Array or item.points.size() < 2 or item.points.size() > MAX_STROKE:
            return L10n.text("Supply 2 to %d points for each pen stroke.") % MAX_STROKE
        for pair in item.points:
            if not pair is Array or pair.size() != 2 or not _coordinate(pair[0], EXTENT.x, infinite) or not _coordinate(pair[1], EXTENT.y, infinite):
                return L10n.text("Use [x, y] pen points inside the board.")
        for key in ["x", "y", "w", "h"]:
            if item.has(key) and not _coordinate(item[key], EXTENT.x if key in ["x", "w"] else EXTENT.y, infinite):
                return L10n.text("Pen bounds must be inside the board.")
        if not _coordinate(item.get("x", 0) + item.get("w", 0), EXTENT.x, infinite) \
                or not _coordinate(item.get("y", 0) + item.get("h", 0), EXTENT.y, infinite):
            return L10n.text("Pen bounds must be inside the board.")
        return ""
    if item.has("points"):
        return L10n.text("Only pen strokes use points.")
    if not _coordinate(item.get("x"), EXTENT.x, infinite) or not _coordinate(item.get("y"), EXTENT.y, infinite):
        return L10n.text("Supply x and y inside the 1280 × 720 board.")
    var segment: bool = item.type in ["arrow", "line"]
    var dims := default_size(item.type)
    var w: Variant = item.get("w", null if segment else dims.x)
    var h: Variant = item.get("h", null if segment else dims.y)
    if not _number(w, LIMIT if infinite else EXTENT.x) or not _number(h, LIMIT if infinite else EXTENT.y):
        return L10n.text("Supply numeric w and h.")
    if segment and w == 0 and h == 0:
        return L10n.text("Give the line two distinct endpoints.")
    if not segment and (w <= 0 or h <= 0):
        return L10n.text("Use positive width and height.")
    if not _coordinate(item.x + w, EXTENT.x, infinite) or not _coordinate(item.y + h, EXTENT.y, infinite):
        return L10n.text("Fit the entire element inside the 1280 × 720 board.")
    return ""
