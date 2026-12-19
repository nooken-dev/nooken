extends RefCounted
## Shortcut IDs can be saved. Device addresses stay in the device directory.
const Apps := preload("res://desktop/linux_apps.gd")
const DEFAULT_TOP := ["bag", "visor", "devices"]
const PAIRED_DEVICE := "paired_device_"


static func entries(app) -> Dictionary:
    var actions := {
        "help":["Controls","help"], "bag":["Pockets","bag"],
        "build":["Build","build"], "camera":["Camera","camera"], "tuner":["Cove Radio","radio"],
        "codex":["Pip chat" if app.feeds.nested else "Codex","agent"], "t3":["T3 Code","t3"],
        "album":["Album","album"], "style":["Outfits","style"],
        "settings":["Settings","settings"], "devices":["Devices","devices"], "connections":["Wi-Fi & Bluetooth","wifi"],
        "projects":["Work corners","work"], "islands":["Islands","location"], "media":["Now playing","note"]
    }
    if app.pages.has("home_assistant"): actions.home_assistant = ["Home Assistant","home"]
    if app.modules.options.system.supported(): actions.system_panel = ["System tray","sliders"]
    if app.feeds.nested:
        actions.t3[1] = "app_t3"
        actions.launcher = ["Launcher","launcher"]
        actions.quick_find = ["Quick find","find"]
        actions.app_library = ["All apps","all_apps"]
        for entry: Array in Apps.entries():
            if entry[0] != "t3": actions["app_" + entry[0]] = [entry[1],entry[2]]
    else:
        actions.browser = ["Browser","browser"]
        actions.editor = ["Code","editor"]
        actions.search = ["Locate","find"]
        if OS.get_name() == "macOS":
            actions.app_library = ["Mac apps","all_apps"]
            actions.mac_claude = ["Claude Code","claude"]
            actions.mac_claude_chat = ["Claude Chats","claude"]
    for provided in app.plugins.call_hook(&"hud_actions"):
        if provided is Dictionary: actions.merge(provided)
    var links = app.modules.devices.links
    for kind: String in links.kinds:
        var icon := "link" if kind == "hub" else "devices"
        for device: Dictionary in links.items(kind):
            actions[PAIRED_DEVICE + device.id] = [device.name,icon]
    return actions


static func is_device(id: String, entry: Array) -> bool:
    # Plugin entries can add a category after the optional key hint.
    return id in ["devices","connections","home_assistant"] or id.begins_with(PAIRED_DEVICE) \
        or (entry.size() > 3 and entry[3] == "device")


static func open_paired_device(app, id: String) -> bool:
    if not id.begins_with(PAIRED_DEVICE): return false
    app.open("devices",{"device":id.trim_prefix(PAIRED_DEVICE)})
    return true
