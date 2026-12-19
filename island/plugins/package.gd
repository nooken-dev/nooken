extends RefCounted
## A plugin ZIP is read as data. Its paths are never mounted into res://.
const API := 1
const MAX_BYTES := 16 * 1024 * 1024
const GROUPS := ["commands", "models", "characters", "wearables"]
const EVENTS := ["area_entered", "item_used", "interval"]
const SOCKETS := {"left_wrist": &"ForearmL", "right_wrist": &"ForearmR", "head": &"Head"}
const PERMISSIONS := {
    "notifications": "Show game notifications",
    "hud": "Show a status line on the island HUD",
    "system_metrics": "Read aggregate CPU, memory, and free disk space",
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
    return {"manifest": manifest, "files": files} if full else {"manifest": manifest}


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
    var manifest := {"id": id, "name": display_name, "version": version, "description": description,
        "icon": icon, "wasm": wasm, "events": events, "permissions": permissions}
    var seen := {}
    for group: String in GROUPS:
        var entries: Variant = data.get(group, [])
        if not entries is Array or entries.size() + seen.size() > 20:
            return {"error": "List up to 20 commands, models, characters, and wearables per plugin."}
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
            if group != "commands":
                var asset: Variant = entry.get("asset")
                if not _reference(asset, ".glb", files, full):
                    return {"error": "A plugin contribution is missing its GLB model."}
                item.asset = asset
            if group == "wearables":
                var socket: Variant = entry.get("socket")
                if not socket is String or not SOCKETS.has(socket):
                    return {"error": "Choose left_wrist, right_wrist, or head for a wearable socket."}
                item.socket = socket
            normalized.append(item)
            seen[entry_id] = true
        manifest[group] = normalized
    if wasm.is_empty() and (not manifest.commands.is_empty() or not events.is_empty() or not permissions.is_empty()):
        return {"error": "Commands, events, and permissions require a Wasm file."}
    return manifest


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
