extends RefCounted
## A plugin ZIP is read as data. Its paths are never mounted into res://.
const Metrics := preload("res://ui/metrics.gd")
const Palette := preload("res://ui/palette.gd")
const InterfaceSpec := preload("res://ui/interface_spec.gd")
const Contract := preload("res://plugins/host/contract.gd")

const API := 1
const MAX_BYTES := 16 * 1024 * 1024
const GROUPS := ["commands", "models", "characters", "wearables", "viewers", "places"]
const EVENTS := ["area_entered", "item_used", "interval", "walking_path_drawn"]
const SOCKETS := {"left_wrist": &"ForearmL", "right_wrist": &"ForearmR", "head": &"Head"}
const PERMISSIONS := {
    "notifications": "Show game notifications",
    "hud": "Show a status line on the island HUD",
    "system_metrics": "Read aggregate CPU, memory, and free disk space",
    "file_preview": "Read the first 8 KiB of an island file when you open its preview",
    "walking_path": "Read the pointer path when you finish drawing a walking line",
    "sound_effects": "Play game sound effects",
    "theme_overrides": "Change colors used by other plugins",
    "host_theme": "Change game and add-on colors, typography, and layout",
}


static func bytes_at(path: String) -> PackedByteArray:
    var file := FileAccess.open(path, FileAccess.READ)
    if not file or file.get_length() > MAX_BYTES:
        return PackedByteArray()
    return file.get_buffer(file.get_length())


static func read(data: PackedByteArray, reader: RefCounted, full: bool) -> Dictionary:
    if data.is_empty():
        return {"error": "Choose a readable plugin ZIP of at most 16 MiB."}
    if not reader:
        return {"error": "This build is missing the plugin package reader."}
    var result: Dictionary = reader.read_package(data, not full)
    if result.has("error"):
        return result
    var files: Dictionary = result.files
    var raw: Variant = JSON.parse_string(files["plugin.json"].get_string_from_utf8())
    if not raw is Dictionary:
        return {"error": "plugin.json needs a JSON object."}
    var manifest := _manifest(raw, files, full)
    if manifest.has("error"):
        return manifest
    if not full: return {"manifest": manifest}
    var fonts := InterfaceSpec.open_fonts(manifest.host_theme.get("interface", {}), files)
    if fonts.has("error"): return fonts
    return {"manifest": manifest, "files": files, "interface_fonts": fonts.faces}


static func _manifest(data: Dictionary, files: Dictionary, full: bool) -> Dictionary:
    var id: Variant = data.get("id")
    if not id is String or id.length() > 80 or id.begins_with("puffin.") or not _matches(id, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+$"):
        return {"error": "Use a plugin ID such as author.plugin-name. The puffin namespace is reserved."}
    if data.get("api") != API:
        return {"error": "This plugin requires a different Puffin Bay plugin API."}
    var display_name: Variant = data.get("name")
    var version: Variant = data.get("version")
    var description: Variant = data.get("description", "")
    if not _text(display_name, 60) or not _text(description, 320, true):
        return {"error": "Use a name of up to 60 characters and a description of up to 320."}
    if not version is String or version.length() > 32 or not _matches(version, "^[0-9]+\\.[0-9]+\\.[0-9]+([-+][a-zA-Z0-9.+-]+)?$"):
        return {"error": "Use a version such as 1.0.0."}
    var icon: Variant = data.get("icon", "")
    var wasm: Variant = data.get("wasm", "")
    if not _reference(icon, ".png", files, full, true) or not _reference(wasm, ".wasm", files, full, true):
        return {"error": "The manifest references a missing or invalid icon or Wasm file."}
    var events: Variant = data.get("events", [])
    var permissions: Variant = data.get("permissions", [])
    if not _choices(events, EVENTS) or not _choices(permissions, PERMISSIONS.keys()):
        return {"error": "The manifest lists an unsupported event or permission."}
    if "walking_path_drawn" in events and "walking_path" not in permissions:
        return {"error": "Walking path events require the walking_path permission."}
    var manifest := {"id": id, "name": display_name, "version": version, "description": description,
        "icon": icon, "wasm": wasm, "events": events, "permissions": permissions}
    var seen := {}
    for group: String in GROUPS:
        var entries: Variant = data.get(group, [])
        if not entries is Array or entries.size() + seen.size() > 20:
            return {"error": "List up to 20 contributions per plugin."}
        var normalized: Array[Dictionary] = []
        for entry: Variant in entries:
            if not entry is Dictionary:
                return {"error": "Each plugin contribution needs an ID and a name."}
            var entry_id: Variant = entry.get("id")
            var entry_name: Variant = entry.get("name")
            var entry_icon: Variant = entry.get("icon", "")
            if not entry_id is String or not _matches(entry_id, "^[a-z][a-z0-9_-]{0,39}$") or seen.has(entry_id):
                return {"error": "Use unique contribution IDs of up to 40 lowercase characters."}
            if not _text(entry_name, 60) or not _reference(entry_icon, ".png", files, full, true):
                return {"error": "A plugin contribution has an invalid name or icon."}
            var item := {"id": entry_id, "name": entry_name, "icon": entry_icon}
            if group == "viewers":
                var extensions: Variant = entry.get("extensions")
                if not extensions is Array or extensions.is_empty() or extensions.size() > 16:
                    return {"error": "A file viewer needs 1 to 16 lowercase extensions."}
                var formats := {}
                for extension: Variant in extensions:
                    if not extension is String or not _matches(extension, "^[a-z0-9][a-z0-9_-]{0,15}$") or formats.has(extension):
                        return {"error": "Use unique lowercase file extensions without a leading dot."}
                    formats[extension] = true
                item.extensions = extensions
            elif group != "commands":
                var asset: Variant = entry.get("asset")
                if not _reference(asset, ".glb", files, full):
                    return {"error": "A plugin contribution is missing its GLB model."}
                item.asset = asset
            if group == "characters":
                var playable: Variant = entry.get("playable", false)
                if not playable is bool:
                    return {"error": "Set playable to true or false for a character."}
                item.playable = playable
                var scale: Variant = entry.get("scale", 1.)
                if not (scale is float or scale is int) or scale < .4 or scale > 3.:
                    return {"error": "Set a character scale from 0.4 to 3."}
                item.scale = float(scale)
                var child: Variant = entry.get("child", false)
                if not child is bool or (child and not playable):
                    return {"error": "Set child to true or false, and only on a playable character."}
                item.child = child
            if group == "places":
                var size: Variant = entry.get("size")
                if not size is Array or size.size() != 2 or not size.all(func(n): return (n is float or n is int) and n >= 4 and n <= 80):
                    return {"error": "Set a place size from 4 to 80 metres for its width and depth."}
                item.size = [float(size[0]), float(size[1])]
            if group == "wearables":
                var socket: Variant = entry.get("socket")
                if not socket is String or not SOCKETS.has(socket):
                    return {"error": "Choose left_wrist, right_wrist, or head for a wearable socket."}
                item.socket = socket
            normalized.append(item)
            seen[entry_id] = true
        manifest[group] = normalized
    if not manifest.viewers.is_empty() and "file_preview" not in permissions:
        return {"error": "File viewers require the file_preview permission."}
    if wasm.is_empty() and (not manifest.commands.is_empty() or not manifest.viewers.is_empty() or
            not events.is_empty() or permissions.any(func(permission: String): return permission not in ["theme_overrides", "host_theme"])):
        return {"error": "Commands, events, and permissions require a Wasm file."}
    var colors: Variant = data.get("colors", {})
    var overrides: Variant = data.get("color_overrides", {})
    if not _palette(colors) or not overrides is Dictionary or overrides.size() > 8:
        return {"error": "Use shared, light, or dark color tables with hex colors or $variable references."}
    if not overrides.is_empty() and "theme_overrides" not in permissions:
        return {"error": "Changing another plugin’s colors requires the theme_overrides permission."}
    for target: String in overrides:
        if target == id or target.length() > 80 or not _matches(target, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+$") or not _palette(overrides[target]):
            return {"error": "A color override needs another plugin’s ID and valid color tables."}
    manifest.colors = colors
    manifest.color_overrides = overrides
    manifest.host_theme = {}
    if data.has("host_theme") or "host_theme" in permissions:
        if "host_theme" not in permissions:
            return {"error": "Changing shared game controls requires the host_theme permission."}
        if wasm or not seen.is_empty() or not events.is_empty() or permissions != ["host_theme"] or colors or overrides:
            return {"error": "A host theme package may only supply shared Paint colors and metrics."}
        var theme := _host_theme(data.get("host_theme"), files, full, icon)
        if theme.has("error"): return theme
        manifest.host_theme = theme
    return manifest


static func _host_theme(value: Variant, files: Dictionary, full: bool, icon: String) -> Dictionary:
    if not value is Dictionary or value.keys().any(func(key: String): return key not in ["colors", "metrics", "interface"]):
        return {"error": "List a host theme’s colors, metrics, and interface in host_theme."}
    var interface := {}
    if value.has("interface"):
        interface = InterfaceSpec.read(value.interface, files, full)
        if interface.has("error"): return interface
        var allowed := ["plugin.json", "LICENSE", "LICENSE.txt", "README.txt", icon]
        allowed.append_array(interface.fonts.values())
        if full and files.keys().any(func(path: String): return path not in allowed):
            return {"error": "An interface ZIP may only contain its declared UI assets and documentation."}
    var colors: Variant = value.get("colors", {})
    if not colors is Dictionary:
        return {"error": "Use shared, light, or dark tables for host colors."}
    var color_count := 0
    for mode: String in colors:
        var entries: Variant = colors[mode]
        if mode not in ["shared", "light", "dark"] or not entries is Dictionary:
            return {"error": "Use shared, light, or dark tables for host colors."}
        for role: String in entries:
            var hex: Variant = entries[role]
            if not Palette.is_host_theme_role(role, not interface.is_empty()) or not hex is String \
                    or (hex.length() != 7 and (interface.is_empty() or hex.length() != 9)) \
                    or not hex.begins_with("#") or not Color.html_is_valid(hex):
                return {"error": "Use a host Paint role with a hex color value."}
            color_count += 1
    var entries: Variant = value.get("metrics", {})
    if not entries is Dictionary: return {"error": "List host metrics as named whole numbers."}
    var metrics := {}
    for key: String in entries:
        var token := StringName(key)
        var number: Variant = entries[key]
        if not Metrics.RULES.has(token):
            # A newer recipe may name an optional metric that this host does
            # not use yet. Apply the rest of the recipe on this version.
            if interface and _matches(key, "^[a-z][a-z0-9_]{0,63}$") and InterfaceSpec.valid_future_metric(number):
                continue
            return {"error": "Unsupported host theme metric: %s." % key}
        var bounds: Array = Metrics.RULES[token]
        if not (number is int or number is float) or not is_finite(float(number)) \
                or number != floorf(number) or number < bounds[1] or number > bounds[2]:
            return {"error": "Use a whole number from %d to %d for %s." % [bounds[1], bounds[2], key]}
        metrics[token] = int(number)
    if color_count == 0 and metrics.is_empty() and interface.is_empty():
        return {"error": "The host theme needs a shared color or metric."}
    var unreadable := Contract.skin(colors)
    if not unreadable.is_empty(): return {"error": unreadable}
    return {"colors": colors, "metrics": metrics, "interface": interface}


static func _palette(value: Variant) -> bool:
    if not value is Dictionary or value.size() > 3: return false
    for mode: String in value:
        var roles: Variant = value[mode]
        if mode not in ["shared", "light", "dark"] or not roles is Dictionary or roles.size() > 64: return false
        for role: String in roles:
            var color: Variant = roles[role]
            if not _matches(role, "^[a-z][a-z0-9_]{0,63}$") or not color is String or color.length() > 65:
                return false
            if not Color.html_is_valid(color) and not _matches(color, "^\\$[a-z][a-z0-9_]{0,63}$"):
                return false
    return true


static func _text(value: Variant, maximum: int, optional := false) -> bool:
    return value is String and value.length() <= maximum and (optional or not value.strip_edges().is_empty()) and not value.contains("\n") and not value.contains("\r")


static func _choices(values: Variant, allowed: Array) -> bool:
    if not values is Array or values.size() > allowed.size():
        return false
    var seen := {}
    for value: Variant in values:
        if not value is String or value not in allowed or seen.has(value):
            return false
        seen[value] = true
    return true


static func _reference(value: Variant, extension: String, files: Dictionary, full: bool, optional := false) -> bool:
    return value is String and ((optional and value.is_empty()) or (value.length() <= 180 and value.ends_with(extension) and (not full or files.has(value))))


static func _matches(value: String, pattern: String) -> bool:
    var regex := RegEx.create_from_string(pattern)
    return regex.search(value) != null
