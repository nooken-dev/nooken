extends RefCounted
## Settings and Launcher share the same visible destinations. Each row names
## the control, its localized label, extra search terms and (only for links)
## a page. Optional labels also find the owning control by a translated choice
## or section title. Following a link preserves its arguments and Back target.
const Book := preload("res://ui/menu_book.gd")
const GraphicsEffects := preload("res://world/graphics_effects.gd")
const DESTINATIONS := {
    "environment": [
        ["lighting0", "Time of day", "lighting clock sky", "", ["Day","Sunset","Night","Local time"]],
        ["weather0", "Weather", "sky", "", ["Clear","Rain","Snow"]],
        ["wildlife", "Wildlife", "birds fish insects animals"],
    ],
    "appearance": [
        ["app_theme0", "Color theme", "colours", "", ["Light","Dark","System"]],
        ["reduced_motion", "Reduce motion", "reduced animation flashes accessibility"],
    ],
    "graphics": [
        ["DisplaySettings", "Displays", "screen monitor outputs arrangement wallpaper", "displays"],
        ["fullscreen", "Full screen", "fullscreen windowed"],
        ["quality0", "Graphics quality", "preset", "", ["Low","Balanced","High","Ultra"]],
        ["OpenVisualEffects", "Visual effects", "effects graphics", "visual_effects", ["Live preview"]],
        ["render_percent", "3D render scale", "resolution graphics performance"],
        ["fps", "Show frame rate", "fps counter"],
        ["FrameLimit", "Frame rate limit", "fps cap framerate performance"],
        ["vsync", "VSync", "vertical sync tearing"],
        ["battery_saver", "Battery saver", "power"],
        ["focus", "Distance blur", "focus depth effects"],
        ["cinematic", "Cinematic effects", "lighting lens bokeh"],
    ],
    "audio": [
        ["master", "Master volume", "sound speaker mixer mute"],
        ["ambience", "Ambience", "ambient volume nature mute"],
        ["effects", "Sound effects", "sfx volume mute"],
        ["footsteps", "Footsteps", "walking steps sound volume mute"],
        ["directional", "Directional sound", "spatial stereo"],
        ["ResetVolumes", "Reset volume levels", "restore mixer defaults"],
    ],
    "desktop": [
        ["OpenWindowSettings", "Window layout", "tiling floating desktop windows arrangement", "window_settings"],
        ["OpenDockSettings", "Customize dock", "icons shortcuts taskbar compact full width", "dock_settings",
            ["Dock position","Dock size","Dock width","Compact","Full width","Visibility","App titles",
                "Reserve space","Auto-hide","Overlay","Clock","Device volume","Screen brightness","Battery"]],
        ["OpenAppShortcuts", "App shortcuts", "linux programs launcher", "app_shortcuts"],
        ["sharing_position0", "Sharing banner position", "screen share stop sharing"],
    ],
    "hud": [
        ["EditHud", "Edit HUD", "arrange shortcuts corners", "hud_shortcuts"],
        ["HudTab_widgets", "Widgets", "column size visibility reorder 小组件", "hud_shortcuts",
            ["Show widgets","Use game theme","Width"]],
        ["OpenHudAnimation", "HUD animation", "motion speed dock windows", "hud_animation",
            ["Transition","Exit time","Return time","Stagger spread","Slide","Fade","Instant"]],
        ["pockets_position0", "Pockets position", "inventory quickbar slots top bottom"],
    ],
    "controls": [
        ["EditKeybindings", "Keyboard shortcuts", "hotkeys key bindings super windows key ctrl atalhos 键盘 快捷键", "keys"],
        ["ControlsGuide", "Island controls", "F1 field guide movement camera help", "help"],
        ["ReplayTutorial", "Replay tutorial", "learn practice introduction"],
        ["cursor0", "Mouse pointer", "cursor", "", ["Glove"]],
    ],
    "connectivity": [
        ["OpenConnections", "Wi-Fi", "wifi wireless networks internet connections", "connections"],
        ["OpenBluetooth", "Bluetooth", "pair nearby devices connections", "connections"],
        ["OpenTailscale", "Tailscale", "vpn network tailnet", "tailscale"],
    ],
    "integrations": [
        ["OpenPlugins", "Plugins", "extensions add-ons addons install", "plugins"],
        ["OpenDevices", "Devices", "paired devices", "devices"],
    ],
    "agents": [
        ["AgentAccess", "Agent access", "permissions tools mcp", "agent_access", ["Panel controls","Engine logs"]],
        ["AddCharacterRule", "Character rules", "agent models runtimes crew workers appearance"],
    ],
    "system": [
        ["InterfaceLanguage", "Language", "interface translation english portuguese chinese português inglês chinês tradução 简体中文 英语 葡萄牙语 翻译"],
        ["OpenSystem", "Computer settings", "clock taskbar", "system_panel",
            ["Power","Accounts","Date & time","Sound","Tray"]],
        ["Backups", "Settings backups", "restore preferences import export", "backup"],
        ["OpenStockSettings", "Stock settings", "configuration values colors toml", "stock_settings"],
        ["GameVersion", "Game updates", "version build"],
        ["SystemResources", "Resources", "memory storage disk drive space"],
        ["QuitGame", "Quit game…", "exit close session"],
    ],
}


static func available(app, item: Array) -> bool:
    match item[0]:
        "battery_saver": return app.battery_saver.supported()
        "sharing_position0": return OS.get_name() == "Linux"
        "OpenAppShortcuts": return app.feeds.nested and app.pages.has("app_shortcuts")
        "EditKeybindings": return app.feeds.nested or app.pages.has("stock_settings")
        "OpenWindowSettings", "OpenDockSettings":
            if not app.feeds.nested: return app.pages.has("stock_settings")
    return item.size() < 4 or not item[3] or app.pages.has(item[3])


static func add_to(index, app, launcher := false) -> void:
    for category: String in Book.SETTINGS:
        var tab: Array = Book.SETTINGS[category]
        var title := L10n.text(tab[0])
        var base := {"type":"setting", "category":category, "destination":"", "link":false,
            "title":title, "symbol":tab[1], "tag":L10n.text("Settings"),
            "detail":L10n.text("Settings category"), "action":L10n.text("Open")}
        index.add(base.duplicate(), tab[0], 21)
        for item: Array in DESTINATIONS[category]:
            if not available(app,item): continue
            # The desktop shortcut command and Tailscale plugin have Launcher entries.
            if launcher and (item[0] == "OpenTailscale" or item[0] == "EditKeybindings" and app.feeds.nested):
                continue
            var row := base.duplicate()
            row.title = L10n.text(item[1])
            row.detail = title
            row.destination = item[0]
            # A tab inside a page has a distinct search result, but uses
            # the same parent link and Back path as the rest of the editor.
            row.control = "EditHud" if item[0] == "HudTab_widgets" else item[0]
            row.link = item.size() >= 4 and not item[3].is_empty()
            var terms := PackedStringArray([tab[0],item[1],item[2]])
            if item.size() > 4:
                for label: String in item[4]:
                    terms.append(label)
                    terms.append(L10n.weather(label) if row.destination == "weather0" else L10n.text(label))
            index.add(row, " ".join(terms), 20)
            if row.destination == "OpenVisualEffects": _add_effects(index,row)


# A tuning control lives on its effect's page. Search the labels in both
# languages, presenting one result per page even if several sliders match.
static func _add_effects(index, parent: Dictionary) -> void:
    for effect: Dictionary in GraphicsEffects.entries():
        var row := parent.duplicate()
        row.destination = "GraphicsDetails_" + effect.id
        row.effect = effect.id
        row.title = L10n.text(effect.label)
        row.detail = parent.title + " · " + L10n.text(effect.group)
        row.symbol = "sliders"
        var terms := PackedStringArray([effect.label,effect.group,effect.amount,L10n.text(effect.amount)])
        for detail: Dictionary in GraphicsEffects.tuning(effect.id):
            terms.append(detail.label)
            terms.append(L10n.text(detail.label))
        index.add(row, " ".join(terms), 19)
