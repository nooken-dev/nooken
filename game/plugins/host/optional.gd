extends RefCounted
## Optional first-party extensions are staged by the build with their assets.
## Only these known resources load here. Installed profile ZIPs use Package.
const ROOT := "res://plugins/external/"
const NAMES := ["christmas", "hermes", "office", "moon", "snapmaker", "tailscale"]

static var _scripts: Dictionary[String, GDScript] = {}


static func script(relative_path: String) -> GDScript:
    if not _scripts.has(relative_path):
        var path := ROOT + relative_path
        _scripts[relative_path] = load(path) if ResourceLoader.exists(path, "GDScript") else null
    return _scripts[relative_path]


static func definition(name: String) -> Dictionary:
    var entry := script(name + "/plugin.gd")
    if not entry: return {}
    var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROOT + name + "/manifest.json"))
    if not manifest is Dictionary or manifest.get("id") != "puffin." + name or manifest.get("build_api") != 1:
        push_error("Invalid first-party plugin manifest: " + name)
        return {}
    return {"manifest": manifest, "script": entry, "bundled": true, "error": "",
        "badge": manifest.badge, "default_enabled": GameConfig.flag("plugins", name + "_enabled", true)}
