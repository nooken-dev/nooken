extends RefCounted
## Installed-app catalog replies for the disposable desktop and Web guide.

const EXTRA_APPS := [
    ["atlas-maps.desktop", "Atlas Maps", "cartography navigation maps gpx", preload("res://assets/badges/dock_island.svg")],
    ["beacon-calendar.desktop", "Beacon Calendar", "calendar agenda appointments", preload("res://assets/badges/style.svg")],
    ["cedar-notes.desktop", "Cedar Notes", "writing markdown notebook notes", preload("res://assets/badges/editor.svg")],
    ["dockside-mail.desktop", "Dockside Mail", "email calendar inbox mail", preload("res://assets/badges/phone.svg")],
    ["harbor-sketch.desktop", "Harbor Sketch", "graphics illustrations drawing vector", preload("res://assets/badges/board.svg")],
    ["papertrail.desktop", "Papertrail PDF", "documents pdf annotations reader", preload("res://assets/badges/drawer.svg")],
    ["reed-player.desktop", "Reed Player", "music audio recordings player", preload("res://assets/badges/radio.svg")],
    ["shoreline-images.desktop", "Shoreline Images", "photos pictures images editor", preload("res://assets/badges/camera.svg")],
    ["tidepool-sheets.desktop", "Tidepool Sheets", "spreadsheet csv data charts", preload("res://assets/badges/keypad.svg")],
    ["workbench-cad.desktop", "Workbench CAD", "3d modeling CAD drafting", preload("res://assets/badges/build.svg")],
]

static var _catalog: Array[Dictionary] = []


static func respond(action: String, _slot: int, known: String, shortcuts: Array = [], revision := 1) -> Variant:
    match action:
        "catalog", "catalog_poll":
            var reply := {"pending":false, "revision":revision}
            if known != str(revision):
                reply.apps = _apps() + shortcuts
                reply.icons = {}
                reply.stock = ["firefox","t3","codex","opencode","claude","calculator","editor","terminal","animation","pdf"]
                reply.default_browser = "firefox"
            return reply
        "launch":
            return {"error":L10n.text("Opening an app requires the native player.")}
    return null


static func _apps() -> Array[Dictionary]:
    if not _catalog.is_empty(): return _catalog
    _catalog = [
        {"kind":"chrome", "name":"Google Chrome", "terms":"browser web"},
        {"kind":"nautilus", "name":"Files", "terms":"file manager", "file_manager":true},
    ]
    for entry in EXTRA_APPS:
        var icon: Image = entry[3].get_image()
        icon.resize(64, 64, Image.INTERPOLATE_LANCZOS)
        _catalog.append({"kind":"xdg-" + String(entry[0]).sha256_text().left(32),
            "name":entry[1], "terms":entry[2], "icon":Marshalls.raw_to_base64(icon.save_png_to_buffer())})
    return _catalog
