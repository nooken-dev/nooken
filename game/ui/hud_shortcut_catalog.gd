extends RefCounted
## Shortcut IDs can be saved. Device addresses stay in the device directory.
const Apps := preload("res://desktop/linux_apps.gd")
const Agents := preload("res://ui/tutorial_agents.gd")
const DEFAULT_TOP := ["bag", "visor", "devices"]
const CONTROL_SYMBOLS := {"devices":"desktop", "settings":"settings", "sliders":"sliders", "more":"more"}
const PAIRED_DEVICE := "paired_device_"


static func entries(app) -> Dictionary:
    var actions := {
        "help":["Controls","help"], "bag":["Pockets","bag"],
        "build":["Build","build"], "camera":[], "tuner":[],
        "codex":["Pip chat" if app.feeds.nested else "Codex","agent"], "t3":["T3 Code","t3"],
        "album":[], "style":["Outfits","style"],
        "settings":["Settings","settings"], "devices":["Devices","devices"], "connections":["Wi-Fi & Bluetooth","wifi"],
        "islands":["Islands","location"], "media":["Now playing","note"],
        "browser":["Browser","browser"]
    }
    var contributed := {}
    for provided in app.plugins.call_hook(&"hud_actions"):
        if provided is Dictionary: contributed.merge(provided)
    # Preserve the catalog positions for formerly built-in actions.
    for id in ["camera", "tuner", "album"]:
        if contributed.has(id): actions[id] = contributed[id]
        else: actions.erase(id)
    if app.modules.options.system.supported(): actions.system_panel = ["System tray","sliders"]
    if app.feeds.nested:
        actions.t3[1] = "app_t3"
        actions.app_library = ["All apps","all_apps"]
        var provider: String = app.db.settings.get("tutorial_agent","")
        if Agents.PROVIDERS.has(provider) and Agents.new(app).available():
            var entry: Array = Agents.PROVIDERS[provider]
            actions.selected_agent = [entry[0],"agent_apps/" + entry[2]]
        for entry: Array in Apps.entries():
            if entry[0] != "t3": actions["app_" + entry[0]] = [entry[1],entry[2]]
    else:
        actions.search = ["Locate","find"]
        if OS.get_name() == "macOS":
            actions.app_library = ["Mac apps","all_apps"]
            actions.mac_claude = ["Claude Code","claude"]
            actions.mac_claude_chat = ["Claude Chats","claude"]
    actions.launcher = ["Launcher","launcher"]
    actions.merge(contributed)
    var links = app.modules.devices.links
    for kind: String in links.kinds:
        var icon := "link" if kind == "hub" else "devices"
        for device: Dictionary in links.items(kind):
            actions[PAIRED_DEVICE + device.id] = [device.name,icon]
    return actions


static func is_device(id: String, entry: Array) -> bool:
    # Plugin entries can add a category after the optional key hint.
    return id in ["devices","connections"] or id.begins_with(PAIRED_DEVICE) \
        or (entry.size() > 3 and entry[3] == "device")


static func open_paired_device(app, id: String) -> bool:
    if not id.begins_with(PAIRED_DEVICE): return false
    app.open("devices",{"device":id.trim_prefix(PAIRED_DEVICE)})
    return true
