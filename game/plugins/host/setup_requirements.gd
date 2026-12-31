extends RefCounted
## Setup data is rendered by the host. It is never passed to the Wasm runtime.

static func read(value: Variant) -> Dictionary:
    if not value is Dictionary or value.keys().any(func(key): return key not in ["ubuntu_packages", "publisher", "companion"]):
        return _invalid()
    if value.is_empty(): return {}
    var packages: Variant = value.get("ubuntu_packages", [])
    var publisher: Variant = value.get("publisher", {})
    var companion: Variant = value.get("companion")
    if value.has("companion"):
        var registry_id := RegEx.create_from_string("^[a-z][a-z0-9]*(?:-[a-z0-9]+)*\\z")
        if not companion is String or companion.length() > 64 or not registry_id.search(companion):
            return {"error": L10n.text("Use a registry ID for the managed companion.")}
    if not packages is Array or packages.size() > 8 or not publisher is Dictionary:
        return _invalid()
    var identifiers := RegEx.create_from_string("^[a-z0-9][a-z0-9-]{0,62}[a-z0-9]\\z")
    var seen := {}
    for package: Variant in packages:
        if not package is String or not identifiers.search(package) or seen.has(package):
            return _invalid()
        seen[package] = true
    if not publisher.is_empty():
        if publisher.keys().any(func(key): return key not in ["name", "url", "command"]):
            return _invalid()
        var url: Variant = publisher.get("url")
        var name: Variant = publisher.get("name")
        var command: Variant = publisher.get("command", "")
        var https := RegEx.create_from_string("^https://[a-zA-Z0-9][a-zA-Z0-9.-]*[a-zA-Z0-9](/[^\\s\\\\]*)?$")
        if not _line(name, 60) or not _line(url, 512) or not https.search(url) or not _line(command, 1024, true):
            return _invalid()
    if packages.is_empty() and publisher.is_empty() and not companion: return _invalid()
    var requirements := {"ubuntu_packages": packages, "publisher": publisher}
    if companion: requirements.companion = companion
    return requirements


static func _line(value: Variant, limit: int, empty := false) -> bool:
    if not value is String or value.length() > limit or value != value.strip_edges(): return false
    if value.is_empty(): return empty
    for index in value.length():
        var character: int = value.unicode_at(index)
        if character < 32 or (character >= 127 and character <= 159) \
                or (character >= 0x2028 and character <= 0x202e) or (character >= 0x2066 and character <= 0x2069):
            return false
    return true


static func _invalid() -> Dictionary:
    return {"error": L10n.text("List valid Ubuntu package names and an HTTPS publisher setup page. Setup commands must be a single line.")}
