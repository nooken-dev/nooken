extends RefCounted
## Field guide available from Skipper, the phone and F1. Stable chapter
## indexes keep saved Back entries and existing navigation working.
const U = preload("res://ui/paint.gd")
const Art = preload("res://options/guide_icons.gd")
const CHAPTERS := [
    {
        "name": "Explore", "badge": "game", "icon": "house", "title": "Make yourself at home",
        "tip": "Click to walk or hold the left button and draw a path on the ground. Kitt runs to distant objects before acting. Move or press Esc to cancel.",
        "action": ["Open phone", "phone"],
        "also": ["Find a prop", "search"],
        "keys": [
            ["WASD / arrows", "Walk. Hold Shift to run."],
            ["Right drag", "Turn and tilt the camera. Scroll to zoom."],
            ["Middle click", "Reset your view. F11 switches full screen."],
            ["Click / E", "Use a device, sit down or talk to a neighbour."],
            ["Right click / F", "Open an object’s actions, including Hold and Move."],
            ["Tab", "Open or put away your phone."],
            ["Esc", "Go back, free your hands or open settings."]
        ]
    },
    {
        "name": "Files", "badge": "bag", "icon": "usb", "title": "Pack a USB drive",
        "tip": "Drop one Windows file onto a table or shelf. Drag it to a USB drive, then plug it into a computer. Ctrl + Z undoes a move.",
        "action": ["Open pockets", "bag"],
        "also": ["Organize files", "organize", {"from": "bag"}],
        "keys": [
            ["Drop / Ctrl + O", "Bring copies onto the island. Originals stay put."],
            ["Ctrl + V", "Paste files, images, notes or links under the pointer or into open storage."],
            ["I", "Open Pockets and Locker. Set the number of circles in Settings → Pockets."],
            ["1 – 9, 0", "Hold the item in that slot. The 0 key selects slot 10."],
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
        "also": ["Open map", "islands"],
        "keys": [
            ["Click / drag", "Click to place. In Select, drag a piece to move it."],
            ["Drag the ground", "Select a group. Shift-click adds or removes pieces."],
            ["M / Esc", "Move a selection or cancel a move."],
            ["R / Shift + R", "Turn by 90° or fine-tune in 15° steps."],
            ["G / H", "Change grid spacing or toggle roofs."],
            ["Alt", "Hold to place small items on the ground."],
            ["[  /  ]", "Lower or raise small objects and wall art."],
            ["Ctrl + Z / Y", "Undo or redo a build action."]
        ]
    },
    {
        "name": "Work", "badge": "work", "icon": "computer", "title": "Set up a work corner",
        "tip": "Link a folder, then Build home or Build workstation. Saving in a linked folder changes the original on your computer.",
        "action": ["Work corners", "projects"],
        "also": ["New corner", "corner_form"],
        "extra": ["Quick find", "quick_find"],
        "keys": [
            ["M", "Choose a work corner on the island."],
            ["Ctrl + 1 – 6", "Switch to an assigned work corner."],
            ["Ctrl + Space", "Resume the last view in this corner."],
            ["Ctrl + Alt + K", "Find a tab, file, project, object or tool."],
            ["Ctrl + Shift + 1 – 6", "Switch corners from the island and resume the other workspace."],
            ["Ctrl + L", "Open the browser address bar."],
            ["Ctrl + K", "Open Workbench in this project."],
            ["Ctrl + J", "Open Codex from the island."]
        ]
    },
    {
        "name": "Media", "badge": "radio", "icon": "tv", "title": "Play your collection",
        "tip": "Hold a tape and click a TV, or put a record in the stereo. A wall cinema can show either a photo or a video.",
        "action": ["View album", "album"],
        "also": ["Now playing", "media"],
        "extra": ["Cove Radio", "tuner"],
        "keys": [
            ["Space / K", "Play or pause."],
            ["J / L", "Jump back or forward ten seconds."],
            ["Up / Down", "Adjust volume. Press M to mute."],
            ["Q", "Browse the collection and queue recordings."],
            ["B / N", "Play the previous or next recording."],
            ["P / C", "Float a movie or choose captions."],
            ["Ctrl + Shift + X", "Pause and crop a still from the film."],
            ["Cove Radio", "Take a record or make a print for a frame."]
        ]
    },
    {
        "name": "Travel", "badge": "travel", "icon": "windmill", "title": "Find a place to settle",
        "tip": "Each island keeps its landscape and buildings. Your pockets, projects and apps travel with you.",
        "action": ["Open map", "islands"],
        "also": ["New island", "region_form"],
        "keys": [
            ["T", "See all your islands and choose a destination."],
            ["Map pin", "Walk to nearby pins or fly to distant ones."],
            ["Go inside", "Select a house or shop on the map to enter it."],
            ["Build here", "Start building at the selected spot."],
            ["New island", "Choose a landscape and a starting layout."],
            ["Open meadow", "Start with clear land for your own design."],
            ["B → Garden", "Choose Stream or Meadow outdoors. Drag to paint."],
            ["Shift + drag", "Paint a rectangle with the selected brush."]
        ]
    },
    {
        "name": "Patterns", "badge": "style", "icon": "garden_flag", "title": "Draw a personal crest",
        "tip": "In Outfits → Patterns, draw from scratch or choose Photo. A single design can become a rug, flag or sign.",
        "action": ["Pattern Studio", "patterns"],
        "also": ["View album", "album"],
        "keys": [
            ["B / G", "Brush individual stitches or fill an area."],
            ["E / I", "Erase or sample a colour from the cloth."],
            ["X / Y", "Mirror your strokes across either axis."],
            ["Double-click", "Mix a thread colour or reset the model view."],
            ["R / H", "Turn the pattern or toggle the grid."],
            ["Ctrl + S", "Keep this version in your library."],
            ["Place", "Set down a copy. Apply updates an existing piece."]
        ]
    },
    {
        "name": "Saves", "badge": "settings", "icon": "case", "title": "Keep a copy you can find",
        "tip": "Your island saves automatically. Save open documents and unfinished designs before quitting.",
        "action": ["Find a file", "search", {"category": "Files"}],
        "also": ["Open pockets", "bag"],
        "keys": [
            ["Ctrl + Z / Y", "Undo or redo a move in Builder."],
            ["F", "Inspect an island text, code or CSV file."],
            ["Version history", "Select an earlier save to preview its contents."],
            ["Copy to pockets", "Recover a separate copy. Keep the current file."],
            ["Export a copy", "Save an island file to your computer."],
            ["Export ZIP", "Back up a drive or container as an archive."],
            ["Open ZIP", "Bring copies back into a container or Pockets."]
        ]
    },
    {
        "name": "Browser", "badge": "browser", "icon": "link", "title": "Keep a page beside you",
        "tip": "Press Ctrl + L to browse. Esc goes to the focused site. The browser menu can save a page as a PDF or a web compass.",
        "action": ["Open browser", "browser", {"address": true}],
        "also": ["See open tabs", "browser", {"panel": "tabs"}],
        "keys": [
            ["Ctrl + T / W", "Open a new tab or close the current tab."],
            ["Ctrl + Shift + T", "Reopen a closed tab."],
            ["Ctrl + Shift + A", "Find open tabs across your work corners."],
            ["Ctrl + F", "Find text on the page."],
            ["Ctrl + Shift + P", "Float the current page above the island."],
            ["Ctrl + Shift + S", "Compare two open tabs side by side."],
            ["Ctrl + Shift + X", "Crop a page photo to frame or pin to your board."],
            ["Ctrl + Shift + Q", "Return to the island with your tabs intact."]
        ]
    },
    {
        "name": "Web tools", "badge": "find", "icon": "shelf", "title": "Bookmarks and file sharing",
        "tip": "In Pockets, inspect a file and choose Use on a website. The browser opens with that file selected in the tray.",
        "action": ["File tray", "browser", {"panel": "tray"}],
        "also": ["Downloads", "browser", {"panel": "downloads"}],
        "extra": ["Favorites", "browser", {"panel": "favorites"}],
        "keys": [
            ["Ctrl + D", "Bookmark the page. Ctrl + Shift + B toggles the bar."],
            ["Ctrl + Shift + O", "Browse and organize your favorites."],
            ["Ctrl + J", "Check downloads and see where each file landed."],
            ["Ctrl + Shift + U", "Toggle File tray. Pick up to 32 files across islands."],
            ["Green handle", "Drag from here onto the site’s upload area."],
            ["Copy files", "Paste with Ctrl + V on sites that accept files."],
            ["Copy path", "Paste into File name in the Windows file picker."]
        ]
    },
    {
        "name": "Workbench", "badge": "editor", "icon": "keyboard", "title": "Read and edit side by side",
        "tip": "Markdown preview shows HTML as text. It never runs code, follows links or fetches images.",
        "action": ["Open Workbench", "editor"],
        "also": ["Split with web", "browser", {"paired": true}],
        "keys": [
            ["Ctrl + P", "Find a project file by name or path."],
            ["Ctrl + Enter", "Open the file picker’s selection beside your work."],
            ["Ctrl + \\", "Split the editor. Repeat to keep the focused view."],
            ["Ctrl + Shift + V", "Preview the current Markdown document."],
            ["F6", "Move between the two panes."],
            ["Ctrl + S", "Save changes to the open file."],
            ["Ctrl + Shift + Q", "Return to the island. Open tabs stay in memory."]
        ]
    },
    {
        "name": "Transfers", "badge": "transfers", "icon": "nas", "title": "Copy between desk and disk",
        "tip": "Open Project files on a computer. Copy to Pockets or an inserted USB drive. Existing project files stay intact.",
        "action": ["Project drawer", "drawer"],
        "also": ["Work corners", "projects"],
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
        "name": "Desk keys", "badge": "keypad", "icon": "keypad", "title": "Give a key a job",
        "tip": "Each corner has nine shortcuts. Paired keyboards and pads share the same colours, icons and actions.",
        "action": ["Open desk keys", "keypad"],
        "also": ["Edit layout", "keypad", {"edit": true}],
        "extra": ["Steps & keys", "sound_detail"],
        "keys": [
            ["Alt + 0", "Show the active layout from the island."],
            ["Alt + 1 – 9", "Use a key directly. On the pad, press 1 – 9."],
            ["Edit keys", "Pick a cap and choose Change for a new action."],
            ["Web set", "Open up to four pages, optionally beside code."],
            ["Saved item", "Follow a file even when it moves into a case."],
            ["Drag / Swap", "Exchange two keys. Rename and recolour each cap."],
            ["Ctrl + S", "Save this layout before leaving the game."],
            ["Steps & keys", "Try four typing sounds for this corner’s editor."]
        ]
    },
    {
        "name": "Codex", "badge": "agent", "icon": "otter", "title": "Review before you send",
        "tip": "Your corner sets the project. Opening a chat or using a Draft key leaves the message unsent until you choose Send.",
        "action": ["Open Codex", "codex"],
        "also": ["Work corners", "projects"],
        "extra": ["T3 Code", "t3"],
        "keys": [
            ["Ctrl + T", "Use your installed T3 Code window at this desk."],
            ["Ctrl + J", "Open Pip’s separate Codex conversations."],
            ["Click Pip / E", "Meet a working otter to open its conversation."],
            ["+ attachment", "Choose island files to include with your request."],
            ["Read only", "Keep project edits off while you ask questions."],
            ["Can edit project", "Allow real changes for one turn."],
            ["Ctrl + Enter", "Send the message and attachments to Codex."],
            ["Activity", "See recent steps. Answer now or choose Later."]
        ]
    },
    {
        "name": "Pinboard", "badge": "board", "icon": "board", "title": "Gather your references",
        "tip": "Select a passage in the browser and choose Pin to research board from the menu. The source travels with your quote.",
        "action": ["Research board", "board"],
        "also": ["Open browser", "browser", {"address": true}],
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
        "name": "Workshop", "badge": "devices", "icon": "printer", "title": "Make an inbox that sorts",
        "tip": "Place a sorter from Studio, then choose Receive here for this corner. Connect each file type to its destination.",
        "action": ["Place a sorter", "build", {"kind": "sorter"}],
        "also": ["Find devices", "search", {"category": "Devices"}],
        "keys": [
            ["Connect", "Link a file type to a case, drive or device."],
            ["Sort tray", "Move the waiting files along your routes."],
            ["Sort on arrival", "Route new files as they come in."],
            ["Photo printer", "Choose a photograph and make a new print."],
            ["3D model", "Open a model to rotate it and check dimensions."],
            ["3D printer", "Pair a printer to view its job and temperatures."],
            ["Back up", "Use a NAS to save a new ZIP in a chosen folder."]
        ]
    },
    {
        "name": "PC apps", "badge": "desktop_browser", "icon": "computer", "title": "Bring a window to your desk",
        "tip": "Choose an app on your phone or computer, then pick a window. Your tabs, conversations and accounts stay in the Windows app.",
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
            ["Browser", "Use island tabs, bookmarks and web compasses."],
            ["WeChat", "Pick your WeChat window to continue a chat."],
            ["Open first", "Pin a favourite app on a particular computer."],
            ["Computer menu", "Right-click the computer to change its shortcut."],
            ["Ctrl + Space", "Resume the last workspace in this corner."],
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
    "Work": {
        "name":"Corners", "badge":"work", "icon":"computer", "title":"One corner for each project",
        "tip":"A corner holds a folder, board and Pip chats. You can start without a desk. Each computer keeps separate app profiles and a layout.",
        "action":["Work corners","projects"], "also":["Quick find","quick_find"],
        "keys":[
            ["M","Open Settings on a corner for keys and Pip preferences."],
            ["Computer","Pick a desk or use the portable profile."],
            ["Set up apps","Choose apps and a layout for this corner."],
            ["Open set","Start missing apps and reuse open ones."],
            ["Ctrl + 1–6","Switch corners on the island."],
            ["Ctrl + Shift + 1–6","Resume a corner from the island."],
            ["Ctrl + Space","Resume the current corner from the island."],
            ["Put away","Tidy your list while apps keep running."],
            ["Build workstation","Add another computer to this project."],
            ["Ctrl + Alt + K","Find a window or chat across all corners."]
        ]
    },
    "Browser": {
        "name":"Browsers", "badge":"browser", "icon":"link", "title":"Choose a browser for each desk",
        "tip":"Choose Firefox or Google Chrome in All apps. Set a browser for links on each desk. Tabs share a login, new windows have separate profiles.",
        "action":["Browser","browser"], "also":["All apps","app_library"],
        "keys":[
            ["Ctrl + L","On the island, resume your chosen browser."],
            ["Ctrl + L","In either browser, select the address bar."],
            ["Ctrl + T","Open a tab in the same profile."],
            ["Ctrl + D","Bookmark this page in your browser."],
            ["Ctrl + Alt + K","Find a browser by name, title or desk."],
            ["Ctrl + Alt + A","Search installed apps or add a shortcut."],
            ["F8","Choose Personal apps for your original login."],
            ["−","Keep the browser in the dock."],
            ["Esc","Return to the island. The browser stays open."]
        ]
    },
    "Web tools": {
        "name":"Quick find","badge":"find","icon":"shelf","title":"Find work across your island",
        "tip":"Search window titles and Pip chat names. Type a few words together, like “research firefox minimized”. Use the pencil to name a window.",
        "action":["Quick find","quick_find"],"also":["Chats","quick_find",{"filter":"Chats"}],
        "keys":[
            ["Ctrl + Alt + K","Open from the island or a running app."],
            ["Windows","Find apps by desk, name or status."],
            ["Chats","Find Pip chats and coding agent windows."],
            ["Recent","Reopen an app profile after it closed."],
            ["Detached","Reattach an app that has no screen."],
            ["Tab","Cycle filters. Add Shift to go back."],
            ["↑ / ↓","Select a result."],
            ["Enter","Open the highlighted match."],
            ["Ctrl + Enter","Visit the object when a location appears."],
            ["Esc","Return to the app you were using."]
        ]
    },
    "Workbench": {
        "name":"Project files","badge":"editor","icon":"keyboard","title":"Work in the linked folder",
        "tip":"All corners share Linux permissions. Files opened in Mousepad are originals. Copy a file into Pockets to keep a separate version.",
        "action":["Project files","drawer"],"also":["Mousepad","editor"],
        "keys":[
            ["M","Choose a corner and open Files."],
            ["Browse","Choose the folder for a new or existing corner."],
            ["Mousepad","Select a text file to edit the original."],
            ["Ctrl + S","Save in Mousepad before leaving the game."],
            ["Ctrl + K","Open Mousepad from the island."],
            ["Ctrl + T","Open T3 Code from the island."],
            ["Terminal","Start a shell in this corner’s folder."],
            ["F8","Open Codex CLI, Claude Code or OpenCode on this desk."]
        ]
    },
    "Codex": {
        "name":"Pip chats","badge":"agent","icon":"otter","title":"Meet your working otters",
        "tip":"Pip starts read-only. Each corner can run one Pip task at a time. A worker with a question comes to find you. Choose Later for a quiet minute.",
        "action":["Pip chat","codex"],"also":["Pip tasks","codex_tasks"],
        "keys":[
            ["Ctrl + J","Open Pip in the current corner on the island."],
            ["Chats","Pick a conversation or start a new one."],
            ["Ctrl + Enter","Send the reviewed prompt and attachments."],
            ["Click otter / E","Open the worker’s own chat or app."],
            ["Activity","See Pip’s recent steps while work is running."],
            ["Answer","Reply to a live question on the same task."],
            ["Ctrl + Alt + K","Search for “waiting” across corners."],
            ["Pip in the dock","Find running jobs and new replies."]
        ]
    }
}

static func _topic(app, chapter: int) -> Dictionary:
    var item: Dictionary = CHAPTERS[chapter]
    var topic: Dictionary = (LINUX_TOPICS.get(item.name,item) if app.feeds.nested else item).duplicate(true)
    var model = app.monitors.workspace.keys.bindings if app.feeds.nested else null
    if model and item.name == "PC apps":
        topic.tip = "Super uses %s. Set your default in Settings → Window defaults or change these keys in Settings → Keyboard shortcuts." % model.PREFIXES[model.prefix]
        topic.keys = []
        topic.keys.append(["Esc","Send Escape to the focused app."])
        for id in ["launcher","app_library","keys","layout","split","float","minimize","focus","next","back","desktop_screens","desktop_stats","desktop_fullscreen"]:
            if model.bindings[id]: topic.keys.append([model.label(model.bindings[id]),model.rows[id].title])
    for contribution in app.plugins.call_hook(&"guide_keys",[item.name]):
        if not contribution is Array or contribution.is_empty(): continue
        var rows: Array = [contribution] if contribution[0] is String else contribution
        for entry: Array in rows:
            if entry.size() == 2: topic.keys.insert(maxi(0, topic.keys.size() - 1), entry)
    if not model: return topic
    var ids := {"Ctrl + Alt + K":"quick_find", "Ctrl + Alt + A":"all_apps", "Ctrl + F8":"cycle",
        "F8":"screens","F9":"stats","Ctrl + Space":"resume","Ctrl + J":"codex"}
    if item.name == "Explore":
        ids.merge({"Tab":"phone"})
        topic.keys[2][1] = "Reset your view."
        topic.keys[3][0] = "Click / " + model.hint("interact")
        topic.keys[4][0] = "Right click / " + model.hint("inspect")
    if item.name != "PC apps":
        for entry in topic.keys:
            if ids.has(entry[0]): entry[0] = model.label(model.bindings[ids[entry[0]]])
    return topic

const INDEX_SIZE := 8
const TONES := [
    &"guide.banner_explore", &"guide.banner_files", &"guide.banner_build",
    &"guide.banner_work", &"guide.banner_media", &"guide.banner_travel",
    &"guide.banner_patterns", &"guide.banner_saves", &"guide.banner_browser",
    &"guide.banner_web_tools", &"guide.banner_workbench", &"guide.banner_transfers",
    &"guide.banner_desk_keys", &"guide.banner_codex", &"guide.banner_pinboard",
    &"guide.banner_workshop", &"guide.banner_pc_apps",
]


static func draw(app, body: VBoxContainer, chapter: int, change: Callable) -> void:
    var info: Dictionary = _topic(app,chapter)
    # The existing options page supplies the title, Skipper and back button.
    # Keep every topic and every key visible together on the 1600×960 canvas.
    var sheet := body.get_parent() as PanelContainer
    sheet.custom_minimum_size = Vector2(1232, 756)
    var row := U.row(body, U.LG)
    U.stretch(row, true)
    var index := U.sheet(row, &"guide.index_background", U.R_GROUP, U.GAP, U.MD)
    index.name = "GuideIndex"
    var inside := U.row(index, U.SM)
    for column in 2:
        _column(app, inside, column, chapter, change)
    var page := U.sheet(row, U.WHITE, U.R_GROUP, U.LG, U.LG)
    U.stretch(page, true)
    page.name = "GuidePage"
    var content := U.col(page, U.SNUG)
    var banner := U.row(U.sheet(content, TONES[chapter], U.R_CARD, U.MD, U.GAP), U.LG)
    U.texture(banner, Art.preview(CHAPTERS, info.icon), 110, 102)
    var copy := U.col(banner, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    U.txt(copy, info.title, U.HEADING, U.DARK, U.HEAVY).name = "GuideTitle"
    U.wrap(U.txt(copy, info.tip, U.BODY, U.DARK, U.REGULAR)).name = "GuideTip"
    for i in info.keys.size():
        _entry(content, info.keys[i], i)
    _footer(app, body, chapter, change)


static func _column(app, parent: Control, column: int, chapter: int, change: Callable) -> void:
    var nav := U.col(parent, U.SNUG)
    U.min_width(nav, U.WIDE)
    U.stretch(nav, true)
    var heading := U.row(nav, U.SM, BoxContainer.ALIGNMENT_CENTER)
    U.glyph(heading, "sun" if column == 0 else "laptop", U.ICON_MD, U.PINE)
    U.txt(heading, "Island life" if column == 0 else "At your desk", U.BODY, U.PINE, U.HEAVY)
    U.gap(nav, 0, U.HAIR)
    for i in range(column * INDEX_SIZE, INDEX_SIZE if column == 0 else CHAPTERS.size()):
        var topic: Dictionary = _topic(app,i)
        var active := chapter == i
        var button := U.button(nav, topic.name, change.bind(i), U.PINE if active else U.CLEAR,
            U.WHITE if active else U.INK, "", U.LARGE)
        U.bind_appearance(button,^"icon",app.ui.badge.bind(topic.badge))
        button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        button.name = "Chapter" + str(i)
        button.accessibility_name = topic.name + ". " + topic.title
        button.tooltip_text = topic.title
        button.size_flags_vertical = U.H
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        U.icon_width(button, U.ICON_XL)
        U.separation(button, U.GAP, &"h_separation")
        button.add_theme_font_override("font", U.font(U.HEAVY if active else U.STRONG))


static func _entry(parent: Control, parts: Array, index: int) -> void:
    var row := U.row(parent)
    row.size_flags_vertical = U.H
    row.name = "GuideRow" + str(index)
    var pad := U.center(row)
    U.min_width(pad, U.WIDE)
    var chip := U.sheet(pad,&"guide.key_background",U.R_SMALL,U.GAP,U.XS)
    var base: StyleBoxFlat = chip.get_theme_stylebox("panel")
    U.bind_color(base,^"border_color",&"guide.key_border","border")
    for side in ["top","left","right"]:
        U.bind_appearance(base,NodePath("border_width_" + side),U.px.bind(U.RULE))
    U.bind_appearance(base,^"border_width_bottom",U.px.bind(U.SELECT))
    U.min_width(chip, U.TOOL)
    U.txt(chip, parts[0], U.BODY, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.wrap(U.txt(row, parts[1], U.BODY, U.INK, U.REGULAR))


static func _jump(app, row: Control, recipe: Array, id: String) -> void:
    var primary := id == "GuideAction"
    var args: Dictionary = recipe[2].duplicate(true) if recipe.size() > 2 else {}
    var button := U.button(row, recipe[0], app.open.bind(recipe[1], args),
        U.PINE if primary else U.MINT, U.WHITE if primary else U.PINE,
        "forward" if primary else "", U.LARGE)
    button.name = id


static func _footer(app, body: Control, chapter: int, change: Callable) -> void:
    var info: Dictionary = _topic(app,chapter)
    var footer := U.row(body, U.GAP)
    U.round_btn(footer, "left", "Previous topic", change.bind(chapter - 1), U.ACTION, U.FOG).name = "GuidePrevious"
    var page := U.txt(footer, "%d / %d" % [chapter + 1, CHAPTERS.size()], U.BODY, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.min_width(page, U.ROW_SM)
    U.round_btn(footer, "right", "Next topic", change.bind(chapter + 1), U.ACTION, U.FOG).name = "GuideNext"
    U.gap(footer, U.XXS)
    U.txt(footer, "Left / Right to browse", U.SMALL, U.SOFT, U.REGULAR)
    U.gap(footer)
    U.key(footer, "F1", U.WHITE, U.DARK)
    U.txt(footer, "Guide on the island", U.SMALL, U.SOFT, U.REGULAR)
    U.gap(footer)
    if info.has("extra"):
        _jump(app, footer, info.extra, "GuideExtra")
    _jump(app, footer, info.also, "GuideAlternative")
    _jump(app, footer, info.action, "GuideAction")
