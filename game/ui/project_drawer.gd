extends Node
## Flat project trays. All disk enumeration and byte transfers run through
## the native jobs queue. The UI holds displayed metadata and selections.
const U = preload("res://ui/paint.gd")
const Layout = preload("res://ui/menu_layout.gd")
const Tray = preload("res://ui/project_drawer/art.gd")
const Courier = preload("res://ui/project_drawer/transfer.gd")
const COUNT := 12
const MAX_PICK := 256
const SURFACE := &"project_drawer.surface"
const HONEY := &"project_drawer.honey"
const COCOA := &"project_drawer.cocoa"
const CATEGORIES := {
    "All": [], "Photos": ["photo"], "Video & audio": ["tape", "disc"],
    "Documents": ["paper", "pdf", "mail", "sheet"], "Code": ["code"], "3D": ["model"], "Other": ["archive"]
}

var app
var db
var courier := Courier.new()
var timer := Timer.new()
var corner := ""
var project := ""
var project_name := ""
var requested_drive := ""
var holder := "bag"
var importing := true
var category := "All"
var usb_only := false
var folder := ""
var large_first := false
var serial := 0
var fetch_job := 0
var loading := false
var previews: Dictionary = {}
var preview_job := 0
var preview_token := 0
var preview_queue: Array = []
var missed := 0
var limited := false
var truncated := false
var skipped := 0
var fetch_error := ""
var records: Array = []
var matches: Array = []
var choices := [{}, {}]
var page := 0
var focus_index := 0
var controls: Dictionary = {}
var cards: Dictionary = {}
var modal: Control
var modal_kind := ""
var progress_ui: Dictionary = {}
# A single background transfer can outlive the drawer. Its filenames and
# receipt belong to the originating corner, even if two share a folder.
var copying_corner := ""
var receipts: Dictionary = {}

func setup(controller) -> void:
    app = controller
    db = app.db
    app.pages["drawer"] = open_drawer
    app.screen_change.connect(_leave)
    courier.setup(app)
    courier.updated.connect(_progress)
    courier.finished.connect(_finished)
    timer.one_shot = true
    timer.timeout.connect(_search)
    add_child(timer)
    set_process_input(false)

func busy() -> bool:
    return courier.active

func _current_project() -> bool:
    return db.active == corner and db.project().path == project

func _our_transfer() -> bool:
    return busy() and copying_corner == corner and courier.project == project and _current_project()

func _leave(previous: String, _next: String) -> void:
    if previous != "drawer":
        return
    _cancel_scan()
    modal = null
    modal_kind = ""
    progress_ui.clear()
    controls.clear()
    cards.clear()
    set_process_input(false)

func _cancel_scan() -> void:
    timer.stop()
    _stop_previews()
    previews = {}
    serial += 1
    if fetch_job:
        app.service.cancel(fetch_job)
    fetch_job = 0
    loading = false

func _drives() -> Array[String]:
    var drives: Array[String] = []
    if db.objects.get(requested_drive, {}).get("kind") == "usb":
        drives.append(requested_drive)
    for item: Dictionary in db.objects.values():
        if item.kind != "usb" or item.id in drives:
            continue
        var parent: Dictionary = db.objects.get(item.holder, {})
        if parent.get("kind") == "computer" and parent.get("project", db.active) == db.active:
            drives.append(item.id)
    return drives

func _picked() -> Dictionary:
    return choices[0 if importing else 1]

func open_drawer(params: Dictionary) -> void:
    _cancel_scan()
    corner = db.active
    project = db.project().path
    project_name = db.project().name
    requested_drive = params.get("id", "")
    holder = requested_drive if db.objects.get(requested_drive, {}).get("kind") == "usb" else "bag"
    importing = holder == "bag" or db.inside(holder).is_empty()
    if params.has("from_island"):
        importing = not params.from_island
    usb_only = not importing and holder != "bag"
    choices = [{}, {}]
    folder = ""
    large_first = false
    category = "All"
    controls = {}
    modal = null
    modal_kind = ""
    app.ui.dim(0.42)
    var column := Tray.shell(app.ui.overlay)
    _header(column)
    var body := U.row(column, U.LG)
    U.stretch(body, true)
    var tray := U.col(body)
    U.stretch(tray, true)
    _toolbar(tray)
    var well := U.sheet(tray, SURFACE, U.R_GROUP, U.MD, U.MD)
    well.add_theme_stylebox_override("panel", U.plate(SURFACE, U.R_GROUP, U.MD, U.MD, 0, &"project_drawer.open_drawer_panel", U.FOCUS))
    U.stretch(well, true)
    well.gui_input.connect(_wheel)
    controls.well = well
    _pager(tray)
    var right := U.sheet(body, &"project_drawer.open_drawer_panel_2", U.R_GROUP, U.LG, U.LG)
    U.min_width(right, U.LIMIT)
    controls.detail = U.col(right)
    _mode()
    set_process_input(true)
    if _our_transfer():
        _progress_card()
    elif receipts.has(corner):
        var result: Dictionary = receipts[corner]
        receipts.erase(corner)
        if result.project == project:
            _receipt(result)

func _display_path() -> String:
    return db.native._linux(project) if preload("res://desktop/platform.gd").hosted() else project

func _editor_name() -> String:
    return "Mousepad" if app.feeds.nested else "the text editor"

func _header(column: Control) -> void:
    var bar := U.row(column)
    if app.trail:
        U.round_btn(bar, "back", L10n.text("Back"), app.back, U.ACTION)
    U.texture(bar, app.ui.badge("drawer"), 72)
    var label := U.col(bar, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(label)
    U.txt(label, L10n.text("Project drawer"), U.DISPLAY, U.DARK, U.HEAVY)
    var where := U.row(label, U.GAP)
    U.txt(where, Tray.clipped(project_name, 35), U.BODY, U.PINE, U.HEAVY)
    var path := _display_path()
    var path_label := U.trim(U.txt(where, path.replace("\\", "/"), U.SMALL, U.SOFT, U.REGULAR))
    path_label.tooltip_text = Tray.tooltip(path)
    path_label.mouse_filter = Control.MOUSE_FILTER_PASS
    if app.work_corners():
        U.button(bar, L10n.text("Work corners"), app.open.bind("projects"), U.FOG, U.INK, "work")
    var on_desktop: bool = app.args.has("return_window") or app.args.has("return_launcher") or app.args.has("return_picker")
    U.round_btn(bar, "close", L10n.text("Close drawer"), app.back if on_desktop else app.close_all, U.ACTION)

func _toolbar(parent: Control) -> void:
    var row := U.row(parent, U.SM)
    controls.inward = U.button(row, L10n.text("Project files"), _switch.bind(true), U.FACE, U.INK, "folder", U.LARGE)
    controls.outward = U.button(row, L10n.text("Island files"), _switch.bind(false), U.FACE, U.INK, "home", U.LARGE)
    controls.inward.name = "DrawerProjectFiles"
    controls.outward.name = "DrawerIslandFiles"
    var search := U.input(row, L10n.text("Find a file or path"))
    search.name = "DrawerSearch"
    search.accessibility_name = L10n.text("Search files")
    search.max_length = 200
    search.text_changed.connect(_search_changed)
    search.text_submitted.connect(_first)
    search.tooltip_text = L10n.text("Find by file name or location    Ctrl + F")
    controls.search = search
    U.round_btn(row, "reload", L10n.text("Refresh files    F5"), _refresh, U.LARGE)
    var chips := Layout.flow(parent, U.SNUG)
    controls.chips = {}
    for key in CATEGORIES:
        controls.chips[key] = U.button(chips, key, _category.bind(key), U.FOG, U.INK, "", U.COMPACT)
    controls.pictures = U.button(chips, L10n.text("Preview photos"), _preview, U.FOG, U.PINE, "eye", U.COMPACT)
    controls.pictures.tooltip_text = L10n.text("Read only this tray’s photos for small previews")
    controls.usb_only = U.button(chips, L10n.text("On USB"), _on_drive, U.FOG, U.INK, "", U.COMPACT)
    controls.usb_only.tooltip_text = L10n.text("Show only files stored on the selected drive")

func _pager(parent: Control) -> void:
    var row := U.row(parent, U.GAP)
    controls.total = U.trim(U.txt(row, "", U.SMALL, U.SOFT, U.HEAVY))
    controls.order = U.button(row, L10n.text("Name"), _order, U.FOG, U.DARK, "down", U.TOOL)
    controls.order.tooltip_text = L10n.text("Switch between name and largest file first")
    controls.pick = U.button(row, L10n.text("Select page"), _select_page, U.FOG, U.DARK, "check", U.TOOL)
    U.gap(row, U.XS)
    controls.previous = U.round_btn(row, "left", L10n.text("Previous page"), _turn.bind(-1), U.TOOL)
    controls.range = U.txt(row, "1 / 1", U.SMALL, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.min_width(controls.range, U.SHORT)
    controls.next = U.round_btn(row, "right", L10n.text("Next page"), _turn.bind(1), U.TOOL)

func _switch(inward: bool) -> void:
    if inward == importing or _our_transfer():
        return
    importing = inward
    category = "All"
    usb_only = not importing and holder != "bag" and not db.inside(holder).is_empty()
    controls.search.text = ""
    _mode()

func _mode() -> void:
    U.set_choice(controls.inward, importing, false)
    U.set_choice(controls.outward, not importing, false)
    controls.search.placeholder_text = L10n.text("Find a file or path") if importing else L10n.text("Find a file or place")
    controls.usb_only.visible = not importing and holder != "bag"
    _detail()
    _fetch()

func _detail() -> void:
    var column: VBoxContainer = controls.detail
    U.clear(column)
    U.txt(column, L10n.text("Copy to") if importing else L10n.text("Export to"), U.BODY, U.INK, U.HEAVY)
    var target := U.row(U.sheet(column, U.WHITE, U.R_CONTROL, U.MD, U.SNUG), U.GAP)
    var art: Texture2D = app.ui.badge("bag") if importing else app.ui.badge("work")
    if importing and holder != "bag":
        art = U.Art.icon("usb", int(db.objects.get(holder, {}).get("style", 0)))
    U.texture(target, art, U.BADGE)
    var labels := U.col(target, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(labels)
    var destination: String = db.title(holder) if importing else project_name
    U.trim(U.txt(labels, destination, U.LEAD, U.DARK, U.HEAVY)).tooltip_text = Tray.tooltip(destination)
    var help := L10n.text("Project folder")
    if importing:
        help = L10n.text("%s free slots") % courier.room(holder)
    U.trim(U.txt(labels, help, U.SMALL, U.SOFT, U.REGULAR))
    if importing:
        if _drives():
            U.round_btn(target, "down", L10n.text("Change destination"), _choose_drive, U.TOOL, U.MINT, U.PINE)
        U.wrap(U.txt(column, L10n.text("Keep the originals in your project. Each copy becomes a separate island item."), U.SMALL, U.SOFT, U.REGULAR))
    else:
        controls.folder = U.input(column, L10n.text("Project root"), folder, U.ACTION)
        controls.folder.accessibility_name = L10n.text("Project subfolder")
        controls.folder.max_length = 325
        controls.folder.tooltip_text = L10n.text("Optional subfolder, such as Artwork/Prints")
        controls.folder.text_changed.connect(func(text: String): folder = text)
        U.wrap(U.txt(column, L10n.text("Optional subfolder. New folders are created when you export."), U.SMALL, U.SOFT, U.REGULAR))
    var line := U.row(column, U.SM)
    controls.selected = U.trim(U.txt(line, "", U.BODY, U.INK, U.HEAVY))
    controls.clear_button = U.button(line, L10n.text("Clear"), _clear, U.FOG, U.PINE, "", U.DENSE)
    var center := U.sheet(column, &"project_drawer.detail_panel", U.R_CONTROL, U.SM, U.SM)
    U.stretch(center, true)
    controls.preview = center
    controls.note = U.wrap(U.txt(column, "", U.SMALL, U.SOFT, U.REGULAR))
    if app.feeds.nested:
        controls.edit = U.button(column, L10n.text("Open in Mousepad"), _edit_original, U.SEA, U.PINE, "editor", U.TOOL)
        controls.edit.name = "EditOriginal"
        controls.edit.tooltip_text = L10n.text("Edit this file in its project folder. Saving changes the original.")
    controls.pin = U.button(column, L10n.text("Make source pin"), _review_pins, U.MINT, U.PINE, "pin", U.TOOL)
    controls.pin.name = "ReviewSourcePins"
    controls.pin.tooltip_text = L10n.text("Open these files in %s. Saving edits the originals.") % _editor_name()
    controls.go = U.button(column, "", _review, U.PINE, U.WHITE, "", U.HERO, U.MD, U.R_CARD, U.BODY)
    controls.go.expand_icon = false
    controls.go.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
    U.stretch(controls.go)
    _summary()

func _summary() -> void:
    var picked := _picked()
    var total := 0
    var column: PanelContainer = controls.preview
    U.clear(column)
    if picked:
        var scroll := U.scroll(column)
        var list := U.col(scroll, U.HAIR)
        U.stretch(list)
        for entry: Dictionary in picked.values():
            total += int(entry.bytes)
            var row := U.row(list, U.SNUG)
            var icon: Texture2D = previews.get(entry.key, U.Art.icon(entry.kind))
            if entry.has("id") and db.objects.has(entry.id):
                icon = U.Art.item(db, db.objects[entry.id])
            U.texture(row, icon, U.ICON_FEATURE)
            var title := U.trim(U.txt(row, entry.filename, U.SMALL, U.DARK))
            title.tooltip_text = Tray.tooltip(entry.filename + "\n" + entry.place)
            title.mouse_filter = Control.MOUSE_FILTER_PASS
            U.round_btn(row, "close", L10n.text("Remove ") + Tray.clipped(entry.filename, 35), _toggle.bind(entry), U.MINI, U.CLEAR, U.SOFT)
    else:
        var empty := U.col(U.center(column), U.XS, BoxContainer.ALIGNMENT_CENTER)
        U.texture(empty, app.ui.badge("drawer"), 88).size_flags_horizontal = U.MID
        U.txt(empty, L10n.text("Select a file to start"), U.BODY, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
        U.txt(empty, L10n.text("You can pick several at once."), U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
    controls.clear_button.visible = not picked.is_empty()
    controls.selected.text = L10n.text("%d selected") % picked.size()
    if picked:
        controls.selected.text += "   ·   " + String.humanize_size(total)
    var fits := not importing or courier.room(holder) >= picked.size()
    U.font_color(controls.note,U.SOFT if fits else COCOA)
    if not fits:
        controls.note.text = db.POCKET_FULL if holder=="bag" else L10n.text("This drive needs more space. Select fewer files or switch to Pockets.")
    elif importing:
        controls.note.text = L10n.text("Private names, hidden files and build output stay out of the drawer.")
    else:
        controls.note.text = L10n.text("Only saved versions are copied. Existing files keep their names.")
    controls.go.text = (L10n.text("Copy to Pockets") if holder == "bag" else L10n.text("Copy to USB")) if importing else L10n.text("Review export")
    U.glyph_icon(controls.go, "download" if importing else "upload", U.WHITE)
    controls.go.disabled = picked.is_empty() or not fits or busy() or loading or not fetch_error.is_empty()
    controls.pin.visible = importing and not picked.is_empty() and picked.values().all(func(entry): return entry.get("pinnable", false))
    controls.pin.disabled = controls.go.disabled
    if app.feeds.nested:
        controls.edit.visible = controls.pin.visible and picked.size() == 1
        controls.edit.disabled = loading or _our_transfer() or not fetch_error.is_empty()
    controls.pin.text = L10n.text("Make source pin") if picked.size() == 1 else L10n.text("Make %d source pins") % picked.size()
    if controls.pin.visible and fits:
        controls.note.text = L10n.text("A source pin opens the live project file. A copy is independent.")
    if busy() and not _our_transfer():
        controls.note.text = L10n.text("A transfer is running in another work corner. You can select files while you wait.")

func _refresh() -> void:
    if not _our_transfer():
        _fetch(controls.search.text if limited else "")

func _fetch(query := "") -> void:
    _cancel_scan()
    page = 0
    loading = true
    controls.go.disabled = true
    controls.pin.disabled = true
    if app.feeds.nested: controls.edit.disabled = true
    fetch_error = ""
    skipped = 0
    records = []
    matches = []
    _paint()
    if importing:
        var args := {"action": "scan", "project": project, "search": query}
        fetch_job = app.service.request("drawer", args, _received.bind(serial, query), _found.bind(serial))
    else:
        var names: Array = []
        var objects: Array = []
        for entry: Dictionary in db.objects.values():
            if entry.get("asset", "") and entry.get("filename", ""):
                names.append(entry.filename)
                objects.append(entry)
        var args := {"action": "filter", "project": project, "files": names}
        fetch_job = app.service.request("drawer", args, _received.bind(serial, "", objects))

func _found(info: Dictionary, generation: int) -> void:
    if serial == generation and app.mode == "drawer":
        controls.total.text = L10n.text("Reading names…   %s") % info.get("found", 0)

func _received(data: Dictionary, generation: int, query: String, source := []) -> void:
    if generation != serial or app.mode != "drawer":
        return
    fetch_job = 0
    loading = false
    truncated = data.get("limited", false)
    limited = truncated or not query.is_empty()
    skipped = int(data.get("skipped", 0))
    fetch_error = data.get("error", "")
    var known := {}
    if not fetch_error:
        if importing:
            for entry: Dictionary in data.entries:
                var relative: String = entry.relative
                entry.key = relative
                entry.filename = relative.get_file()
                entry.place = relative.get_base_dir() if relative.contains("/") else L10n.text("Project root")
                entry.lookup = relative.to_lower()
                entry.bytes = int(entry.bytes)
                known[entry.key] = entry
                records.append(entry)
        else:
            for index in data.eligible:
                var item: Dictionary = source[int(index)]
                if not db.objects.has(item.id):
                    continue
                var place: String = db.location(item.id)
                var label: String = db.title(item.id) + " " + place + " " + item.filename
                var row := {"id": item.id, "key": item.id, "asset": item.asset, "filename": item.filename,
                    "kind": item.kind, "place": place, "lookup": label.to_lower(), "bytes": int(item.get("bytes", 0))}
                known[row.key] = row
                records.append(row)
    var picked := _picked()
    var stale := false
    if not fetch_error:
        for key in picked.keys():
            if not known.has(key):
                if limited:
                    continue
            elif known[key].get("ticket", known[key].get("asset")) == picked[key].get("ticket", picked[key].get("asset")):
                picked[key] = known[key]
                continue
            stale = true
            picked.erase(key)
    if stale:
        app.toast(L10n.text("A selected file changed. Review the selection before copying."), "help")
    _sort_records()
    _filter()
    _summary()
    if limited and controls.search.text.strip_edges().replace("\\", "/") != query:
        timer.start(0.12)

func _sort_records() -> void:
    records.sort_custom(func(a, b):
        if large_first and a.bytes != b.bytes:
            return a.bytes > b.bytes
        var by_name: int = a.filename.naturalnocasecmp_to(b.filename)
        return by_name < 0 if by_name != 0 else a.key < b.key)

func _order() -> void:
    large_first = not large_first
    controls.order.text = L10n.text("Size") if large_first else L10n.text("Name")
    _sort_records()
    _filter()

func _search_changed(_term: String) -> void:
    if importing and limited:
        timer.start(0.20)
    elif records.size() > 2600:
        timer.start(0.07)
    else:
        _filter()

func _search() -> void:
    if app.mode != "drawer":
        return
    if importing and limited:
        _fetch(controls.search.text.strip_edges().replace("\\", "/"))
    else:
        _filter()

func _first(_word: String) -> void:
    if not timer.is_stopped():
        timer.stop()
        _search()
    if matches and not loading:
        _toggle(matches[page * COUNT])

func _category(key: String) -> void:
    category = key
    _filter()

func _on_drive() -> void:
    usb_only = not usb_only
    _filter()

func _filter() -> void:
    _stop_previews()
    previews = {}
    page = 0
    focus_index = 0
    matches = []
    var allowed: Array = CATEGORIES[category]
    var words: PackedStringArray = controls.search.text.to_lower().replace("\\", "/").split(" ", false)
    for entry: Dictionary in records:
        if allowed and entry.kind not in allowed:
            continue
        if not importing and usb_only and db.objects.get(entry.id, {}).get("holder") != holder:
            continue
        var found := true
        for word in words:
            if word not in entry.lookup:
                found = false
                break
        if found:
            matches.append(entry)
    _paint()

func _pages() -> int:
    return maxi(1, ceili(float(matches.size()) / COUNT))

func _paint() -> void:
    if app.mode != "drawer":
        return
    for key in controls.chips:
        U.set_choice(controls.chips[key], category == key, false)
    U.set_choice(controls.usb_only, usb_only, false)
    controls.total.text = L10n.plural("%d file", "%d files", matches.size()) % matches.size()
    if loading:
        controls.total.text = L10n.text("Reading file names…")
    elif truncated:
        controls.total.text = L10n.text("%d+ files   ·   Refine search") % records.size()
    elif skipped:
        controls.total.text += L10n.text("   ·   %s unavailable") % skipped
    controls.range.text = "%d / %d" % [page + 1, _pages()]
    controls.previous.disabled = page <= 0
    controls.next.disabled = page + 1 >= _pages()
    controls.pick.disabled = matches.is_empty() or loading
    controls.order.disabled = matches.size() < 2
    controls.pick.text = L10n.text("Select page")
    var area: Control = controls.well
    U.clear(area)
    controls.pictures.visible = false
    cards.clear()
    if matches.is_empty():
        _empty(area)
        return
    var grid := U.grid(area, 4)
    var chosen := _picked()
    var full := true
    for i in COUNT:
        var index := page * COUNT + i
        if index >= matches.size():
            var spacer := U.gap(grid, U.HAIR, U.TILE_LG)
            U.stretch(spacer, true)
            continue
        var record: Dictionary = matches[index]
        var selected := chosen.has(record.key)
        full = full and selected
        if importing and record.kind == "photo":
            controls.pictures.visible = true
        var tile := Tray.card(grid, db, record, selected, _toggle.bind(record), previews.get(record.key))
        tile.gui_input.connect(_wheel)
        tile.focus_entered.connect(_focus.bind(index))
        cards[record.key] = tile
    if full:
        controls.pick.text = L10n.text("Deselect page")
    controls.pictures.text = L10n.text("Stop previews") if preview_job else ("Hide previews" if previews else "Preview photos")

func _empty(area: Control) -> void:
    var body := U.col(U.center(area), U.SM, BoxContainer.ALIGNMENT_CENTER)
    U.texture(body, app.ui.badge("drawer"), 118).size_flags_horizontal = U.MID
    var title := L10n.text("Nothing matches")
    var note := L10n.text("Try a shorter name or a different filter.")
    if loading:
        title = L10n.text("Opening the drawer…")
        note = L10n.text("Reading file names and sizes.")
    elif fetch_error:
        title = L10n.text("Couldn’t open this project")
        note = Tray.clipped(fetch_error, 73)
    elif records.is_empty() and not controls.search.text:
        title = L10n.text("This project is empty") if importing else L10n.text("No island files yet")
        note = L10n.text("Export an island file here, or choose another work corner.") if importing else L10n.text("Copy a project file to Pockets first.")
    elif not importing and usb_only:
        title = L10n.text("No matches on this drive")
        note = L10n.text("Show the whole island to choose a different file.")
    U.txt(body, title, U.TITLE, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.txt(body, note, U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
    var line := U.row(body, U.GAP, BoxContainer.ALIGNMENT_CENTER)
    if loading:
        U.button(line, L10n.text("Cancel search"), _abort_search, U.WHITE, U.PINE, "close")
    elif fetch_error:
        if app.work_corners():
            U.button(line, L10n.text("Choose project"), app.open.bind("projects"), U.WHITE, U.PINE, "work")
    elif records.is_empty() and not controls.search.text:
        U.button(line, L10n.text("Show island files") if importing else L10n.text("Show project files"), _switch.bind(not importing), U.PINE, U.WHITE, "right")
    else:
        U.button(line, L10n.text("Clear filters"), _reset_filters, U.WHITE, U.PINE, "reload")

func _abort_search() -> void:
    _cancel_scan()
    app.back()

func _reset_filters() -> void:
    category = "All"
    usb_only = false
    controls.search.text = ""
    _search()

func _turn(delta: int) -> void:
    var next := clampi(page + delta, 0, _pages() - 1)
    if next == page:
        return
    _stop_previews()
    previews = {}
    page = next
    focus_index = page * COUNT
    _paint()

func _wheel(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed:
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            _turn(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
            app.consume()

func _focus(index: int) -> void:
    focus_index = index

func _toggle(entry: Dictionary) -> void:
    if _our_transfer():
        return
    var chosen := _picked()
    if chosen.has(entry.key):
        chosen.erase(entry.key)
    elif chosen.size() >= MAX_PICK:
        app.toast(L10n.text("Choose up to %d files at a time.") % MAX_PICK, "help")
        return
    else:
        chosen[entry.key] = entry
    if cards.has(entry.key):
        Tray.card_state(cards[entry.key], entry.filename, chosen.has(entry.key))
    var full := true
    for key in cards:
        if not chosen.has(key):
            full = false
            break
    controls.pick.text = L10n.text("Deselect page") if full else L10n.text("Select page")
    _summary()

func _select_page(all_pages := false) -> void:
    if _our_transfer() or loading:
        return
    var chosen := _picked()
    var candidates := matches if all_pages else matches.slice(page * COUNT, (page + 1) * COUNT)
    var remove: bool = not all_pages and controls.pick.text == "Deselect page"
    var additions := 0
    for item in candidates:
        if not chosen.has(item.key):
            additions += 1
    if not remove and additions + chosen.size() > MAX_PICK:
        app.toast(L10n.text("Choose up to %d files at a time. Try a narrower search.") % MAX_PICK, "help")
        return
    for item in candidates:
        if remove:
            chosen.erase(item.key)
        else:
            chosen[item.key] = item
    _summary()
    _paint()

func _clear() -> void:
    _picked().clear()
    _summary()
    _paint()

# Previews are optional and scoped to this tray. A page change drops all
# pixels and cancels pending decodes. No project file is imported here.
func _stop_previews() -> void:
    preview_token += 1
    if preview_job:
        app.service.cancel(preview_job)
    preview_job = 0
    preview_queue.clear()

func _preview() -> void:
    if preview_job or previews:
        _stop_previews()
        previews = {}
        _paint()
        _summary()
        return
    missed = 0
    for item in matches.slice(page * COUNT, (page + 1) * COUNT):
        if item.kind == "photo":
            preview_queue.append(item)
    _next_preview()

func _next_preview() -> void:
    if preview_queue.is_empty():
        _paint()
        _summary()
        if missed:
            app.toast(L10n.text("Some photos are too large, changed, or unavailable."), "help")
        return
    var item: Dictionary = preview_queue.pop_front()
    controls.pictures.text = L10n.text("Stop previews")
    var args := {"project": project, "action": "thumbnail", "relative": item.relative, "ticket": item.ticket}
    preview_job = app.service.request("drawer", args, _thumbnail.bind(preview_token, item.key))

func _thumbnail(data: Dictionary, token: int, id: String) -> void:
    if token != preview_token or app.mode != "drawer":
        return
    preview_job = 0
    if data.has("rgba"):
        var pixels := Marshalls.base64_to_raw(data.rgba)
        var picture := Image.create_from_data(int(data.width), int(data.height), false, Image.FORMAT_RGBA8, pixels)
        picture.generate_mipmaps()
        previews[id] = ImageTexture.create_from_image(picture)
    else:
        missed += 1
    _next_preview()

func _popup(kind: String, width := 576) -> VBoxContainer:
    _hide_popup()
    var owner := get_viewport().gui_get_focus_owner()
    if owner:
        owner.release_focus()
    modal_kind = kind
    modal = U.layer(app.ui.overlay)
    modal.mouse_filter = Control.MOUSE_FILTER_STOP
    U.fill(U.panel(modal, &"project_drawer.popup_panel", 0))
    var middle := U.center(modal)
    U.fill(middle)
    var paper := U.sheet(middle, U.PAPER, U.R_DIALOG, U.XXL, U.XXL)
    paper.custom_minimum_size.x = width
    return U.col(paper, U.MD)

func _hide_popup() -> void:
    if is_instance_valid(modal):
        modal.get_parent().remove_child(modal)
        modal.queue_free()
    modal_kind = ""
    modal = null
    progress_ui = {}

func _choose_drive() -> void:
    var column := _popup("destination")
    var headline := U.row(column, U.GAP)
    U.txt(headline, L10n.text("Where should the copies go?"), U.HEADING, U.DARK, U.HEAVY)
    U.gap(headline)
    U.round_btn(headline, "close", L10n.text("Close list"), _hide_popup, U.TOOL)
    var ids := _drives()
    ids.push_front("bag")
    var list := U.col(U.scroll(column, minf(450, ids.size() * 89)), U.SM)
    U.stretch(list)
    for id in ids:
        var row := U.row(U.sheet(list, U.WHITE, U.R_CONTROL, U.MD, U.SM), U.GAP)
        var icon: Texture2D = app.ui.badge("bag") if id == "bag" else U.Art.icon("usb", int(db.objects[id].style))
        U.texture(row, icon, U.EMBLEM)
        var label := U.col(row, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
        U.stretch(label)
        U.trim(U.txt(label, db.title(id), U.LEAD, U.DARK, U.HEAVY))
        var info := "Always with you" if id == "bag" else "%s free slots   ·   %s" % [courier.room(id), db.location(id)]
        U.trim(U.txt(label, info, U.SMALL, U.SOFT, U.REGULAR))
        var selected := holder == id
        U.button(row, L10n.text("Here") if selected else L10n.text("Choose"), _set_drive.bind(id),
            U.MINT if selected else U.PINE, U.DARK if selected else U.WHITE, "check" if selected else "right", U.TOOL)

func _set_drive(id: String) -> void:
    _hide_popup()
    holder = id
    _detail()

func _edit_original() -> void:
    var entries := _picked().values()
    if not importing or loading or _our_transfer() or entries.size()!=1: return
    if not entries[0].get("pinnable",false) or not _current_project():
        app.toast(L10n.text("Select a text file in the current project."), "help")
        return
    app.open("editor",{"relative":entries[0].relative})

func _review_pins() -> void:
    if not importing or busy() or loading or controls.pin.disabled or not controls.pin.visible: return
    if not _current_project():
        app.toast(L10n.text("The active project changed. Reopen the drawer."), "help")
        return
    var entries := _picked().values()
    var column := _popup("pins", 586)
    var head := U.row(column)
    U.texture(head, U.Art.icon("code_pin", posmod(db.active.hash(), 6)), 77)
    var title := U.col(head, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(title)
    U.txt(title, L10n.text("Make a source pin?") if entries.size() == 1 else L10n.text("Make %d source pins?") % entries.size(), U.HEADING, U.DARK, U.HEAVY)
    U.trim(U.txt(title, project_name + "   →   " + db.title(holder), U.BODY, U.PINE))
    var files := U.col(U.scroll(column, minf(244, 44 * entries.size())), U.XXS)
    U.stretch(files)
    for entry in entries:
        var row := U.row(files, U.SM)
        U.texture(row, U.Art.icon(entry.kind), U.ICON_FEATURE)
        U.trim(U.txt(row, entry.relative, U.SMALL)).tooltip_text = Tray.tooltip(entry.relative)
    U.wrap(U.txt(column, L10n.text("Use a pin to open the original in %s. Saving there changes the project file. You can move, rename or remove the pin without changing that file.") % _editor_name(), U.BODY, U.INK, U.REGULAR))
    var buttons := U.row(column, U.GAP, BoxContainer.ALIGNMENT_END)
    U.button(buttons, L10n.text("Cancel"), _hide_popup)
    U.button(buttons, L10n.text("Make pin") if entries.size() == 1 else L10n.text("Make pins"), _make_pins.bind(db.active, holder, entries), U.PINE, U.WHITE, "pin", U.LARGE).name = "MakeSourcePins"

func _make_pins(key: String, destination: String, entries: Array) -> void:
    if modal_kind != "pins": return
    _hide_popup()
    if key != db.active or not _current_project() or destination != holder:
        app.toast(L10n.text("The project or drive changed. Reopen the drawer."), "help")
        return
    var result: Dictionary = db.pin_sources(key, entries, destination)
    if result.has("error"):
        app.toast(result.error, "help")
        return
    _clear()
    _detail()
    app.sound.cue("pickup")
    var count := entries.size()
    app.toast((L10n.text("Source pin") if count == 1 else L10n.text("%d source pins") % count) + L10n.text(" added to ") + db.title(destination), "pin")

func _relative() -> String:
    return folder.strip_edges().replace("\\", "/").trim_suffix("/")

func _review() -> void:
    if busy() or loading or fetch_error or _picked().is_empty():
        return
    if not _current_project():
        app.toast(L10n.text("The active project changed. Reopen the drawer."), "help")
        return
    if importing:
        if courier.room(holder) < _picked().size():
            _summary()
            return
        _transfer()
        return
    var relative := _relative()
    if folder.strip_edges() and (relative.is_empty() or relative.begins_with("/") or relative.contains(":") or relative.contains("//")):
        _bad_path()
        return
    for part in relative.split("/", false):
        if part.begins_with(".") or part.ends_with(".") or part.ends_with(" "):
            _bad_path()
            return
    var column := _popup("review", 625)
    var head := U.row(column)
    U.texture(head, app.ui.badge("work"), U.EMBLEM)
    var title := U.col(head, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.txt(title, L10n.text("Export to your project?"), U.TITLE, U.DARK, U.HEAVY)
    U.txt(title, L10n.text("%d selected   ·   Saved versions") % _picked().size(), U.SMALL, U.SOFT, U.REGULAR)
    var destination := U.col(U.sheet(column, U.MINT, U.R_CARD, U.LG, U.MD), U.XXS)
    U.trim(U.txt(destination, project_name, U.LEAD, U.DARK, U.HEAVY))
    var path := _display_path().path_join(relative) if relative else _display_path()
    U.wrap(U.txt(destination, Tray.clipped(path, 388), U.BODY, U.PINE)).tooltip_text = Tray.tooltip(path)
    var files := U.col(U.scroll(column, minf(250, 45 * _picked().size())), U.XXS)
    U.stretch(files)
    for entry in _picked().values():
        var row := U.row(files, U.SM)
        U.texture(row, U.Art.icon(entry.kind), U.ICON_FEATURE)
        U.trim(U.txt(row, entry.filename))
        U.txt(row, String.humanize_size(entry.bytes), U.SMALL, U.SOFT, U.REGULAR)
    U.wrap(U.txt(column, L10n.text("This creates files on your computer. Existing files stay untouched. If a name is taken, the new copy gets a number."), U.BODY, U.INK, U.REGULAR))
    var buttons := U.row(column, U.GAP, BoxContainer.ALIGNMENT_END)
    U.button(buttons, L10n.text("Cancel"), _hide_popup)
    U.button(buttons, L10n.text("Copy to project"), _transfer, U.PINE, U.WHITE, "upload", U.LARGE)

func _bad_path() -> void:
    app.toast(L10n.text("Use a folder inside the project, such as Gallery/Prints."), "help")
    controls.folder.grab_focus()
    controls.folder.select_all()

func _transfer() -> void:
    if busy() or loading or fetch_error or _picked().is_empty():
        return
    if not _current_project():
        _hide_popup()
        app.toast(L10n.text("The active project changed. Reopen the drawer."), "help")
        return
    copying_corner = corner
    var target: String = db.title(holder) if importing else project_name
    _progress_card()
    courier.start(_picked().values(), importing, project, _relative(), holder, target)

func _progress_card() -> void:
    var column := _popup("sending", 556)
    var row := U.row(column)
    progress_ui.art = U.texture(row, app.ui.badge("drawer"), 72)
    var lines := U.col(row, 0, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(lines)
    progress_ui.title = U.trim(U.txt(lines, "", U.HEADING, U.DARK, U.HEAVY))
    progress_ui.item = U.trim(U.txt(lines, "", U.BODY, U.SOFT, U.REGULAR))
    progress_ui.rail = U.progress_bar(column, U.LG)
    progress_ui.note = U.trim(U.txt(column, "", U.SMALL))
    var buttons := U.row(column, U.GAP)
    progress_ui.stop = U.button(buttons, L10n.text("Cancel transfer"), courier.cancel, U.FOG, U.DARK, "stop")
    U.gap(buttons)
    U.button(buttons, L10n.text("Back to island"), app.close_all, U.PINE, U.WHITE, "home")
    _progress()

func _progress() -> void:
    if not _our_transfer() or app.mode != "drawer" or modal_kind != "sending":
        return
    var entry: Dictionary = courier.items[courier.index]
    progress_ui.art.texture = U.Art.icon(entry.kind)
    progress_ui.title.text = L10n.text("Stopping…") if courier.stopping else L10n.text("%s   ·   %s of %s") % [courier.phase, courier.index + 1, courier.items.size()]
    progress_ui.item.text = entry.filename
    var done := courier.bytes + courier.file_bytes
    U.progress_to(progress_ui.rail, 100.0 * done / maxi(1, courier.total))
    progress_ui.note.text = L10n.text("To %s   ·   %s / %s") % [courier.title, String.humanize_size(done), String.humanize_size(courier.total)]
    progress_ui.stop.disabled = courier.stopping

func _finished(result: Dictionary) -> void:
    var active: bool = db.active == copying_corner and db.project().path == result.project
    if app.mode != "drawer" or not active or not _current_project():
        receipts[copying_corner] = result
        if app.mode == "drawer":
            _summary()
        if active:
            var text := "%s of %s files copied to %s." % [result.items.size(), result.total, Tray.clipped(result.destination, 25)]
            app.toast(text, "check" if result.items.size() == result.total else "help")
        return
    for entry in result.items:
        choices[0 if result.importing else 1].erase(entry.key)
    _detail()
    _fetch()
    _receipt(result)

func _receipt(result: Dictionary) -> void:
    var column := _popup("result", 615)
    var header := U.row(column)
    var success: bool = result.items.size() == result.total and not result.issues
    var art: Texture2D = app.ui.badge("work")
    if result.importing:
        art = app.ui.badge("bag") if result.holder == "bag" else U.Art.icon("usb")
    U.texture(header, art, U.EMBLEM)
    var lines := U.col(header, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(lines)
    var heading := L10n.text("Files copied") if success else (L10n.text("Transfer stopped") if result.cancelled else L10n.text("Check these files"))
    U.txt(lines, heading, U.TITLE, U.DARK, U.HEAVY)
    var where: String = result.destination
    if not result.importing and result.folder:
        where += " / " + result.folder
    U.trim(U.txt(lines, L10n.text("%d of %d copied to %s") % [result.items.size(), result.total, where], U.SMALL, U.SOFT)).tooltip_text = Tray.tooltip(where)
    var height := minf(368.0, result.issues.size() * 112.0 + result.items.size() * 62.0)
    if height > 0:
        var list := U.col(U.scroll(column, height), U.SNUG)
        U.stretch(list)
        for issue in result.issues:
            var body := U.col(U.sheet(list, HONEY, U.R_CONTROL, U.MD, U.SM), U.HAIR)
            U.trim(U.txt(body, issue.file, U.BODY, COCOA, U.HEAVY))
            U.wrap(U.txt(body, issue.message, U.SMALL, COCOA, U.REGULAR))
        for item in result.items:
            var line := U.row(U.sheet(list, U.WHITE, U.R_CONTROL, U.GAP, U.SNUG), U.SM)
            U.texture(line, U.Art.icon(item.kind), U.ICON_FEATURE)
            U.trim(U.txt(line, item.file)).tooltip_text = Tray.tooltip(item.file)
            if item.get("renamed", false):
                U.badge(line, L10n.text("New name"), HONEY, COCOA, U.CAPTION)
            if result.importing and db.objects.has(item.id):
                U.round_btn(line, "right", L10n.text("View ") + Tray.clipped(item.file, 32), app.open.bind("item", {"id": item.id}), U.TOOL, U.FOG, U.PINE)
            else:
                U.glyph(line, "check", U.ICON, U.PINE)
    if not success:
        U.wrap(U.txt(column, L10n.text("Completed copies are safe. The original files are unchanged."), U.SMALL, U.SOFT))
    var buttons := U.row(column, U.GAP, BoxContainer.ALIGNMENT_END)
    if result.importing and result.items:
        if result.holder != "bag" and db.objects.has(result.holder):
            U.button(buttons, L10n.text("Open USB"), app.open.bind("storage", {"id": result.holder}), U.MINT, U.PINE, "right")
        else:
            U.button(buttons, L10n.text("Open Pockets"), app.open.bind("bag"), U.MINT, U.PINE, "bag")
    U.button(buttons, L10n.text("Done"), _hide_popup, U.PINE, U.WHITE, "check", U.ACTION)

func _input(event: InputEvent) -> void:
    if app.mode != "drawer" or app.busy or not event is InputEventKey or not event.pressed:
        return
    if app._choosing_file():
        return
    var key: int = event.keycode
    var ctrl: bool = event.ctrl_pressed or event.meta_pressed
    var focused := get_viewport().gui_get_focus_owner()
    if is_instance_valid(modal):
        if key == KEY_ESCAPE:
            if modal_kind == "sending":
                app.back()
            else:
                _hide_popup()
        else:
            return
    elif ctrl and key == KEY_F:
        controls.search.grab_focus()
        controls.search.select_all()
    elif key == KEY_F5:
        _refresh()
    elif ctrl and key in [KEY_ENTER, KEY_KP_ENTER]:
        if not event.echo:
            _review()
    elif focused is LineEdit:
        if key == KEY_ESCAPE:
            focused.release_focus()
        elif key == KEY_DOWN:
            _navigate(0)
        else:
            return
    elif ctrl and key == KEY_A:
        _select_page(true)
    elif key == KEY_PAGEUP:
        _turn(-1)
    elif key == KEY_PAGEDOWN:
        _turn(1)
    elif key in [KEY_UP, KEY_LEFT, KEY_DOWN, KEY_RIGHT]:
        _navigate({KEY_UP: -4, KEY_DOWN: 4, KEY_LEFT: -1, KEY_RIGHT: 1}[key])
    elif key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and not focused is BaseButton and matches and not event.echo:
        _toggle(matches[focus_index])
    else:
        return
    app.consume()

func _navigate(delta: int) -> void:
    if matches.is_empty():
        return
    focus_index = clampi(focus_index + delta, 0, matches.size() - 1)
    var next := focus_index / COUNT
    if next != page:
        _stop_previews()
        previews = {}
        page = next
        _paint()
    cards[matches[focus_index].key].grab_focus()

