extends RefCounted
## Presentation-only component recipes use Paint roles and metrics. Hosts can
## add component IDs without making packages that name them unloadable on older builds.
const GEOMETRY := {
    "radius": "radius_", "padding_x": "space_", "padding_y": "space_", "border_width": "line_",
    "shadow_size": "space_", "shadow_offset_y": "space_",
}
const PAINT := ["fill", "ink", "border", "backdrop", "shadow"]
const STATES := ["normal", "hover", "pressed", "hover_pressed", "disabled", "read_only", "focus"]


static func validate(value: Variant) -> String:
    if not value is Dictionary or value.size() > 48:
        return L10n.text("List up to 48 Paint component recipes.")
    var identifier := RegEx.create_from_string("^[a-z][a-z0-9_]{0,39}(\\.[a-z][a-z0-9_]{0,39})?$")
    for part: String in value:
        var fields: Variant = value[part]
        if not identifier.search(part) or not fields is Dictionary:
            return L10n.text("Use a Paint component ID and a recipe object.")
        for field: String in fields:
            if field == "states":
                if not _valid_states(fields[field]): return L10n.text("Invalid Paint state for %s.") % part
            elif not valid_value("", field, fields[field]):
                return L10n.text("Invalid Paint metric for %s.%s.") % [part, field]
    return ""


static func valid_value(state: String, key: String, value: Variant) -> bool:
    if state and state not in STATES: return false
    if key == "smooth_border": return state.is_empty() and value is bool
    if GEOMETRY.has(key):
        if state and key != "border_width": return false
        if state != "focus" and (value is int or value is float) and value == 0: return true
        if not value is String or value.length() > 64: return false
        var prefix: String = GEOMETRY[key]
        return value.begins_with(prefix) and value.is_valid_identifier()
    if not state or key not in PAINT or (state == "focus" and key in ["fill", "backdrop", "shadow"]): return false
    if not value is String or value.length() > 120: return false
    var name := RegEx.create_from_string("^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_-]*)*$")
    return name.search(value) != null and value.get_slice(".", 0) not in ["plugins", "plugin_defaults"]


static func _valid_states(value: Variant) -> bool:
    if not value is Dictionary or value.size() > STATES.size(): return false
    for state: String in value:
        var fields: Variant = value[state]
        if state not in STATES or not fields is Dictionary: return false
        for key: String in fields:
            if not valid_value(state, key, fields[key]): return false
    return true
