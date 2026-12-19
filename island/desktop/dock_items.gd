extends RefCounted

const WINDOWS := "windows"
const APP := "app:"
const HIDDEN_APP := "hide:"
const DEFAULT := ["workspace", WINDOWS, "new", "find", "audio", "system", "pip", "watch", "focus", "layout", "island"]
const CONTROLS := {
    "workspace": ["Computers & workspaces", "laptop", 0],
    WINDOWS: ["Other open windows", "grid", 1],
    "new": ["New window", "plus", 1],
    "find": ["Find", "find", 2],
    "audio": ["Sound sources", "volume", 2],
    "system": ["System", "sliders", 2],
    "pip": ["Pip activity", "agent", 2],
    "watch": ["CPU, RAM & free space", "clock", 2],
    "focus": ["Exit Focus mode", "moon", 2],
    "layout": ["Layout", "dwindle", 3],
    "island": ["Return to island", "island", 3],
}

static func clean(entries: Array) -> Array[String]:
    var result: Array[String] = []
    var seen := {}
    for entry: Variant in entries:
        if not entry is String: continue
        var key: String = entry
        if key.begins_with(HIDDEN_APP): key = APP + key.trim_prefix(HIDDEN_APP)
        if not CONTROLS.has(key):
            if not key.begins_with(APP) or not key.trim_prefix(APP).replace("-", "_").is_valid_ascii_identifier():
                continue
        if seen.has(key): continue
        seen[key] = true
        result.append(entry)
    return result

static func group(key: String) -> int:
    return CONTROLS.get(key, CONTROLS[WINDOWS])[2]
