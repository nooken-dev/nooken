extends Node
## Project research boards. The carrier is the project, and all referenced
## items keep their own physical locations. Edits commit when the user drops
## a card, confirms an edit or toggles a thread.
const U = preload("res://ui/paint.gd")
const WorkDialog = preload("res://ui/work_dialog.gd")
const Data = preload("res://features/board/cards.gd")
const Canvas = preload("res://features/board/canvas.gd")
const Boards = preload("res://features/board/kit.gd")
const Icons = preload("res://features/objects/link_icons.gd")
const PaperSwatch = preload("res://ui/settings/stock_color.gd")
const TRIM := &"board.trim"
const WOOD := &"board.wood"
const BROWN := &"board.brown"
const PALE := &"board.pale"
const PAPER_INK := &"board.card_ink"

var app
var db
var project := ""
var current: Dictionary
var selected := ""
var joining := ""
var canvas: Canvas
var controls: Dictionary = {}
var modal: WorkDialog
var dialog := ""
var form: Dictionary = {}
var history: Dictionary = {}
var exporting := false
var surfaces: Dictionary = {}
var active_corner := ""
var refresh_queued := false
var drafts: Dictionary = {}

func setup(controller) -> void:
    app = controller
    db = app.db
    app.pages["board"] = open_board
    app.screen_change.connect(_leave)
    db.changed.connect(_objects_changed)
    app.stage.regenerated.connect(_request_refresh)
    Boards.bind(self)
    active_corner = db.active
    set_process_input(false)
    _refresh_surfaces()

func _leave(previous: String, _next: String) -> void:
    if previous != "board":
        return
    var draft := _unfinished()
    if draft:
        drafts[project] = draft
    modal = null
    dialog = ""
    form.clear()
    controls.clear()
    canvas = null
    selected = ""
    joining = ""
    set_process_input(false)

func _process(_dt: float) -> void:
    if app.initialized and db.active != active_corner:
        active_corner = db.active
        _request_refresh()

func _objects_changed(ids: Array, _tiles: Array) -> void:
    if ids.is_empty():
        return
    for id in ids:
        if db.objects.get(id, {}).get("kind") == "board":
            _request_refresh()
            return
    # A pin shows the current location and display name after a move.
    for key in surfaces:
        for item in Data.read(db, key).cards:
            if item.kind == "item" and (item.item in ids or db.parent(item.item) in ids):
                _request_refresh()
                return
    if app.mode == "board" and current:
        for card in current.cards:
            if card.kind == "item" and card.item in ids:
                _request_refresh()
                return

func _request_refresh() -> void:
    if not refresh_queued:
        refresh_queued = true
        _refresh_surfaces.call_deferred()

func _refresh_surfaces() -> void:
    refresh_queued = false
    var used := {}
    for id in app.stage.nodes:
        var item: Dictionary = db.objects.get(id, {})
        if item.get("kind") != "board":
            continue
        var node: Node3D = app.stage.nodes[id]
        if not is_instance_valid(node):
            continue
        var key := Boards.project_for(db, item)
        if not used.has(key):
            _update_picture(key)
            used[key] = true
        apply_surface(node, key)
    for key in surfaces.keys():
        if not used.has(key) or Data.read(db,key).cards.is_empty():
            surfaces[key].view.queue_free()
            surfaces.erase(key)
    if app.mode == "board" and is_instance_valid(canvas) and not canvas.dragging:
        _redraw()

func _update_picture(key: String) -> void:
    var data := Data.read(db, key)
    if data.cards.is_empty():
        return
    if not surfaces.has(key):
        var view := SubViewport.new()
        view.disable_3d = true
        view.size = Vector2i(Data.SIZE)
        view.render_target_update_mode = SubViewport.UPDATE_DISABLED
        view.gui_disable_input = true
        add_child(view)
        var paper := Canvas.new()
        view.add_child(paper)
        surfaces[key] = {"view": view, "paper": paper}
    var shared: Dictionary = surfaces[key]
    shared.paper.setup(db, data, true)
    shared.serial = int(shared.get("serial", 0)) + 1
    shared.view.render_target_update_mode = SubViewport.UPDATE_ONCE
    _freeze(shared, shared.serial)

func _freeze(shared: Dictionary, generation: int) -> void:
    # UPDATE_ONCE schedules a single draw. Clear the scene-side mode too,
    # without cancelling a newer edit that arrived in the same frame.
    await RenderingServer.frame_post_draw
    if is_instance_valid(shared.view) and shared.serial == generation:
        shared.view.render_target_update_mode = SubViewport.UPDATE_DISABLED

func apply_surface(node: Node3D, key: String) -> void:
    if Data.read(db, key).cards.is_empty():
        Boards.display(node, null, PackedVector2Array())
        return
    if not surfaces.has(key):
        _update_picture(key)
    var shared: Dictionary = surfaces[key]
    Boards.display(node, shared.view.get_texture(), shared.paper.normalized_pins())

func _corner(value: String) -> String:
    return value if value else db.active

func pin_item(id: String, project_id: String = "") -> bool:
    var card := Data.source_item(db, id)
    if card.is_empty():
        app.toast(L10n.text("Choose an island file or web bookmark."), "help")
        return false
    return _add(_corner(project_id), card)

func pin_page(url: String, title: String = "", excerpt: String = "", project_id: String = "") -> bool:
    var card := Data.source_web(db, url, title, excerpt)
    if card.is_empty():
        app.toast(L10n.text("Pin an HTTP or HTTPS address without sign-in details."), "help")
        return false
    var pinned := _add(_corner(project_id), card)
    if pinned and excerpt.strip_edges().length() > Data.MAX_QUOTE:
        app.toast(L10n.text("Pinned the first %d characters of this selection.") % Data.MAX_QUOTE, "pin")
    return pinned

func _add(key: String, card: Dictionary, at := Vector2(-1, -1)) -> bool:
    if not db.projects.has(key):
        app.toast(L10n.text("Choose a work corner first."), "help")
        return false
    var data := Data.read(db, key).duplicate(true)
    for other in data.cards:
        if other.kind != card.kind:
            continue
        if (card.kind == "item" and other.item == card.item) or (card.kind == "web" and other.url == card.url and other.quote == card.quote):
            if app.mode == "board" and project == key:
                _reveal(other.uid)
            app.toast(L10n.text("Already on the board in ") + db.projects[key].name + ".", "pin")
            return true
    var page := Data.next_page(data)
    if page == -1:
        app.toast(L10n.text("This board holds %d cards. Remove an old reference first.") % Data.MAX_CARDS, "help")
        return false
    var same_sheet := page == int(data.page)
    Data.place(data, card, page)
    if same_sheet and at.x >= 0:
        Data.move_to(data, card.uid, at)
    if not _store(key, data, card.uid):
        return false
    if app.mode != "board":
        app.toast(L10n.text("Pinned to ") + db.projects[key].name + ".", "pin")
    app.sound.cue("drop")
    return true

func _stack(key: String) -> Dictionary:
    if not history.has(key):
        history[key] = {"past": [], "future": []}
    return history[key]

func _store(key: String, data: Dictionary, focus: String, record := true) -> bool:
    var previous := Data.read(db, key)
    db.projects[key].board = data
    if not db.persist("projects", db.projects):
        db.projects[key].board = previous
        app.toast(L10n.text("Couldn’t save this board. Your previous cards are intact."), "help")
        return false
    if record:
        var stack := _stack(key)
        stack.past.append(previous)
        stack.future.clear()
        if stack.past.size() > 36:
            stack.past.pop_front()
    if key == project and app.mode == "board":
        selected = focus
        joining = ""
        _redraw()
    _request_refresh()
    return true

func _history(redo: bool) -> void:
    var stacks := _stack(project)
    var source: Array = stacks.future if redo else stacks.past
    var target: Array = stacks.past if redo else stacks.future
    if source.is_empty():
        return
    var saved := current
    var data: Dictionary = source.back()
    if _store(project, data, "", false):
        source.pop_back()
        target.append(saved)
        _redraw()

func open_board(params: Dictionary) -> void:
    var item: Dictionary = db.objects.get(params.get("id", ""), {})
    project = Boards.project_for(db, item)
    selected = params.get("card", "")
    joining = ""
    modal = null
    dialog = ""
    controls = {}
    app.ui.dim(0.45)
    var middle := U.center(app.ui.overlay)
    U.fill(middle)
    var shell := U.sheet(middle, U.PAPER, U.R_FRAME, U.XL, U.LG)
    shell.custom_minimum_size = Vector2(1476, 876)
    controls.panel = shell
    var column := U.col(shell, U.MD)
    _top(column)
    var body := U.row(column, U.XL)
    U.stretch(body, true)
    var frame := U.sheet(body, WOOD, U.R_CARD, U.LG, U.LG)
    frame.add_theme_stylebox_override("panel", U.plate(WOOD, U.R_CARD, U.LG, U.LG, 5, TRIM, U.SELECT))
    frame.size_flags_vertical = U.MID
    var inset := U.sheet(frame, TRIM, U.R_CHIP, U.XS, U.XS)
    var support := Control.new()
    support.custom_minimum_size = Data.SIZE
    inset.add_child(support)
    canvas = Canvas.new()
    canvas.name = "ResearchBoardCanvas"
    canvas.accessibility_name = L10n.text("Research board")
    support.add_child(canvas)
    canvas.picked.connect(_picked)
    canvas.moved.connect(_moved)
    canvas.opened.connect(_open_card)
    canvas.note_requested.connect(_new_note)
    controls.start = _welcome(support)
    var right := U.sheet(body, PALE, U.R_CARD, U.LG, U.LG)
    U.stretch(right, true)
    controls.inspector = U.col(right, U.MD)
    _bottom(column)
    _redraw()
    set_process_input(true)
    app.ui.set_window_panel(shell)
    if drafts.has(project):
        var draft: Dictionary = drafts[project]
        drafts.erase(project)
        _edit(draft.card, draft.fresh)
        form.at = draft.at
        form.title.text = draft.title
        form.body.text = draft.note
        if form.card.kind == "web":
            form.address.text = draft.url
            form.quote.text = draft.quote
        _warn(L10n.text("Your unfinished edit is here. Save it to keep it on the board."))

func _top(column: Control) -> void:
    var row := U.row(column, U.SM)
    if app.trail:
        U.round_btn(row, "back", L10n.text("Back"), app.back, U.ACTION)
    U.texture(row, Canvas.emblem(), U.EMBLEM)
    var labels := U.col(row, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(labels)
    U.txt(labels, L10n.text("Research board"), U.DISPLAY, U.DARK, U.HEAVY)
    controls.title = U.trim(U.txt(labels, "", U.BODY, U.SOFT))
    U.primary(row, L10n.text("New note"), _new_note, "edit")
    U.secondary(row, L10n.text("Pin file"), _choose_file, "pin")
    U.secondary(row, L10n.text("Web link"), _new_web, "browser")
    U.round_btn(row, "find", L10n.text("Find a card    Ctrl + F"), _find_cards, U.ACTION)
    controls.export = U.secondary(row, L10n.text("Export Markdown"), _export, "download")
    U.round_btn(row, "close", L10n.text("Close board"), app.close_all, U.ACTION)

func _bottom(column: Control) -> void:
    var row := U.row(column, U.SM)
    controls.undo = U.round_btn(row, "undo", L10n.text("Undo    Ctrl + Z"), _history.bind(false), U.TOOL)
    controls.redo = U.round_btn(row, "redo", L10n.text("Redo    Ctrl + Y"), _history.bind(true), U.TOOL)
    controls.tidy = U.secondary(row, L10n.text("Tidy"), _tidy, "grid", U.TOOL)
    controls.tidy.tooltip_text = L10n.text("Arrange this sheet into rows")
    controls.hint = U.trim(U.txt(row, "", U.SMALL, U.SOFT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
    controls.previous = U.round_btn(row, "left", L10n.text("Previous sheet"), _turn.bind(-1), U.TOOL)
    controls.sheet = U.txt(row, "", U.SMALL, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.min_width(controls.sheet, U.NORMAL)
    controls.next = U.round_btn(row, "right", L10n.text("Next sheet"), _turn.bind(1), U.TOOL)

func _welcome(parent: Control) -> Control:
    var middle := U.center(parent)
    U.fill(middle)
    var card := U.sheet(middle, U.PAPER, U.R_SMALL, U.XXL, U.XXL)
    card.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var column := U.col(card, U.SM, BoxContainer.ALIGNMENT_CENTER)
    var pictures := U.row(column, U.SM, BoxContainer.ALIGNMENT_CENTER)
    for kind in ["photo", "paper", "link"]:
        U.texture(pictures, U.Art.icon(kind), 90)
    U.txt(column, L10n.text("What are you working on?"), U.TITLE, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.txt(column, L10n.text("Start with a note or pin an island file here."), U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
    return middle

func _redraw() -> void:
    current = Data.read(db, project)
    var card := Data.find(current, selected)
    if not card or card.page != current.page:
        selected = ""
    controls.title.text = L10n.text("%s   ·   %d pinned") % [db.projects[project].name, current.cards.size()]
    controls.start.visible = current.cards.is_empty()
    controls.undo.disabled = _stack(project).past.is_empty()
    controls.redo.disabled = _stack(project).future.is_empty()
    controls.tidy.disabled = current.cards.is_empty()
    controls.export.disabled = current.cards.is_empty() or exporting
    controls.previous.disabled = int(current.page) <= 0
    controls.next.disabled = int(current.page) + 1 >= Data.pages(current)
    controls.sheet.text = L10n.text("Sheet %d / %d") % [int(current.page) + 1, Data.pages(current)]
    canvas.accessibility_description = controls.sheet.text
    canvas.setup(db, current)
    _inspector()

func _turn(step: int) -> void:
    var target := clampi(int(current.page) + step, 0, Data.pages(current) - 1)
    if target == int(current.page):
        return
    var data := current.duplicate(true)
    data.page = target
    _store(project, data, "", false)

func _reveal(uid: String) -> void:
    var card := Data.find(current, uid)
    if not card:
        return
    if card.page != current.page:
        var data := current.duplicate(true)
        data.page = card.page
        _store(project, data, uid, false)
    else:
        joining = ""
        selected = uid
        _inspector()

func _picked(uid: String) -> void:
    if joining and uid and uid != joining:
        var data := current.duplicate(true)
        Data.connect_pair(data, joining, uid)
        if _store(project, data, uid):
            app.sound.cue("drop")
        return
    selected = uid
    joining = ""
    _inspector()

func _moved(uid: String, destination: Vector2) -> void:
    var previous := Data.find(current, uid)
    if not previous or Data.point(previous) == Data.within(destination):
        return
    var data := current.duplicate(true)
    Data.move_to(data, uid, destination)
    if _store(project, data, uid):
        app.sound.cue("drop")

func _tidy() -> void:
    var data := current.duplicate(true)
    Data.tidy(data)
    _store(project, data, selected)

func _join() -> void:
    joining = selected if not joining else ""
    _inspector()
    controls.thread.grab_focus()

func _inspector() -> void:
    canvas.selected = selected
    canvas.joining = joining
    canvas.queue_redraw()
    controls.hint.text = Data.CONNECT if joining else L10n.text("Drag to move   ·   Double-click a card to open or blank cork to write   ·   Ctrl + F to find")
    var column: VBoxContainer = controls.inspector
    U.clear(column)
    var card := Data.find(current, selected)
    if card.is_empty():
        _contents(column)
        return
    var line := U.row(column, U.SM)
    var item: Dictionary = db.lookup_item(card.get("item", ""))
    var compass: bool = item.get("kind") == "link"
    var url := Data.address(db, card)
    var kind := L10n.text("Web compass") if compass else L10n.text(
        {"note": "Sticky note", "item": "Island file", "web": "Web reference"}[card.kind])
    U.trim(U.txt(line, kind, U.LEAD, U.INK, U.HEAVY))
    U.round_btn(line, "close", L10n.text("Show this sheet"), _picked.bind(""), U.COMPACT)
    var scroll := U.scroll(column)
    var content := U.col(scroll, U.MD)
    U.stretch(content)
    var block := U.col(U.sheet(content, U.WHITE, U.R_CONTROL, U.LG, U.LG), U.SM)
    var art: TextureRect
    if item:
        art = U.texture(U.center(block), U.Art.item(db, item), U.TILE_MD)
    elif card.kind == "web":
        art = U.texture(U.center(block), U.glyph_texture("browser", U.INK), U.BADGE)
    if art and url:
        art.name = "BoardSiteArt"
        db.link_icons.bind_art(art, Icons.origin(url))
    U.wrap(U.txt(block, Data.title(db, card), U.LEAD, U.INK, U.HEAVY))
    if card.note:
        U.wrap(U.txt(block, card.note, U.BODY, U.INK, U.REGULAR))
    if card.kind == "item":
        if item:
            if item.get("filename", "") and item.filename != Data.title(db, card):
                U.wrap(U.txt(content, item.filename, U.SMALL, U.DARK))
            U.wrap(U.txt(content, db.location(card.item), U.SMALL, U.SOFT))
            if item.get("bytes", 0):
                U.txt(content, String.humanize_size(int(item.bytes)), U.SMALL, U.SOFT, U.REGULAR)
        else:
            U.wrap(U.txt(content, L10n.text("The original file is no longer on the island."), U.SMALL, BROWN))
    if url:
        U.wrap(U.txt(content, url, U.SMALL, U.PINE))
    if card.get("quote", ""):
        var quote := U.col(U.sheet(content, U.WHITE, U.R_CONTROL, U.LG, U.LG), U.XXS)
        U.txt(quote, L10n.text("Selected passage"), U.SMALL, U.SOFT, U.HEAVY)
        U.wrap(U.txt(quote, card.quote, U.SMALL, U.INK, U.REGULAR))
        U.txt(quote, card.added.left(10) + L10n.text("   ·   UTC"), U.CAPTION, U.SOFT, U.REGULAR)
    var links := []
    for pair in current.threads:
        if selected in pair:
            var other := Data.find(current, pair[1] if pair[0] == selected else pair[0])
            if other:
                links.append(other)
    if links:
        U.txt(content, L10n.text("Connected to"), U.SMALL, U.SOFT)
        for other in links:
            var visit := U.secondary(content, Data.title(db, other), _reveal.bind(other.uid), "right", U.TOOL)
            visit.tooltip_text = visit.text
            visit.clip_text = true
            visit.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    if card.kind == "web":
        U.primary(column, L10n.text("Open page"), _open_card.bind(selected), "browser")
    if card.kind == "item" and db.archive.has(card.item):
        U.primary(column, L10n.text("Show in archive"), _open_card.bind(selected), "folder")
    elif card.kind == "item" and db.objects.has(card.item):
        var actions := U.row(column, U.SM)
        var label := L10n.text("Open in browser") if compass else L10n.text(
            "Open item" if item.kind in ["tape", "disc"] else "Open file")
        U.stretch(U.primary(actions, label, _open_card.bind(selected), "browser" if compass else "eye", U.TOOL))
        var travel_label: String = app.modules.travel.label(card.item)
        if travel_label:
            U.round_btn(actions, "location", travel_label, app.modules.travel.visit.bind(card.item), U.TOOL)
        U.round_btn(actions, "more", L10n.text("Item details"), app.open.bind("item", {"id":card.item}), U.TOOL)
    if card.kind == "note":
        U.primary(column, L10n.text("Edit note"), _edit.bind(card, false), "edit")
    else:
        U.secondary(column, L10n.text("Annotate"), _edit.bind(card, false), "edit")
    var actions := U.row(column, U.SM)
    var join := U.cancel(actions, L10n.text("Cancel"), _join, "close", U.TOOL) if joining else \
        U.secondary(actions, L10n.text("Thread"), _join, "link", U.TOOL)
    U.stretch(join)
    join.disabled = canvas.items.size() < 2
    join.tooltip_text = L10n.text("Cancel") if joining else Data.CONNECT
    controls.thread = join
    U.stretch(U.secondary(actions, L10n.text("Unpin"), _unpin, "minus", U.TOOL))

func _contents(column: Control) -> void:
    var head := U.row(column, U.SM)
    U.trim(U.txt(head, L10n.text("On this sheet"), U.LEAD, U.DARK, U.HEAVY))
    U.badge(head, str(canvas.items.size()), U.WHITE, U.PINE)
    var scroll := U.scroll(column)
    var list := U.col(scroll, U.SM)
    U.stretch(list)
    if not canvas.items:
        U.wrap(U.txt(list, L10n.text("Cards stay with this work corner. Bring a selection over from the browser to keep the passage and its source together."), U.BODY, U.INK, U.REGULAR))
    for card in canvas.items:
        var kind: String = card.kind
        var art: Texture2D
        if kind == "item":
            var item: Dictionary = db.lookup_item(card.item)
            if item: art = U.Art.item(db, item)
        var button := U.button(list, Data.title(db, card), _reveal.bind(card.uid), U.FACE, U.INK, art, U.TOOL)
        if not art:
            var symbol: String = {"item":"file", "note":"edit", "web":"browser"}.get(kind,"file")
            U.glyph_icon(button, symbol, U.INK)
        db.link_icons.bind_art(button, Icons.origin(Data.address(db, card)), &"icon")
        button.clip_text = true
        button.tooltip_text = button.text
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    var help := U.col(U.sheet(column, U.WHITE, U.R_CONTROL, U.LG, U.LG), U.XXS)
    U.txt(help, L10n.text("Keep the original"), U.SMALL, U.PINE, U.HEAVY)
    U.wrap(U.txt(help, L10n.text("Pin a reference here and leave its file exactly where it is."), U.SMALL, U.SOFT, U.REGULAR))

func _open_card(uid: String) -> void:
    var card := Data.find(current, uid)
    if not card:
        return
    match card.kind:
        "note": _edit(card, false)
        "web":
            if Data.url_ok(card.url):
                app.open("browser", {"url": card.url})
        "item":
            if db.archive.has(card.item):
                app.open("archive", {"ids":[card.item]})
                return
            var item: Dictionary = db.objects.get(card.item, {})
            if not item:
                app.toast(L10n.text("This item is no longer on the island."), "help")
                return
            if item.kind == "link" and not Data.url_ok(item.get("url", "")):
                app.toast(L10n.text("This bookmark has no valid web address."), "help")
                return
            if item.kind in ["disc", "tape"] and db.objects.get(item.holder, {}).get("kind") in db.PLAYERS:
                app.modules.media.play(item.holder, true)
            else:
                app.use(item.id)

func _popup(kind: String, heading: String) -> VBoxContainer:
    if not is_instance_valid(modal):
        modal = WorkDialog.new()
        modal.open(app.ui, controls.panel, &"board.popup_panel")
    form = {}
    var column := modal.page()
    var line := U.row(column)
    U.trim(U.txt(line, heading, U.TITLE, U.DARK, U.HEAVY))
    U.round_btn(line, "close", L10n.text("Close dialog"), _hide_popup, U.TOOL)
    dialog = kind
    return column

func _hide_popup() -> void:
    if is_instance_valid(modal):
        modal.dismiss(canvas)
    modal = null
    dialog = ""
    form = {}

func dirty() -> bool:
    return exporting or not drafts.is_empty() or not _unfinished().is_empty()

func _unfinished() -> Dictionary:
    if dialog != "edit" or not is_instance_valid(form.get("body")):
        return {}
    var card: Dictionary = form.card
    var draft := {"card": card, "fresh": form.fresh, "title": form.title.text, "note": form.body.text,
        "at": form.get("at", Vector2(-1, -1))}
    if card.kind == "web":
        draft.url = form.address.text
        draft.quote = form.quote.text
    var original := Data.find(current, card.uid)
    var initial := "" if form.fresh else Data.title(db, card)
    if draft.title != initial or draft.note != card.note or (original and original.hue != card.hue) or (
        card.kind == "web" and (draft.url != card.url or draft.quote != card.quote)):
        return draft
    return {}

func _new_note(at := Vector2(-1, -1)) -> void:
    var note := Data.new_card(db, "note")
    note.hue = current.cards.size() % 5
    _edit(note, true)
    form.at = at

func _new_web() -> void:
    var card := Data.new_card(db, "web")
    card.hue = 3
    card.url = ""
    card.quote = ""
    _edit(card, true)

func _edit(card: Dictionary, fresh: bool) -> void:
    var web: bool = card.kind == "web"
    var item: bool = card.kind == "item"
    var heading := L10n.text("Web reference") if web else (L10n.text("Annotate file") if item else (L10n.text("New note") if fresh else L10n.text("Edit note")))
    var column := _popup("edit", heading)
    form.card = card.duplicate(true)
    form.fresh = fresh
    var paper := U.sheet(column, Data.HUES[int(card.hue)], U.R_CONTROL, U.LG, U.LG)
    form.paper = paper
    var fields := U.col(paper, U.MD)
    form.title = U.input(fields, L10n.text("Card title"), Data.title(db, card) if not fresh else "")
    form.title.accessibility_name = L10n.text("Card title")
    form.title.max_length = 170
    if web:
        form.address = U.input(fields, "https://", card.url)
        form.address.name = "BoardAddress"
        form.address.accessibility_name = L10n.text("Web link")
        form.address.max_length = 4096
        var passage := U.col(fields, U.SM)
        U.txt(passage, L10n.text("Quoted passage"), U.SMALL, PAPER_INK, U.HEAVY)
        form.quote = U.text_box(passage, L10n.text("Add a passage from the source"), U.EDIT_SHORT, L10n.text("Quoted passage"))
        form.quote.text = card.quote
    elif item:
        U.wrap(U.txt(fields, L10n.text("This label and note stay on the board. The file keeps its name."), U.SMALL, PAPER_INK, U.REGULAR))
    var note := U.col(fields, U.SM)
    var label := L10n.text("Your notes") if web or item else L10n.text("Note")
    U.txt(note, label, U.SMALL, PAPER_INK, U.HEAVY)
    form.body = U.text_box(note, L10n.text("Write an idea, question or reminder"), U.EDIT_MEDIUM if web else U.EDIT_TALL, label)
    form.body.text = card.note
    var row := U.row(column, U.SM)
    U.txt(row, L10n.text("Paper"), U.SMALL, U.SOFT)
    form.swatches = []
    for i in Data.HUES.size():
        var color := PaperSwatch.swatch(row, L10n.text(Data.HUE_NAMES[i]), _hue.bind(i), U.color(Data.HUES[i]), U.COMPACT)
        var mark := U.center(color)
        U.fill(mark)
        form.swatches.append({"button": color, "check": U.glyph(mark, "check", U.ICON_SM, PAPER_INK)})
    _hue(int(card.hue))
    form.problem = U.wrap(U.txt(column, "", U.SMALL, BROWN))
    form.problem.hide()
    var actions := U.row(column, U.MD, BoxContainer.ALIGNMENT_END)
    U.txt(actions, L10n.text("Ctrl + S to save"), U.SMALL, U.SOFT, U.REGULAR)
    U.gap(actions)
    U.cancel(actions, L10n.text("Cancel"), _hide_popup)
    U.primary(actions, (L10n.text("Pin link") if web else L10n.text("Pin note")) if fresh else L10n.text("Save changes"),
        _apply_form, "pin" if fresh else "check")
    if web and fresh:
        form.address.grab_focus()
    elif fresh:
        form.title.grab_focus()
    else:
        form.body.grab_focus()
        form.body.set_caret_line(form.body.get_line_count() - 1)
        form.body.set_caret_column(form.body.get_line(form.body.get_caret_line()).length())

func _hue(index: int) -> void:
    form.card.hue = index
    form.paper.add_theme_stylebox_override("panel", U.plate(Data.HUES[index], U.R_CONTROL, U.LG, U.LG))
    for i in form.swatches.size():
        var swatch: Dictionary = form.swatches[i]
        U.set_choice(swatch.button, i == index, false)
        swatch.button.accessibility_name = swatch.button.tooltip_text + (L10n.text(", selected") if i == index else "")
        swatch.check.visible = i == index

func _warn(text: String, field: Control = null) -> void:
    form.problem.text = text
    form.problem.show()
    if field: field.grab_focus()

func _apply_form() -> void:
    var card: Dictionary = form.card
    var title := Data.headline(form.title.text)
    var note: String = form.body.text.strip_edges()
    if note.length() > Data.MAX_TEXT:
        _warn(L10n.text("Keep this note within %d characters.") % Data.MAX_TEXT, form.body)
        return
    if card.kind == "web":
        var url: String = form.address.text.strip_edges()
        if not Data.url_ok(url):
            _warn(L10n.text("Use an HTTP or HTTPS address without sign-in details."), form.address)
            return
        var quote: String = form.quote.text.strip_edges()
        if quote.length() > Data.MAX_QUOTE:
            _warn(L10n.text("Keep the selected passage within %d characters.") % Data.MAX_QUOTE, form.quote)
            return
        if card.url != url or card.quote != quote:
            card.added = Time.get_datetime_string_from_system(true) + "Z"
        card.url = url
        card.quote = quote
        card.title = title if title else Data.host(url)
    elif card.kind == "item":
        card.caption = "" if db.title(card.item) == title else title
    else:
        if not title and not note:
            _warn(L10n.text("Write a title or a note before pinning it."), form.title)
            return
        card.title = title if title else L10n.text("Note")
    card.note = note
    var success := false
    if form.fresh:
        success = _add(project, card, form.get("at", Vector2(-1,-1)))
    else:
        var data := current.duplicate(true)
        var changed := Data.find(data, card.uid)
        if changed:
            changed.merge(card, true)
            success = _store(project, data, card.uid)
    if success:
        _hide_popup()

func _unpin() -> void:
    var card := Data.find(current, selected)
    if not card:
        return
    var column := _popup("remove", L10n.text("Remove this card?"))
    var summary := U.col(column, U.XXS)
    U.wrap(U.txt(summary, Data.title(db, card).left(120), U.LEAD, U.INK, U.HEAVY))
    var hint := L10n.text("The attached note and threads will leave this board. Undo restores them.")
    if card.kind == "item":
        hint = L10n.text("The original file stays where it is. Undo restores the card and its threads.")
    U.wrap(U.txt(summary, hint, U.BODY, U.SOFT))
    var row := U.row(column, U.MD, BoxContainer.ALIGNMENT_END)
    U.cancel(row, L10n.text("Cancel"), _hide_popup).grab_focus()
    U.danger(row, L10n.text("Remove card"), _remove.bind(selected), "minus")

func _remove(uid: String) -> void:
    var data := current.duplicate(true)
    Data.remove(data, uid)
    if _store(project, data, ""):
        _hide_popup()

func _choose_file() -> void:
    var files := []
    for item: Dictionary in db.objects.values():
        if not item.get("asset", "") and not (item.kind == "link" and Data.url_ok(item.get("url", ""))):
            continue
        var title: String = db.title(item.id)
        var place: String = db.location(item.id)
        var filename: String = item.get("filename", "")
        var label := place if title == filename or not filename else filename + "   ·   " + place
        files.append({"id": item.id, "title": title, "description": label, "asset": item,
            "lookup": " ".join([title, filename, place, item.kind]).to_lower()})
    files.sort_custom(func(a, b): return a.title.naturalnocasecmp_to(b.title) < 0)
    _picker(files, true)

func _find_cards() -> void:
    var cards := []
    for card in current.cards:
        var label: String = {"note": L10n.text("Sticky note"), "web": L10n.text("Web page"), "item": L10n.text("Island file")}[card.kind]
        if card.kind == "web":
            label = Data.host(card.url)
        elif card.kind == "item" and db.lookup_item(card.item):
            label = db.location(card.item)
        cards.append({"id": card.uid, "title": Data.title(db, card), "description": "Sheet %s   ·   %s" % [int(card.page) + 1, label],
            "lookup": Data.search_text(db, card), "asset": db.lookup_item(card.get("item", "")),
            "kind": card.kind, "url": Data.address(db, card)})
    _picker(cards, false)

func _picker(items: Array, file: bool) -> void:
    var heading := L10n.text("Pin an island file") if file else L10n.text("Find a card")
    var column := _popup("picker", heading)
    form.file = file
    form.items = items
    form.search = U.input(column, L10n.text("Search by name, location or file type") if file else L10n.text("Search all sheets, passages and notes"))
    form.search.accessibility_name = heading
    var scroll := U.scroll(column, U.px(U.ROW_LG) * 6)
    scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
    form.list = U.col(scroll, U.SM)
    U.stretch(form.list)
    if file:
        U.secondary(column, L10n.text("Open Pockets"), app.open.bind("bag"), "bag")
    form.search.text_changed.connect(_list)
    form.search.text_submitted.connect(_pick_first)
    _list("")
    form.search.grab_focus()

func _list(query: String, limit := 32) -> void:
    U.clear(form.list)
    var needle := query.strip_edges().to_lower()
    form.first = ""
    var shown := 0
    var pinned := {}
    if form.file:
        for card in current.cards:
            if card.kind == "item":
                pinned[card.item] = card.uid
    for item in form.items:
        if needle and needle not in item.lookup:
            continue
        if shown >= limit:
            U.secondary(form.list, L10n.text("Show more"), _list.bind(query, limit + 32), "down")
            break
        if not form.first:
            form.first = item.id
        var row := U.row(U.sheet(form.list, U.WHITE, U.R_CONTROL, U.LG, U.SM), U.SM)
        var art: TextureRect
        if item.asset:
            art = U.texture(row, U.Art.item(db, item.asset), U.BADGE)
        else:
            art = U.glyph(row, "browser" if item.kind == "web" else "edit", U.ICON_FEATURE, U.INK)
        db.link_icons.bind_art(art, Icons.origin(item.get("url", item.asset.get("url", ""))))
        var title := U.col(row, U.XXS, BoxContainer.ALIGNMENT_CENTER)
        U.stretch(title)
        U.trim(U.txt(title, item.title, U.BODY, U.DARK, U.HEAVY))
        U.trim(U.txt(title, item.description, U.SMALL, U.SOFT, U.REGULAR))
        var view: bool = not form.file or pinned.has(item.id)
        var action := U.secondary(row, L10n.text("Show") if view else L10n.text("Pin"), _pick.bind(item.id),
            "right" if view else "pin", U.TOOL)
        action.accessibility_name = action.text + "   " + item.title
        action.tooltip_text = item.title + "\n" + item.description
        shown += 1
    if not shown:
        U.txt(form.list, L10n.text("No matches yet."), U.BODY, U.SOFT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)

func _pick_first(_text: String) -> void:
    if form.first:
        _pick(form.first)

func _pick(id: String) -> void:
    var file: bool = form.file
    _hide_popup()
    if file:
        pin_item(id, project)
    else:
        _reveal(id)

func _export() -> void:
    if exporting or current.cards.is_empty():
        return
    var text := Data.markdown(db, project, current)
    if text.to_utf8_buffer().size() > 8 * 1024 * 1024:
        app.toast(L10n.text("This board is too large to open as one Markdown document."), "help")
        return
    var name := Data.headline(db.projects[project].name).left(42).validate_filename()
    var args := {"name": "Board - " + name + ".md", "text": text}
    exporting = true
    controls.export.disabled = true
    app.service.request("import", args, _export_finished.bind(project))

func _export_finished(data: Dictionary, key: String) -> void:
    exporting = false
    if app.mode == "board":
        controls.export.disabled = current.cards.is_empty()
    if data.has("error"):
        app.toast(data.error, "help")
        return
    var item: Dictionary = db.incoming(db.file_item(data))
    var issue: String = db.change({"put": [item]})
    if issue:
        app.toast(issue, "help")
        return
    app.service.inventory_changed.emit()
    if project != key or app.mode != "board" or modal:
        app.toast(L10n.text("Board saved as Markdown in ")+db.title(item.holder)+".", "bag")
        return
    var column := _popup("saved", L10n.text("Saved in ")+db.title(item.holder))
    var row := U.row(U.sheet(column, U.WHITE, U.R_CONTROL, U.LG, U.LG), U.SM)
    U.texture(row, U.Art.item(db, item), U.BADGE)
    U.trim(U.txt(row, item.filename, U.BODY, U.DARK, U.HEAVY))
    U.wrap(U.txt(column, L10n.text("Your notes, citations and connections are in a separate Markdown file.")))
    var options := U.row(column, U.MD, BoxContainer.ALIGNMENT_END)
    U.secondary(options, L10n.text("Done"), _hide_popup).grab_focus()
    U.primary(options, L10n.text("Open Markdown"), app.use.bind(item.id), "file")

func _input(event: InputEvent) -> void:
    if app.mode != "board" or app.busy or not event is InputEventKey or not event.pressed or event.echo:
        return
    if app._choosing_file():
        return
    var key: int = event.keycode
    var ctrl: bool = event.ctrl_pressed or event.meta_pressed
    if modal:
        if key == KEY_ESCAPE:
            _hide_popup()
        elif dialog == "edit" and ctrl and key in [KEY_S, KEY_ENTER, KEY_KP_ENTER]:
            _apply_form()
        elif not modal.handles(event):
            return
    elif key == KEY_ESCAPE and (joining or selected):
        _picked("")
    elif ctrl and key == KEY_F:
        _find_cards()
    elif ctrl and key in [KEY_Z, KEY_Y]:
        _history(key == KEY_Y or event.shift_pressed)
    elif not ctrl and key == KEY_N:
        _new_note()
    elif not ctrl and key == KEY_PAGEUP:
        _turn(-1)
    elif not ctrl and key == KEY_PAGEDOWN:
        _turn(1)
    elif selected and key in [KEY_ENTER, KEY_KP_ENTER]:
        if get_viewport().gui_get_focus_owner() is BaseButton:
            return
        _open_card(selected)
    elif selected and key == KEY_DELETE:
        _unpin()
    elif selected and key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
        var step: Vector2 = {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}[key]
        _moved(selected, Data.point(Data.find(current, selected)) + step * (2.0 if event.shift_pressed else 12.0))
    else:
        return
    app.consume()

