extends RefCounted

const WINDOWS := "windows"
const DIVIDER := "divider"
const APP := "app:"
const HIDDEN_APP := "hide:"
const DEFAULT := ["workspace", DIVIDER, WINDOWS, "new", DIVIDER, "find", "audio", "system", "pip", "watch", "focus", DIVIDER, "layout", "island"]
const CONTROLS := {
    "workspace": ["Computers & workspaces", "laptop"],
    WINDOWS: ["Other open windows", "grid"],
    "new": ["New window", "plus"],
    "find": ["Find", "find"],
    "audio": ["Sound sources", "volume"],
    "system": ["System", "sliders"],
    "pip": ["Pip activity", "agent"],
    "watch": ["CPU, RAM & free space", "clock"],
    "focus": ["Exit Focus mode", "moon"],
    "layout": ["Layout", "dwindle"],
    "island": ["Return to island", "island"],
    DIVIDER: ["Divider", "divider"],
}

static func clean(entries: Array) -> Array[String]:
    var result: Array[String] = []
    var seen := {}
    for entry: Variant in entries:
        if not entry is String: continue
        if entry == DIVIDER:
            result.append(entry)
            continue
        var key: String = entry
        if key.begins_with(HIDDEN_APP): key = APP + key.trim_prefix(HIDDEN_APP)
        if not CONTROLS.has(key):
            if not key.begins_with(APP) or not key.trim_prefix(APP).replace("-", "_").is_valid_ascii_identifier():
                continue
        if seen.has(key): continue
        seen[key] = true
        result.append(entry)
    return result
