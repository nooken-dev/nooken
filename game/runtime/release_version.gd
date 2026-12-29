extends RefCounted
## The base version comes from the project packaged with the game.
## A Git revision identifies a build and does not participate in compatibility checks.


static func current() -> String:
    var value: Variant = ProjectSettings.get_setting("application/config/version", "")
    return value if value is String else ""


static func components(value: Variant) -> PackedInt32Array:
    if not value is String: return []
    var parts: PackedStringArray = value.trim_suffix("-beta").split(".")
    if parts.size() != 3: return []
    var numbers := PackedInt32Array()
    for part: String in parts:
        if part.length() > 9 or not part.is_valid_int(): return []
        var number := int(part)
        if number < 0 or str(number) != part: return []
        numbers.append(number)
    return numbers


static func minimum_error(value: Variant, version := "") -> String:
    var required := components(value)
    if required.is_empty():
        return L10n.text("Declare min_game_version as a Nooken version such as 1.1.0.")
    if version.is_empty(): version = current()
    var installed := components(version)
    if installed.is_empty():
        return L10n.text("This build has no valid Nooken version for checking plugin requirements.")
    var error := L10n.text("This plugin requires Nooken %s or later. This game is %s.") % [value, version]
    for index in 3:
        if installed[index] > required[index]: return ""
        if installed[index] < required[index]: return error
    return error if version.ends_with("-beta") and not value.ends_with("-beta") else ""
