extends RefCounted
## Field guide available from Skipper and F1. Stable chapter
## indexes keep saved Back entries and existing navigation working.
const U = preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Platform := preload("res://desktop/platform.gd")
const CHAPTERS := [
    {
        "name": "Explore", "badge": "game", "icon": "house", "title": "Make yourself at home",
        "tip": "Click to walk or hold the left button and draw a path on the ground. Kitt runs to distant objects before acting. Move or press Esc to cancel.",
        "action": ["Open Pockets", "bag"],
        "also": ["Find a prop", "search"],
        "bindings": {"E":"interact", "F":"inspect", "F7":"graphics_lab"},
        "keys": [
            ["WASD / arrows", "Walk. Hold Shift to run."],
            ["Right drag", "Turn and tilt the camera."],
            ["+ / −", "Zoom the island camera. Two-finger scrolling also works."],
            ["Middle click", "Reset your view. F11 switches full screen."],
            ["F7", "Open Graphics lab to adjust effects while you play."],
            ["Click / E", "Use a device, sit down or talk to a neighbour."],
            ["Right click / F", "Open an object’s actions, including Hold and Move."],
            ["Esc", "Go back, free your hands or open settings."]
        ]
    },
    {
        "name": "Files", "badge": "bag", "icon": "usb", "title": "Pack a USB drive",
        "tip": "Open a USB drive in Pockets and choose Import files to copy files from your computer. You can also drag an island file onto the drive.",
        "action": ["Open Pockets", "bag"],
        "also": ["Organize files", "organize", {"from": "bag"}],
        "bindings": {"Ctrl + O":"import", "Ctrl + V":"paste_note", "I":"bag", "Space":"use", "X":"place", "Ctrl + F":"search"},
        "keys": [
            ["Ctrl + O", "Choose files or drop them onto the island. Originals stay put."],
            ["Ctrl + V", "Paste files, images, notes or links under the pointer or into open storage."],
            ["I", "Open Pockets. Choose the number of shortcuts in Pocket slots."],
            ["Pocket slots", "Press the key shown on a slot to hold its item."],
            ["Space", "See actions for the item in your hands."],
            ["X", "Place a held item or move a prop."],
            ["Display rack", "Click an empty shelf to arrange files in 3D."],
            ["Ctrl + F", "Locate a file, even inside a container."]
        ]
    },
    {
        "name": "Build", "badge": "build", "icon": "door", "title": "Shape a room",
        "tip": "In Homes, Quick room gives you walls and a roof. Project home adds a desk, furnishings and a choice of open plots.",
        "action": ["Start building", "build"],
        "also": ["Open map", "island_map"],
        "bindings": {
            "Ctrl + A":"build_select_all", "M":"build_move", "R":"build_rotate", "Shift + R":"build_reverse_rotate",
            "G":"build_grid", "H":"build_roofs", "[":"build_lower", "]":"build_raise", "Ctrl + Z":"build_undo", "Ctrl + Y":"build_redo"
        },
        "keys": [
            ["Click / drag", "Click to place. In Select, drag a piece to move it."],
            ["Drag the ground", "Select a group. Shift-click adds or removes pieces."],
            ["Ctrl + A", "Select all placed pieces in this area. Choose a finish to recolor the selection."],
            ["M / Esc", "Move a selection or cancel a move."],
            ["R / Shift + R", "Turn by 90° or fine-tune in 15° steps."],
            ["G / H", "Change grid spacing or toggle roofs."],
            ["Alt", "Hold to place small items on the ground."],
            ["[ / ]", "Lower or raise small objects and wall art."],
            ["Ctrl + Z / Ctrl + Y", "Undo or redo a build action."]
        ]
    },
    {
        "name": "Work", "badge": "work", "icon": "computer", "title": "Open the desktop",
        "tip": "Open an installed app from the island or use a physical computer to return to its app profile.",
        "action": ["Browser", "browser"],
        "also": ["Launcher", "quick_find"],
        "bindings": {"F8":"screens", "Ctrl + Alt + K":"quick_find", "Ctrl + K":"code"},
        "keys": [
            ["F8", "Open apps and screens."],
            ["Ctrl + Alt + K", "Find files, running apps and island tools."],
            ["Ctrl + K", "Open your desktop text editor."]
        ]
    },
    {
        "name": "Media", "badge": "radio", "icon": "tv", "title": "Play your collection",
        "tip": "Hold a tape and click a TV, or put a record in the stereo. A wall cinema can show either a photo or a video.",
        "action": ["Now playing", "media"],
        "keys": [
            ["Space / K", "Play or pause."],
            ["J / L", "Jump back or forward ten seconds."],
            ["Up / Down", "Adjust volume. Press M to mute."],
            ["Q", "Browse the collection and queue recordings."],
            ["B / N", "Play the previous or next recording."],
            ["P / C", "Float a movie or choose captions."],
        ]
    },
    {
        "name": "Travel", "badge": "travel", "icon": "windmill", "title": "Find a place to settle",
        "tip": "Each island keeps its landscape and buildings. Your pockets, projects and apps travel with you.",
        "action": ["Open Travel", "islands"],
        "also": ["New island", "region_form"],
        "bindings": {"T":"islands", "B":"build"},
        "keys": [
            ["T", "Search, create, or visit your saved locations."],
            ["Map pin", "Walk to nearby pins or fly to distant ones."],
            ["Go inside", "Select a house or shop on the map to enter it."],
            ["Build here", "Start building at the selected spot."],
            ["New island", "Choose a landscape and a starting layout."],
            ["Open meadow", "Start with clear land for your own design."],
            ["B", "In Builder, open Garden and drag to paint a stream or meadow outdoors."],
            ["Shift + drag", "Paint a rectangle with the selected brush."]
        ]
    },
    {
        "name": "Saves", "badge": "settings", "icon": "case", "title": "Keep a copy you can find",
        "tip": "Your island saves automatically. Save open documents before quitting.",
        "action": ["Find a file", "search", {"category": "Files"}],
        "also": ["Open Pockets", "bag"],
        "bindings": {"Ctrl + Z":"build_undo", "Ctrl + Y":"build_redo", "E":"interact", "F":"inspect"},
        "keys": [
            ["Ctrl + Z / Ctrl + Y", "Undo or redo a move in Builder."],
            ["Click / E", "Open a file with the default app for its type."],
            ["Right click / F", "Open file details and actions."],
            ["Export a copy", "Save an island file to your computer."],
            ["Export ZIP", "Back up a drive or container as an archive."],
            ["Open ZIP", "Bring copies back into a container or Pockets."]
        ]
    },
    {
        "name": "Browser", "badge": "browser", "icon": "link", "title": "Open your web browser",
        "tip": "Web links open in your default browser. Use the browser’s own controls for tabs and downloads.",
        "action": ["Open browser", "browser"],
        "keys": [
            ["Ctrl + L", "Open your web browser."],
            ["Open in browser", "Follow a saved web link from the island."]
        ]
    },
    {
        "name": "Web tools", "badge": "find", "icon": "shelf", "title": "Keep website references",
        "tip": "Paste a web address into Pockets or add a web link to the Research board.",
        "action": ["Pockets", "bag"],
        "also": ["Research board", "board"],
        "keys": [
            ["Paste", "Copy a link and select Paste in Pockets to save it."],
            ["Web link", "Add a link to the current sheet on the Research board."]
        ]
    },
    {
        "name": "Project files", "badge": "editor", "icon": "keyboard", "title": "Work in the linked folder",
        "tip": "Project files open in your desktop editor. Copy a file to Pockets to keep a separate island copy.",
        "action": ["Project files", "drawer"],
        "keys": [
            ["Ctrl + K", "Open your desktop editor."],
            ["Launcher", "Search saved project files."],
            ["Source pin", "Open the linked project file."],
            ["Open in default app", "Open an island copy in the app assigned to its file type."]
        ]
    },
    {
        "name": "Transfers", "badge": "transfers", "icon": "nas", "title": "Copy between desk and disk",
        "tip": "Open Project files on a computer to copy files to Pockets. Open Project files from a USB drive to copy files to the drive.",
        "action": ["Project drawer", "drawer"],
        "keys": [
            ["Project files", "Choose files to copy from the linked folder."],
            ["Ctrl + F", "Search names and paths in the tray."],
            ["Space", "Select a file. Use the arrows to move around."],
            ["Ctrl + A", "Select this page when the search box is closed."],
            ["Island files", "Choose saved island copies to export."],
            ["Review export", "Check the destination before copying to disk."],
            ["F5", "Refresh the tray after a change on disk."]
        ]
    },
    {
        "name": "Pinboard", "badge": "board", "icon": "board", "title": "Gather your references",
        "tip": "Add a web link or pin an island file to keep a reference on this sheet.",
        "action": ["Research board", "board"],
        "also": ["Open browser", "browser"],
        "keys": [
            ["N", "Start a note on the current sheet."],
            ["Pin file", "Reference a file and leave it in place."],
            ["Drag", "Move a card across the cork."],
            ["Double-click", "Open a card, or click twice on blank cork to write."],
            ["Thread", "Pick a second card to connect two ideas."],
            ["Ctrl + F", "Find a note, link or file on the board."],
            ["Export Markdown", "Keep a readable copy in Pockets."]
        ]
    },
    {
        "name": "Workshop", "badge": "devices", "icon": "plotter", "title": "Make an inbox that sorts",
        "tip": "Place a sorter from Studio, then choose Receive here. Connect each file type to its destination.",
        "action": ["Place a sorter", "build", {"kind": "sorter"}],
        "also": ["Find devices", "search", {"category": "Devices"}],
        "keys": [
            ["Connect", "Link a file type to a case, drive or device."],
            ["Sort tray", "Move the waiting files along your routes."],
            ["Sort on arrival", "Route new files as they come in."],
            ["Photo printer", "Choose a photograph and make a new print."],
            ["3D model", "Open a model to rotate it and check dimensions."],
            ["Back up", "Use a NAS to save a new ZIP in a chosen folder."]
        ]
    },
    {
        "name": "PC apps", "badge": "desktop_browser", "icon": "computer", "title": "Bring a window to your desk",
        "tip": "Choose an app on your computer, then pick a window. Your tabs, conversations and accounts stay in the Windows app.",
        "action": ["T3 Code", "t3"],
        "also": ["Web on PC", "t3", {"native": "browser"}],
        "extra": ["WeChat", "t3", {"native": "wechat"}],
        "keys": [
            ["F8", "Choose an app or window."],
            ["Click", "Open flat. Drag its title bar or outer edges."],
            ["Esc", "Walk away and leave your app running."],
            ["F9", "Check live capture and rendering performance."],
            ["Ctrl + T", "Open T3 Code from the island."],
            ["Web on PC", "Choose a Chrome or Edge window."],
            ["WeChat", "Pick your WeChat window to continue a chat."],
            ["Island", "Return the window to Windows and keep playing."]
        ]
    },
]
const WORKSPACE := {
    "name": "App windows", "badge": "desktop_browser", "icon": "computer", "title": "Work across several windows",
    "tip": "Super is the Windows key. WSLg also accepts Ctrl + left Alt. Use the layout icon beside the island button for layouts and Focus.",
    "action": ["All apps", "app_library"],
    "also": ["Browser", "browser"],
    "extra": ["T3 Code", "t3"],
    "desktop_actions": ["back","launcher","app_library","keys","layout","split","float","minimize","focus","next","desktop_screens","desktop_stats","desktop_fullscreen"],
    "keys": [
        ["Super + Space", "Find an app or window on this desk."],
        ["Drag title bar", "Move a floating app or swap tiles."],
        ["Right-click dock icon", "Manage the app from its menu."],
        ["Super + arrows", "Focus next pane. Add Shift to move it."],
        ["Super + L", "Cycle layouts. Super + J flips a Dwindle split."],
        ["Super + T", "Float a pane or return it to its tile."],
        ["Super + 1–0", "Switch workspace. Add Shift to send a window."],
        ["Super + M", "Minimize. Click its dock icon to restore."],
        ["Super + P", "Pause the island and mute game audio."],
        ["Super + K", "Search shortcuts. In WSLg try Ctrl + Alt + /."],
        ["Ctrl + F8", "Cycle apps on this workspace."],
        ["Esc", "Send Escape to the focused app."],
        ["Super + Shift + Esc", "Leave fullscreen or return to the island."]
    ]
}

# Use Linux controls for the nested compositor. Windows still has its
# own browser, editor and sign-in controls.
const LINUX_TOPICS := {
    "PC apps": WORKSPACE,
    "Browser": {
        "name":"Browsers", "badge":"browser", "icon":"link", "title":"Browse from your desk",
        "tip":"Open a browser from All apps. Click the island button in the dock to return to the island and leave the browser running.",
        "action":["Browser","browser"], "also":["All apps","app_library"],
        "bindings":{"Super + Shift + Esc":"back", "Ctrl + L":"address", "Ctrl + Alt + K":"quick_find", "Ctrl + Alt + A":"all_apps", "F8":"screens"},
        "keys":[
            ["Super + Shift + Esc","Leave fullscreen or return to the island."],
            ["Esc","Send Escape to the focused app."],
            ["Ctrl + L","On the island, resume your chosen browser."],
            ["Address bar","In a browser, press Ctrl + L to select the address bar."],
            ["Ctrl + T","Open a tab in the same profile."],
            ["Ctrl + D","Bookmark this page in your browser."],
            ["Ctrl + Alt + K","Find a browser by name, title or desk."],
            ["Ctrl + Alt + A","Search installed apps."],
            ["F8","Choose Personal apps for your original login."]
        ]
    },
    "Web tools": {
        "name":"Launcher","badge":"launcher","icon":"shelf","title":"Find work across your island",
        "tip":"The Launcher suggests apps you use often. Search app names, windows and files across computers. Use the pencil to name a window.",
        "action":["Launcher","quick_find"],"also":["Agents","quick_find",{"filter":"Agents"}],
        "bindings":{"Super + Space":"launcher", "Ctrl + Alt + K":"quick_find"},
        "keys":[
            ["Super + Space / Ctrl + Alt + K","Open from the island or a running app."],
            ["Windows","Find apps by desk, name or status."],
            ["Agents","Find coding agent apps and windows."],
            ["Recent","Reopen an app profile after it closed."],
            ["Detached","Reattach an app that has no screen."],
            ["Tab","Cycle filters. Add Shift to go back."],
            ["↑ / ↓","Select a result."],
            ["Enter","Open the highlighted match."],
            ["Shift + Enter","Open another window for the highlighted app."],
            ["Ctrl + Enter","Visit the object when a location appears."],
            ["Esc","Return to the app you were using."]
        ]
    },
    "Project files": {
        "name":"Project files","badge":"editor","icon":"keyboard","title":"Work in the linked folder",
        "tip":"Mousepad opens the original file. Copy a file into Pockets to keep a separate version.",
        "action":["Project files","drawer"],"also":["Mousepad","editor"],
        "bindings":{"Ctrl + K":"code", "Ctrl + T":"t3", "F8":"screens"},
        "keys":[
            ["Computer","Open Project files at a desk."],
            ["Mousepad","Select a text file to edit the original."],
            ["Ctrl + S","Save in Mousepad before leaving the game."],
            ["Ctrl + K","Open Mousepad from the island."],
            ["Ctrl + T","Open T3 Code from the island."],
            ["Terminal","Start a shell in the desk’s folder."],
            ["F8","Open Codex CLI, Claude Code or OpenCode on this desk."]
        ]
    }
}

static func _topic(app, chapter: int) -> Dictionary:
    var item: Dictionary = CHAPTERS[chapter]
    var topic: Dictionary = (LINUX_TOPICS.get(item.name,item) if app.feeds.nested else item).duplicate(true)
    if item.name == "Saves" and Platform.portable_trial():
        topic.tip = L10n.text("Quitting this trial deletes your island and its saves.")
    var model = app.monitors.workspace.keys.bindings if app.feeds.nested else null
    if model:
        if item.name == "Work": topic.action = ["All apps","app_library"]
        if item.name == "Explore": topic.keys[3][1] = L10n.text("Reset your view.")
        _show_shortcuts(topic,model)
    for contribution in app.plugins.call_hook(&"guide_keys",[item.name]):
        if not contribution is Array or contribution.is_empty(): continue
        var rows: Array = [contribution] if contribution[0] is String else contribution
        for entry: Array in rows:
            if entry.size() == 2: topic.keys.insert(maxi(0, topic.keys.size() - 1), entry)
    return topic


static func _show_shortcuts(topic: Dictionary, model) -> void:
    if topic.has("desktop_actions"):
        topic.tip = L10n.text("Super uses %s. In Settings, use Desktop for layouts and Controls for keyboard shortcuts.") % model.PREFIXES[model.prefix]
        topic.keys = [["Esc",L10n.text("Send Escape to the focused app.")]]
        for id in topic.desktop_actions:
            var shortcut: String = model.hint(id)
            if shortcut: topic.keys.append([shortcut,model.rows[id].title])
        return
    # Resolve only island actions. Browser, tray and plugin keys have their own meanings.
    var bindings: Dictionary = topic.get("bindings",{})
    if bindings.is_empty(): return
    for entry: Array in topic.keys:
        var labels: PackedStringArray = entry[0].split(" / ")
        for i in labels.size():
            var id: String = bindings.get(labels[i],"")
            if id: labels[i] = L10n.text(model.label(model.active_code(id)))
        match entry[0]:
            "Click / E": entry[0] = L10n.text("Click / ") + labels[1]
            "Right click / F": entry[0] = L10n.text("Right click / ") + labels[1]
            _: entry[0] = " / ".join(labels)


static func draw(app, body: VBoxContainer, actions: Control, chapter: int, change: Callable) -> void:
    var info: Dictionary = _topic(app,chapter)
    var row := U.row(body,U.SM)
    U.wrap(U.txt(row,L10n.text("Field guide"),U.BODY,U.INK,U.HEAVY))
    U.round_btn(row,"left",L10n.text("Previous topic"),change.bind(chapter-1),U.ACTION,U.FACE).name = "GuidePrevious"
    var index := U.dropdown(row,L10n.text("Field guide"))
    index.name = "GuideIndex"
    for i in CHAPTERS.size():
        var topic: Dictionary = CHAPTERS[i]
        if app.feeds.nested: topic = LINUX_TOPICS.get(topic.name,topic)
        index.add_item(L10n.text(topic.name))
        index.set_item_tooltip(i,L10n.text(topic.title))
    index.select(chapter)
    index.item_selected.connect(change)
    U.round_btn(row,"right",L10n.text("Next topic"),change.bind(chapter+1),U.ACTION,U.FACE).name = "GuideNext"
    var page := U.sheet(body,U.WHITE,U.R_CARD,U.LG,U.LG)
    page.name = "GuidePage"
    var content := U.col(page,U.GAP)
    U.wrap(U.txt(content,L10n.text(info.title),U.LEAD,U.HEADING_INK,U.HEAVY)).name = "GuideTitle"
    U.wrap(U.txt(content,L10n.text(info.tip),U.SMALL,U.SOFT)).name = "GuideTip"
    for i in info.keys.size():
        _entry(content,info.keys[i],i)
    var footer := Layout.flow(actions,U.GAP)
    U.stretch(footer)
    footer.alignment = FlowContainer.ALIGNMENT_END
    _jump(app,footer,info.action,"GuideAction")
    if info.has("also"): _jump(app,footer,info.also,"GuideAlternative")
    if info.has("extra"): _jump(app,footer,info.extra,"GuideExtra")


static func _entry(parent: Control, parts: Array, index: int) -> void:
    var row := U.row(parent)
    row.name = "GuideRow" + str(index)
    var pad := U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
    var chip := U.sheet(pad,&"guide.key_background",U.R_SMALL,U.GAP,U.XS)
    var base: StyleBoxFlat = chip.get_theme_stylebox("panel")
    U.bind_color(base,^"border_color",&"guide.key_border","border")
    for side in ["top","left","right"]:
        U.bind_appearance(base,NodePath("border_width_" + side),U.px.bind(U.RULE))
    U.bind_appearance(base,^"border_width_bottom",U.px.bind(U.SELECT))
    U.min_width(chip, U.TOOL)
    U.txt(chip,L10n.text(parts[0]),U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    U.wrap(U.txt(row,L10n.text(parts[1]),U.BODY,U.INK,U.REGULAR))


static func _jump(app, row: Control, recipe: Array, id: String) -> void:
    var primary := id == "GuideAction"
    var args: Dictionary = recipe[2].duplicate(true) if recipe.size() > 2 else {}
    var button := U.button(row, L10n.text(recipe[0]), app.open.bind(recipe[1], args),
        U.ACTIVE if primary else U.FACE, U.ACTIVE_INK if primary else U.INK, "", U.ACTION)
    button.name = id
