extends RefCounted
## Optional first-party extensions are staged by the build with their assets.
## Trusted local extensions use `local.<name>` IDs. Installed profile ZIPs use Package.
const ROOT := "res://plugins/external/"
const NAMES := ["christmas", "office", "moon", "snapmaker", "tailscale"]
const LOCAL_PREFIX := "local."
const Package := preload("res://plugins/host/package.gd")
const BUILD_API := Package.API
const Release := preload("res://runtime/release_version.gd")
const PERMISSIONS := {
    "local_network": "Connect to saved local IP addresses and ports",
    "tailscale_client": "Read and control the local Tailscale client, use Taildrop, and open SSH sessions",
}

static var _definitions: Dictionary[String, Dictionary] = {}
static var _scripts: Dictionary[String, GDScript] = {}


static func script(relative_path: String) -> GDScript:
    if not _scripts.has(relative_path):
        var path := ROOT + relative_path
        var record := _metadata(relative_path.get_slice("/", 0))
        var available: bool = not record.is_empty() and not record.blocked and ResourceLoader.exists(path, "GDScript")
        _scripts[relative_path] = load(path) if available else null
    return _scripts[relative_path]


## First-party names followed by any local extensions the build staged.
static func names() -> Array[String]:
    var result: Array[String] = []
    result.assign(NAMES)
    var directory := DirAccess.open(ROOT)
    if not directory: return result
    for name: String in directory.get_directories():
        if name != "phone" and name not in result and name.is_valid_ascii_identifier(): result.append(name)
    return result


static func definition(name: String) -> Dictionary:
    var record := _metadata(name).duplicate()
    if record.is_empty(): return {}
    record.default_enabled = not record.blocked and GameConfig.flag("plugins", name + "_enabled", name in ["moon", "office"])
    if record.blocked: return record
    var entry := script(name + "/plugin.gd")
    if not entry: return {}
    if name not in NAMES and not _has_lifecycle(entry):
        push_error("Local extension %s needs a Node script with activate(app, host) and deactivate()." % name)
        return {}
    record.script = entry
    return record


static func _metadata(name: String) -> Dictionary:
    if not _definitions.has(name): _definitions[name] = _read_metadata(name)
    return _definitions[name]


static func _read_metadata(name: String) -> Dictionary:
    var entry_path := name + "/plugin.gd"
    if not ResourceLoader.exists(ROOT + entry_path, "GDScript"): return {}
    var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROOT + name + "/manifest.json"))
    var is_local := name not in NAMES
    var prefix := LOCAL_PREFIX if is_local else "nooken."
    if not manifest is Dictionary or manifest.get("id") != prefix + name or not manifest.get("badge") is String:
        push_error("Invalid build extension manifest: " + name)
        return {}
    for field: String in ["name", "description"]:
        var value: Variant = manifest.get(field)
        if not value is String or value.strip_edges().is_empty():
            push_error("Build extension %s needs a %s in its manifest." % [name, field])
            return {}
    if Release.components(manifest.get("version")).is_empty():
        push_error("Build extension %s needs a version such as 1.0.0." % name)
        return {}
    var permissions: Variant = manifest.get("permissions", [])
    if not permissions is Array or not permissions.all(func(value): return value is String):
        push_error("Build extension %s needs a list of text values for permissions." % name)
        return {}
    var declared: Array[String] = []
    for permission: String in permissions:
        if permission == "tailscale_client" and name != "tailscale":
            push_error("Only the Tailscale integration can declare tailscale_client.")
            return {}
        if permission == "loopback_http" or (not PERMISSIONS.has(permission) and not Package.PERMISSIONS.has(permission)):
            push_error("Build extension %s declares an unknown permission: %s." % [name, permission])
            return {}
        if permission not in declared: declared.append(permission)
    manifest.permissions = declared
    if is_local:
        for field: String in ["access", "settings_sections"]:
            var values: Variant = manifest.get(field, [])
            if not values is Array or not values.all(func(value): return value is String):
                push_error("Local extension %s needs a list of text values for %s." % [name, field])
                return {}
            manifest[field] = values
    var api: Variant = manifest.get("build_api")
    var error := Release.minimum_error(manifest.get("min_game_version")) if (api is int or api is float) and api == BUILD_API \
        else L10n.text("This plugin requires a different Nooken plugin API.")
    if Release.components(manifest.get("min_game_version")).is_empty(): manifest.min_game_version = ""
    return {"manifest": manifest, "bundled": true, "error": error, "blocked": not error.is_empty(), "badge": manifest.badge}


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
