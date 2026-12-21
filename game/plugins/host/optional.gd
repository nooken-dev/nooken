extends RefCounted
## Optional first-party extensions are staged by the build with their assets.
## Only these known resources load here. Installed profile ZIPs use Package.
## A build can also stage trusted local extensions with `local.<name>` IDs.
const ROOT := "res://plugins/external/"
const NAMES := ["christmas", "hermes", "office", "moon", "snapmaker", "tailscale"]
const LOCAL_PREFIX := "local."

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
    var entry := script(name + "/plugin.gd")
    if not entry: return {}
    var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROOT + name + "/manifest.json"))
    var prefix := "puffin." if name == "phone" or name in NAMES else LOCAL_PREFIX
    if not manifest is Dictionary or manifest.get("id") != prefix + name or manifest.get("build_api") != 1 \
            or not manifest.get("badge") is String:
        push_error("Invalid build extension manifest: " + name)
        return {}
    return {"manifest": manifest, "script": entry, "bundled": true, "error": "",
        "badge": manifest.badge, "default_enabled": GameConfig.flag("plugins", name + "_enabled", true)}
