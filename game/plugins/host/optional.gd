extends RefCounted
## Optional first-party extensions are staged by the build with their assets.
## Trusted local extensions use `local.<name>` IDs. Installed profile ZIPs use Package.
const ROOT := "res://plugins/external/"
const NAMES := ["christmas", "hermes", "office", "moon", "snapmaker", "tailscale"]
const LOCAL_PREFIX := "local."
const Package := preload("res://plugins/host/package.gd")

static var _scripts: Dictionary[String, GDScript] = {}


static func script(relative_path: String) -> GDScript:
    if not _scripts.has(relative_path):
        var path := ROOT + relative_path
        _scripts[relative_path] = load(path) if ResourceLoader.exists(path, "GDScript") else null
    return _scripts[relative_path]


## First-party names followed by any local extensions the build staged.
static func names() -> Array[String]:
    var result: Array[String] = []
    result.assign(NAMES)
    for name: String in DirAccess.get_directories_at(ROOT):
        if name != "phone" and name not in result and name.is_valid_ascii_identifier(): result.append(name)
    return result


static func definition(name: String) -> Dictionary:
    var entry_path := name + "/plugin.gd"
    if not ResourceLoader.exists(ROOT + entry_path, "GDScript"): return {}
    var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROOT + name + "/manifest.json"))
    var is_local := name != "phone" and name not in NAMES
    var prefix := LOCAL_PREFIX if is_local else "puffin."
    if not manifest is Dictionary or manifest.get("id") != prefix + name or manifest.get("build_api") != 1 \
            or not manifest.get("badge") is String:
        push_error("Invalid build extension manifest: " + name)
        return {}
    if is_local:
        for field: String in ["name", "description", "version"]:
            var value: Variant = manifest.get(field)
            if not value is String or value.strip_edges().is_empty():
                push_error("Local extension %s needs a %s in its manifest." % [name, field])
                return {}
        for field: String in ["permissions", "access", "settings_sections"]:
            var values: Variant = manifest.get(field, [])
            if not values is Array or not values.all(func(value): return value is String):
                push_error("Local extension %s needs a list of text values for %s." % [name, field])
                return {}
            manifest[field] = values
        for permission: String in manifest.permissions:
            if permission != "printer_status" and not Package.PERMISSIONS.has(permission):
                push_error("Local extension %s declares an unknown permission: %s." % [name, permission])
                return {}
    var entry := script(entry_path)
    if not entry: return {}
    if is_local and not _has_lifecycle(entry):
        push_error("Local extension %s needs a Node script with activate(app, host) and deactivate()." % name)
        return {}
    var default_enabled := GameConfig.flag("plugins", name + "_enabled", name in ["moon", "office"])
    return {"manifest": manifest, "script": entry, "bundled": true, "error": "",
        "badge": manifest.badge, "default_enabled": default_enabled}


static func _has_lifecycle(entry: GDScript) -> bool:
    if not entry.can_instantiate() or not ClassDB.is_parent_class(entry.get_instance_base_type(), &"Node"):
        return false
    var required := {"activate": 2, "deactivate": 0}
    for method: Dictionary in entry.get_script_method_list():
        var method_name := str(method.name)
        var supplied: int = required.get(method_name, -1)
        var maximum: int = method.args.size()
        var minimum: int = maximum - method.get("default_args", []).size()
        if supplied >= minimum and supplied <= maximum: required.erase(method_name)
    return required.is_empty()
