extends RefCounted

const APPLICATIONS := "applications"
const DIVIDER := "divider"
const SPLITTER := "splitter"
const SEPARATORS := [DIVIDER, SPLITTER]
const DEFAULT := ["workspace", DIVIDER, APPLICATIONS, "new", "audio", "watch", "focus", "layout", "island",
    DIVIDER, "wifi", "brightness", "volume", "battery", "clock"]
const CONTROLS := {
    "workspace": ["Workspaces", "laptop"],
    APPLICATIONS: ["Applications", "grid"],
    "new": ["Launcher", "plus"],
    "audio": ["Sound sources", "volume"],
    "wifi": ["Wi-Fi", "wifi"],
    "bluetooth": ["Bluetooth", "bluetooth"],
    "volume": ["Device volume", "volume"],
    "brightness": ["Screen brightness", "sun"],
    "battery": ["Battery", "battery"],
    "clock": ["Clock", "clock"],
    "system": ["System", "sliders"],
    "watch": ["CPU, RAM & free space", "clock"],
    "focus": ["Exit Focus mode", "moon"],
    "layout": ["Layout", "dwindle"],
    "island": ["Location", "island"],
    DIVIDER: ["Divider", "divider"],
    SPLITTER: ["Splitter", "split"],
}

static func clean(entries: Array) -> Array[String]:
    var result: Array[String] = []
    var seen := {}
    for entry: Variant in entries:
        if not entry is String: continue
        if entry in SEPARATORS:
            result.append(entry)
            continue
        var key: String = "new" if entry=="find" else entry
        # Older layouts place the full group where their first visible app entry was.
        if key == "windows" or (key.begins_with("app:") and key.trim_prefix("app:").replace("-", "_").is_valid_ascii_identifier()):
            key = APPLICATIONS
        if not CONTROLS.has(key) or seen.has(key): continue
        seen[key] = true
        result.append(key)
    return result
