extends RefCounted
## Shortcut IDs can be saved. Device addresses stay in the device directory.
const Apps := preload("res://desktop/linux_apps.gd")
const Agents := preload("res://desktop/agent_providers.gd")
const DEFAULT_TOP := ["bag", "visor", "devices"]
const CONTROL_SYMBOLS := {"devices":"desktop", "settings":"settings", "sliders":"sliders", "more":"more"}
const PAIRED_DEVICE := "paired_device_"


static func entries(app) -> Dictionary:
    var actions := {
        "help":[L10n.text("Controls"),"help"], "bag":[L10n.text("Pockets"),"bag"],
        "build":[L10n.text("Build"),"build"],
        "t3":["T3 Code","t3"],
        "settings":[L10n.text("Settings"),"settings"], "devices":[L10n.text("Devices"),"devices"], "connections":[L10n.text("Wi-Fi & Bluetooth"),"wifi"],
        "islands":[L10n.text("Travel"),"location"], "media":[L10n.text("Now playing"),"note"],
        "browser":[L10n.text("Browser"),"browser"]
    }
    var contributed := {}
    for provided in app.plugins.call_hook(&"hud_actions"):
        if provided is Dictionary: contributed.merge(provided)
    if preload("res://desktop/platform.gd").computer_settings(): actions.system_panel = [L10n.text("System tray"),"sliders"]
    if app.feeds.nested:
        if Apps.available("t3"): actions.t3[1] = "app_t3"
        else: actions.erase("t3")
        if Apps.browsers().is_empty(): actions.erase("browser")
        actions.app_library = [L10n.text("All apps"),"all_apps"]
        actions.selected_agent = [L10n.text("Harness"),"terminal"]
        var provider: String = app.db.settings.get("tutorial_agent","")
        if Agents.PROVIDERS.has(provider) and Agents.new(app).available():
            var entry: Array = Agents.PROVIDERS[provider]
            actions.selected_agent = [entry[0],"agent_apps/" + entry[2]]
        for entry: Array in Apps.entries():
            if entry[0] != "t3": actions["app_" + entry[0]] = [entry[1],entry[2]]
    else:
        actions.search = [L10n.text("Locate"),"find"]
        if OS.get_name() == "macOS":
            actions.app_library = [L10n.text("Mac apps"),"all_apps"]
            actions.mac_claude = ["Claude Code","claude"]
            actions.mac_claude_chat = ["Claude Desktop","claude"]
    actions.launcher = [L10n.text("Launcher"),"launcher"]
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
