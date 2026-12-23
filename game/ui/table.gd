extends Node
## Island tables use literal text, including anything that looks like a
## formula. Each managed asset retains its own draft while the game is open.
const U = preload("res://ui/paint.gd")
const Sheet = preload("res://features/table/sheet.gd")
const Grid = preload("res://features/table/grid.gd")
const TOP := &"table.top"
const RIBBON := &"table.ribbon"
const SOFT := &"table.soft"
const CAUTION := &"table.caution"
const BROWN := &"table.brown"

var app
var db
var sessions: Dictionary = {}
var active: Sheet
var ticket := 0
var surface: Control
var page: VBoxContainer
var controls: Dictionary = {}
var notice: PanelContainer
var problem: Label
var status: Label
var entry: TextEdit
var address: LineEdit
var search: LineEdit
var count: Label
var dimensions: Label
var selection: Label
var grid: Grid
var modal: Control
var changed_by_code := false
var search_timer: Timer
var read_clipboard: Callable
var write_clipboard: Callable
var sorts: Array[Dictionary] = []

func setup(controller) -> void:
    app = controller
    db = app.db
    app.pages["table"] = show_table
    app.screen_change.connect(_leave)
    read_clipboard = DisplayServer.clipboard_get
    write_clipboard = DisplayServer.clipboard_set
    search_timer = Timer.new()
    search_timer.one_shot = true
    search_timer.timeout.connect(_search_now)
    add_child(search_timer)
    set_process(false)
    set_process_input(false)

func dirty() -> bool:
    for draft: Sheet in sessions.values():
        if draft.dirty():
            return true
    return false

func _leave(previous: String, _next: String) -> void:
    if previous != "table":
        return
    _commit()
    active = null
    ticket += 1
    controls.clear()
    search_timer.stop()
    modal = null
    set_process_input(false)

func _shell() -> void:
    surface = U.layer(app.ui.overlay)
    surface.mouse_filter = Control.MOUSE_FILTER_STOP
    U.fill(U.panel(surface, RIBBON, 0))
    page = U.col(surface, 0)
    U.fill(page)

func show_table(params: Dictionary) -> void:
    ticket += 1
    _shell()
    var id: String = params.get("id", "")
    var item: Dictionary = db.objects.get(id, {})
    if not _supported(item):
        _loading(L10n.text("Choose a CSV or TSV file from Pockets."))
        return
    var previous: Sheet = sessions.get(item.asset)
    if previous and (previous.dirty() or previous.pending):
        active = previous
        _draw_table()
    else:
        _read(item, false)

static func _supported(item: Dictionary) -> bool:
    var file: String = item.get("filename", "")
    return item.has("asset") and file.get_extension().to_lower() in ["csv", "tsv"]

func _read(item: Dictionary, reload: bool) -> void:
    ticket += 1
    active = null
    controls.clear()
    set_process_input(false)
    _loading()
    app.service.request("table", {"asset": item.asset}, _received.bind(item, ticket, reload))

func _loading(error := "") -> void:
    U.clear(page)
    var bar := U.row(U.sheet(page, TOP, 0, U.XXL, U.GAP), U.LG)
    U.button(bar, L10n.text("Island"), app.close_all, U.GHOST, U.WHITE, "home")
    U.txt(bar, L10n.text("Tables"), U.HEADING, U.WHITE, U.HEAVY)
    var middle := U.center(page)
    U.stretch(middle, true)
    var box := U.col(middle)
    box.custom_minimum_size.x = 490
    U.texture(box, U.Art.icon("sheet"), 145).size_flags_horizontal = U.MID
    U.txt(box, L10n.text("Table unavailable") if error else L10n.text("Reading your table…"), U.TITLE, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    if error:
        U.wrap(U.txt(box, error, U.LEAD, U.INK, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
        var options := U.row(box, U.GAP, BoxContainer.ALIGNMENT_CENTER)
        U.button(options, L10n.text("Go back"), app.back, U.FOG, U.DARK, "back")
        var item: Dictionary = db.objects.get(app.args.get("id", ""), {})
        if _supported(item):
            U.button(options, L10n.text("View file"), app.open.bind("item", {"id": item.id}),
                U.PINE, U.WHITE, "file")

func _received(data: Dictionary, item: Dictionary, generation: int, reload: bool) -> void:
    if generation != ticket or app.mode != "table":
        return
    var previous: Sheet = sessions.get(item.asset)
    if data.has("error"):
        if previous and previous.dirty():
            previous.message = data.error
            active = previous
            _draw_table()
        else:
            _loading(data.error)
        return
    if previous and not reload and previous.digest == data.hash:
        active = previous
    else:
        active = Sheet.new()
        active.load_data(item, data)
        sessions[item.asset] = active
        if previous:
            active.header = previous.header
            active.sizes = previous.sizes.duplicate()
            active.select(previous.cursor)
            active.scroll = previous.scroll
        if reload:
            app.toast(L10n.text("Reloaded the island copy."), "check")
    _draw_table()

func _draw_table() -> void:
    U.clear(page)
    _header()
    var margins := U.pad(page, U.XXL, U.MD)
    U.stretch(margins, true)
    var body := U.col(margins)
    _tools(body)
    notice = U.sheet(body, CAUTION, U.R_CONTROL, U.MD, U.SNUG)
    var warning := U.row(notice, U.GAP)
    U.glyph(warning, "help", U.ICON, BROWN)
    problem = U.trim(U.txt(warning, "", U.BODY, BROWN))
    controls.dismiss = U.round_btn(warning, "close", L10n.text("Dismiss"), _dismiss, U.DENSE, U.CLEAR, BROWN)
    _edit_bar(body)
    var board := U.sheet(body, U.WHITE, U.R_CARD, U.SNUG, U.SNUG)
    U.stretch(board, true)
    grid = Grid.new()
    board.add_child(grid)
    grid.setup(active, _commit)
    grid.selected.connect(_selection)
    grid.edit_requested.connect(_edit)
    _footer(body)
    _selection()
    set_process_input(true)
    grid.grab_focus()

func _header() -> void:
    var bar := U.row(U.sheet(page, TOP, 0, U.XXL, U.MD), U.GAP)
    if app.trail:
        U.round_btn(bar, "back", L10n.text("Back"), app.back, U.ACTION, U.GHOST, U.WHITE)
    U.button(bar, L10n.text("Island"), app.close_all, U.GHOST, U.WHITE, "home")
    U.gap(bar, U.XS)
    U.texture(bar, U.Art.icon("sheet"), U.ICON_HERO)
    U.button(bar, L10n.text("Tables"), _chooser, U.CLEAR, U.MINT, "down", U.ACTION).tooltip_text = L10n.text("Choose another table")
    U.txt(bar, "/", U.HEADING, &"table.header_text", U.REGULAR)
    var title := U.trim(U.txt(bar, active.filename, U.HEADING, U.WHITE, U.HEAVY))
    title.tooltip_text = active.filename
    status = U.txt(bar, "", U.SMALL, U.MINT, U.HEAVY)
    U.gap(bar, U.XS)
    controls.reload = U.button(bar, L10n.text("Reload"), _reload, U.GHOST, U.WHITE, "reload", U.TOOL)
    controls.duplicate_file = U.button(bar, L10n.text("Save a copy"), _save.bind(true), U.GHOST, U.WHITE, "copy", U.TOOL)
    controls.duplicate_file.tooltip_text = L10n.text("Keep a separate copy in Pockets    Ctrl + Shift + S")
    controls.save = U.button(bar, L10n.text("Save"), _save.bind(false), U.SUN, U.DARK, "check", U.ACTION)
    controls.save.tooltip_text = L10n.text("Save this island copy    Ctrl + S")

func _separator(parent: Control) -> void:
    var rule := U.panel(parent, &"table.separator_panel", U.R_TRACK)
    rule.custom_minimum_size = Vector2(2, 28)
    rule.size_flags_vertical = U.MID

func _tools(body: VBoxContainer) -> void:
    var tools := U.row(body, U.SM)
    controls.undo = U.round_btn(tools, "undo", L10n.text("Undo    Ctrl + Z"), _history.bind(false), U.ACTION, U.WHITE)
    controls.redo = U.round_btn(tools, "redo", L10n.text("Redo    Ctrl + Y"), _history.bind(true), U.ACTION, U.WHITE)
    _separator(tools)
    U.button(tools, L10n.text("Copy"), _copy.bind(false), U.WHITE, U.DARK, "copy", U.TOOL).tooltip_text = L10n.text("Copy selected cells    Ctrl + C")
    U.button(tools, L10n.text("Paste"), _paste, U.WHITE, U.DARK, "download", U.TOOL).tooltip_text = L10n.text("Paste at the first selected cell    Ctrl + V")
    _separator(tools)
    controls.row = U.button(tools, L10n.text("Row"), _add.bind(false), U.WHITE, U.DARK, "plus", U.TOOL)
    controls.row.tooltip_text = L10n.text("Append a row")
    controls.column = U.button(tools, L10n.text("Column"), _add.bind(true), U.WHITE, U.DARK, "plus", U.TOOL)
    controls.column.tooltip_text = L10n.text("Append a column")
    controls.header = U.button(tools, L10n.text("Header"), _toggle_header, U.MINT, U.DARK, "pin", U.TOOL)
    controls.header.tooltip_text = L10n.text("Pin the first row and keep it out of sorts")
    _separator(tools)
    controls.asc = U.button(tools, L10n.text("Sort"), _sort.bind(true), U.WHITE, U.DARK, "up", U.TOOL)
    controls.asc.accessibility_name = L10n.text("Sort ascending")
    controls.desc = U.button(tools, L10n.text("Sort"), _sort.bind(false), U.WHITE, U.DARK, "down", U.TOOL)
    controls.desc.accessibility_name = L10n.text("Sort descending")
    U.gap(tools)
    var finder := U.row(U.sheet(tools, U.WHITE, U.R_CONTROL, U.MD, 0), U.XXS)
    U.glyph(finder, "find", U.ICON_MD, U.PINE)
    search = U.input(finder, L10n.text("Find in table"), active.query, U.ACTION)
    search.accessibility_name = search.placeholder_text
    U.min_width(search, U.PICKER)
    search.add_theme_stylebox_override("normal", U.plate(U.WHITE, U.R_SMALL, U.GAP, U.XS))
    search.add_theme_stylebox_override("focus", U.plate(SOFT, U.R_SMALL, U.GAP, U.XS))
    search.text_changed.connect(_search_changed)
    count = U.txt(finder, "", U.SMALL, U.SOFT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
    U.min_width(count, U.SHORT)
    U.round_btn(finder, "up", L10n.text("Previous match    Shift + F3"), _match.bind(-1), U.COMPACT, U.CLEAR, U.PINE)
    U.round_btn(finder, "down", L10n.text("Next match    F3"), _match.bind(1), U.COMPACT, U.CLEAR, U.PINE)

func _edit_bar(body: VBoxContainer) -> void:
    var edit := U.row(body, U.GAP)
    address = U.input(edit, "A1", "", U.LARGE)
    address.accessibility_name = L10n.text("Cell address")
    address.size_flags_horizontal = Control.SIZE_FILL
    U.min_width(address, U.WIDE)
    address.alignment = HORIZONTAL_ALIGNMENT_CENTER
    address.max_length = 22
    address.clear_button_enabled = false
    address.text_submitted.connect(_go)
    address.tooltip_text = L10n.text("Jump to a cell    Ctrl + G")
    address.add_theme_font_override("font", U.font(U.HEAVY))
    U.font_color(address,U.PINE)
    var strip := U.sheet(edit, U.WHITE, U.R_CONTROL, U.MD, 0)
    U.stretch(strip)
    var value := U.row(strip, U.SM)
    U.glyph(value, "edit", U.ICON_MD, U.SOFT)
    entry = U.text_box(value, L10n.text("Type a value or double-click a cell"), U.LARGE)
    entry.accessibility_name = L10n.text("Cell value")
    entry.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
    entry.scroll_fit_content_height = false
    entry.scroll_smooth = false
    entry.add_theme_stylebox_override("normal", U.plate(U.WHITE, U.R_SMALL, U.GAP, U.SNUG))
    entry.add_theme_stylebox_override("focus", U.plate(SOFT, U.R_SMALL, U.GAP, U.SNUG))
    entry.text_changed.connect(_draft)
    entry.focus_exited.connect(_blur)
    U.round_btn(value, "check", L10n.text("Apply cell and move down    Enter"), _apply_entry, U.COMPACT, U.MINT, U.PINE)

func _footer(body: VBoxContainer) -> void:
    var bottom := U.row(body)
    var delimiter: String = active.style.delimiter
    var kind := "TSV" if delimiter == "\t" else ("CSV · semicolon" if delimiter == ";" else "CSV")
    U.badge(bottom, kind + L10n.text("  ·  UTF-8"), SOFT, U.PINE, U.CAPTION)
    dimensions = U.txt(bottom, "", U.SMALL, U.SOFT)
    selection = U.trim(U.txt(bottom, "", U.SMALL, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    U.txt(bottom, L10n.text("F2  Edit     ·     Tab  Next cell     ·     Ctrl + F  Find"), U.SMALL, U.SOFT, U.REGULAR)

func _highlight(button: Button, on: bool, icon: String) -> void:
    var fg := U.WHITE if on else U.DARK
    var bg := U.PINE if on else U.WHITE
    U.glyph_icon(button,icon,fg)
    for state in ["normal", "hover", "pressed"]:
        var tint := bg if state == "normal" else (U.TEAL if on else U.MINT)
        button.add_theme_stylebox_override(state, U.plate(tint, U.R_CONTROL, U.MD))
    for key in [&"font_color", &"font_focus_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color"]:
        U.font_color(button,fg,key)

func _refresh() -> void:
    if not active or not is_instance_valid(grid):
        return
    var busy := not active.pending.is_empty()
    var edited := active.dirty()
    var conflict := active.conflict
    status.text = L10n.text("Unsaved draft") if edited else L10n.text("Island copy")
    U.font_color(status,U.SUN if edited else U.MINT)
    if busy:
        status.text = {"paste": "Pasting…", "sort": "Sorting…"}.get(active.pending, "Saving…")
    elif conflict:
        status.text = L10n.text("Changed on disk")
    controls.save.disabled = busy or not edited or conflict
    controls.reload.disabled = busy
    controls.duplicate_file.disabled = busy
    controls.undo.disabled = active.undo_stack.is_empty() and not active.drafting
    controls.redo.disabled = active.redo_stack.is_empty()
    var sortable := active.cursor.x < active.width and active.rows.size() > (2 if active.header else 1)
    controls.asc.disabled = busy or not sortable
    controls.desc.disabled = busy or not sortable
    var key := Sheet.letter(active.cursor.x)
    controls.asc.tooltip_text = L10n.text("Sort rows by column ") + key + L10n.text(" · ascending")
    controls.desc.tooltip_text = L10n.text("Sort rows by column ") + key + L10n.text(" · descending")
    var error := active.message
    if error.is_empty() and conflict:
        error = "This island copy changed elsewhere. Save a separate copy to keep your edits, or reload to review the other version."
    notice.visible = not error.is_empty()
    controls.dismiss.visible = not conflict
    problem.text = error
    problem.tooltip_text = error
    dimensions.text = L10n.text("%s rows  ×  %s columns") % [active.rows.size(), active.width]
    count.text = ""
    if not active.query.is_empty():
        count.text = "%d / %d" % [active.match_number(), active.matches.size()] if active.matches else L10n.text("No match")
    _highlight(controls.header, active.header, "pin")
    _highlight(controls.asc, active.cursor.x == active.sort_col and active.ascending, "up")
    _highlight(controls.desc, active.cursor.x == active.sort_col and not active.ascending, "down")

func _selection() -> void:
    if not active or not is_instance_valid(grid):
        return
    changed_by_code = true
    address.text = active.address()
    var field := active.draft if active.drafting else active.active()
    entry.text = field
    entry.set_caret_line(0)
    entry.set_caret_column(0)
    _height()
    changed_by_code = false
    var a := active.first()
    var b := active.last()
    var amount := (b.x - a.x + 1) * (b.y - a.y + 1)
    selection.text = L10n.text("Literal text   ·   Formulas stay as typed")
    if amount > 1:
        selection.text = L10n.text("%s cells selected") % amount
        if amount <= 6000:
            var sum := 0.0
            var found := 0
            for y in range(a.y, b.y + 1):
                for x in range(a.x, b.x + 1):
                    var cell := active.value(x, y)
                    if cell.is_valid_float() and is_finite(float(cell)):
                        sum += float(cell)
                        found += 1
            if found and is_finite(sum):
                selection.text += L10n.text("    ·    Sum  ") + String.num(sum, 5)
    _refresh()

func _height() -> void:
    entry.custom_minimum_size.y = U.px(U.LARGE) + mini(entry.get_line_count() - 1, 3) * entry.get_line_height()

func _draft(leaving := false) -> void:
    if changed_by_code or not active or (not leaving and not entry.has_focus()):
        return
    var old := active.active()
    var normalized := old.replace("\r\n", "\n").replace("\r", "\n")
    active.drafting = entry.text != normalized
    active.draft = entry.text if active.drafting else ""
    _height()
    grid.queue_redraw()
    status.text = L10n.text("Unsaved draft") if active.dirty() else L10n.text("Island copy")
    U.font_color(status,U.SUN if active.dirty() else U.MINT)
    controls.save.disabled = not active.dirty() or not active.pending.is_empty() or active.conflict
    controls.undo.disabled = not active.drafting and active.undo_stack.is_empty()

func _blur() -> void:
    if active and app.mode == "table":
        _draft(true)
        _commit()

func _commit() -> bool:
    if not active or not is_instance_valid(entry):
        return true
    if entry.has_focus():
        _draft()
    if not active.drafting:
        return true
    var value := active.draft
    if active.active().contains("\r\n"):
        value = value.replace("\n", "\r\n")
    var issue := active.put(active.cursor, [[value]], false)
    if issue:
        _issue(issue)
        return false
    active.drafting = false
    active.draft = ""
    active.message = ""
    grid.fit()
    _refresh()
    return true

func _cancel_edit() -> void:
    active.drafting = false
    active.draft = ""
    active.message = ""
    _selection()
    grid.grab_focus()
    grid.queue_redraw()

func _edit(initial := "") -> void:
    entry.grab_focus()
    if initial:
        entry.text = initial
        entry.set_caret_column(initial.length())
        _draft()
    else:
        entry.set_caret_line(entry.get_line_count() - 1)
        entry.set_caret_column(entry.get_line(entry.get_caret_line()).length())

func _apply_entry() -> void:
    _move(Vector2i.DOWN, false)

func _move(direction: Vector2i, extend: bool) -> void:
    if not _commit():
        return
    grid.grab_focus()
    grid.jump(active.cursor + direction, extend)

func _go(place: String) -> void:
    if not _commit():
        return
    if not active.locate(place):
        app.toast(L10n.text("Enter a cell address in this table, such as B2."), "help")
    grid.grab_focus()
    grid.reveal()
    _selection()

func _issue(text: String) -> void:
    active.message = text
    _refresh()

func _dismiss() -> void:
    active.message = ""
    _refresh()

func _changed(issue := "") -> void:
    if issue:
        _issue(issue)
        return
    active.message = ""
    grid.grab_focus()
    grid.fit()
    grid.reveal()
    _selection()

func _add(column: bool) -> void:
    if not _commit():
        return
    var issue := active.append_column() if column else active.append_row()
    if not issue:
        active.select(Vector2i(active.width - 1, 0) if column else Vector2i(0, active.rows.size() - 1))
    _changed(issue)

func _sort(increasing: bool) -> void:
    if active.pending or not _commit():
        return
    if active.rows.size() <= 3000:
        active.sort_records(increasing)
        _changed()
        return
    var worker := Thread.new()
    var col := active.cursor.x
    var task := Sheet.order_rows.bind(active.rows, active.origins, col, int(active.header), increasing)
    if worker.start(task) != OK:
        _issue(L10n.text("Could not start the sort. Try again in a moment."))
        return
    active.pending = "sort"
    sorts.append({"worker": worker, "sheet": active, "version": active.revision, "header": active.header,
        "col": col, "increasing": increasing})
    _refresh()
    set_process(true)

func _process(_dt: float) -> void:
    for task in sorts.duplicate():
        if task.worker.is_alive():
            continue
        var result: Variant = task.worker.wait_to_finish()
        sorts.erase(task)
        var draft: Sheet = task.sheet
        draft.pending = ""
        if not result is Dictionary or draft.revision != task.version or draft.header != task.header or draft.drafting:
            draft.message = L10n.text("The table changed while sorting. Choose the column and sort again.")
            if active == draft:
                _refresh()
            continue
        draft.apply_order(result, task.col, task.increasing)
        draft.message = ""
        if active == draft:
            grid.fit()
            _selection()
    if sorts.is_empty():
        set_process(false)

func _exit_tree() -> void:
    for task in sorts:
        task.worker.wait_to_finish()

func _toggle_header() -> void:
    if not _commit():
        return
    active.header = not active.header
    active.sort_col = -1
    _changed()

func _history(forward: bool) -> void:
    if active.drafting and not forward:
        _cancel_edit()
        return
    if not _commit():
        return
    active.history(forward)
    _changed()

func _copy(cut: bool) -> void:
    if not _commit():
        return
    var content := active.clipboard_text()
    write_clipboard.call(content)
    if cut:
        active.clear_cells()
        _changed()
    else:
        app.toast(L10n.text("Copied ") + active.address() + ".", "copy")
        grid.grab_focus()

func _paste() -> void:
    if active.pending or not _commit():
        return
    var text: String = read_clipboard.call()
    if text.is_empty():
        app.toast(L10n.text("Copy some cells first."), "copy")
        return
    if text.length() > 8 * 1024 * 1024:
        _issue(L10n.text("Paste up to 8 MiB at a time."))
        return
    grid.grab_focus()
    active.pending = "paste"
    _refresh()
    app.service.request("table", {"action": "paste", "text": text},
        _pasted.bind(active, active.first(), active.revision))

func _pasted(data: Dictionary, draft: Sheet, start: Vector2i, version: int) -> void:
    draft.pending = ""
    var error: String = data.get("error", "")
    if draft.revision != version or draft.drafting:
        error = "The table changed while pasting. Select the destination and paste again."
    if error.is_empty():
        error = draft.put(start, data.rows)
    draft.message = error
    if active == draft:
        _changed(error)

func _search_changed(_text: String) -> void:
    if active.rows.size() > 3000:
        search_timer.start(0.14)
    else:
        _search_now()

func _search_now() -> void:
    if not active or not is_instance_valid(search) or not _commit():
        return
    active.find(search.text)
    active.step_match(0)
    grid.reveal()
    _selection()

func _match(direction: int) -> void:
    if search.text.is_empty():
        search.grab_focus()
        return
    if not search_timer.is_stopped():
        search_timer.stop()
        _search_now()
        return
    if not _commit():
        return
    active.step_match(direction)
    grid.reveal()
    _selection()

func _save(copy: bool) -> void:
    if not active or active.pending or not _commit():
        return
    if not copy and (not active.dirty() or active.conflict):
        return
    active.pending = "duplicate" if copy else "save"
    active.message = ""
    _refresh()
    app.service.request("table", active.save_args(copy), _saved.bind(active, copy, active.revision, active.origins))

func _saved(data: Dictionary, draft: Sheet, copied: bool, version: int, order: PackedInt32Array) -> void:
    draft.pending = ""
    if data.has("error"):
        draft.message = data.error
    elif data.get("conflict", false):
        draft.conflict = true
    elif copied:
        var item: Dictionary = db.incoming(db.file_item(data))
        var issue: String = db.change({"put": [item]})
        if issue:
            draft.message = issue
        else:
            app.service.inventory_changed.emit()
            app.toast(L10n.text("Saved ") + item.filename + L10n.text(" to ")+db.title(item.holder)+".", "bag")
            # Finish Save As only if no newer edits arrived during the copy.
            if draft.revision == version and not draft.drafting:
                sessions.erase(draft.asset)
                if draft == active:
                    app.open("table", {"id": item.id})
                    return
    else:
        draft.mark_saved(data, version, order)
        if db.objects.has(draft.id) and db.objects[draft.id].get("asset") == draft.asset:
            var prop: Dictionary = db.objects[draft.id].duplicate()
            prop.bytes = data.bytes
            var issue: String = db.change({"put": [prop]}, false, false, true)
            if issue:
                draft.message = L10n.text("Saved. The displayed file size may be out of date.")
        app.toast(L10n.text("Saved ") + draft.filename + L10n.text(" on the island."), "check")
    if draft == active:
        _refresh()
    elif draft.message or draft.conflict:
        app.toast(L10n.text("Your draft of ") + draft.filename + L10n.text(" still needs attention."), "help")

func _popup() -> VBoxContainer:
    var previous := get_viewport().gui_get_focus_owner()
    if previous:
        previous.release_focus()
    modal = U.layer(app.ui.overlay)
    modal.mouse_filter = Control.MOUSE_FILTER_STOP
    U.fill(U.panel(modal, &"table.popup_panel", 0))
    var center := U.center(modal)
    U.fill(center)
    var card := U.sheet(center, U.PAPER, U.R_DIALOG, U.XXL, U.XXL)
    card.custom_minimum_size.x = 575
    return U.col(card, U.MD)

func _close_popup() -> void:
    if is_instance_valid(modal):
        modal.get_parent().remove_child(modal)
        modal.queue_free()
    modal = null
    if is_instance_valid(grid):
        grid.grab_focus()

func _chooser() -> void:
    if not _commit():
        return
    var content := _popup()
    var title := U.row(content)
    U.txt(title, L10n.text("Island tables"), U.TITLE, U.DARK, U.HEAVY)
    U.gap(title)
    U.round_btn(title, "close", L10n.text("Close list"), _close_popup, U.TOOL)
    var list: Array = []
    for obj: Dictionary in db.objects.values():
        if _supported(obj):
            list.append(obj)
    list.sort_custom(func(a, b): return a.filename.naturalnocasecmp_to(b.filename) < 0)
    var items := U.col(U.scroll(content, minf(535.0, list.size() * 85.0)), U.SM)
    U.stretch(items)
    for item in list:
        var row := U.row(U.sheet(items, U.WHITE, U.R_CARD, U.MD, U.GAP), U.GAP)
        U.texture(row, U.Art.icon("sheet"), U.ICON_HERO)
        var info := U.col(row, U.TIGHT)
        U.stretch(info)
        U.trim(U.txt(info, item.filename, U.BODY, U.DARK, U.HEAVY))
        U.trim(U.txt(info, db.location(item.id), U.SMALL, U.SOFT))
        if sessions.has(item.asset) and sessions[item.asset].dirty():
            U.badge(row, L10n.text("Draft"), CAUTION, BROWN, U.CAPTION)
        if item.asset == active.asset:
            U.button(row, L10n.text("Here"), _close_popup, U.MINT, U.DARK, "check")
        else:
            U.button(row, L10n.text("Open"), app.open.bind("table", {"id": item.id}), U.PINE, U.WHITE, "right")
    U.button(content, L10n.text("Import files"), _import, U.FOG, U.DARK, "plus")

func _import() -> void:
    _close_popup()
    app.import_files()

func _reload() -> void:
    if not active or active.pending:
        return
    if active.dirty():
        var box := _popup()
        U.txt(box, L10n.text("Reload this table?"), U.TITLE, U.DARK, U.HEAVY)
        U.wrap(U.txt(box, L10n.text("Reloading replaces your unsaved edits with the current island copy. Save a copy first to keep both."), U.LEAD, U.INK, U.REGULAR))
        var buttons := U.row(box, U.MD, BoxContainer.ALIGNMENT_END)
        U.button(buttons, L10n.text("Cancel"), _close_popup)
        U.button(buttons, L10n.text("Reload table"), _confirm_reload, U.CORAL, U.WHITE, "reload")
    else:
        _confirm_reload()

func _confirm_reload() -> void:
    _close_popup()
    var prop: Dictionary = db.objects.get(active.id, {})
    if not _supported(prop) or prop.asset != active.asset:
        _issue(L10n.text("This file is no longer on the island. Copy the cells to keep your edits."))
        return
    _read(prop, true)

func _input(event: InputEvent) -> void:
    if not active or app.mode != "table" or app.busy:
        return
    if app._choosing_file():
        return
    if event is InputEventKey and event.pressed:
        if _key(event):
            app.consume()

func _key(event: InputEventKey) -> bool:
    var key := event.keycode
    var shift := event.shift_pressed
    var ctrl := event.ctrl_pressed or event.meta_pressed
    if is_instance_valid(modal):
        if key == KEY_ESCAPE:
            _close_popup()
        return true
    if ctrl and key == KEY_S:
        if not event.echo:
            _save(shift)
        return true
    if ctrl and key in [KEY_F, KEY_G]:
        if not _commit():
            return true
        var box := search if key == KEY_F else address
        box.grab_focus()
        box.select_all()
        return true
    if key == KEY_F3:
        _match(-1 if shift else 1)
        return true
    if key == KEY_ESCAPE:
        if entry.has_focus() or active.drafting:
            _cancel_edit()
        elif search.has_focus():
            search.text = ""
            _search_now()
            grid.grab_focus()
        elif address.has_focus():
            address.text = active.address()
            grid.grab_focus()
        else:
            return false
        return true
    if key == KEY_TAB:
        _move(Vector2i.LEFT if shift else Vector2i.RIGHT, false)
        return true
    if search.has_focus():
        if key in [KEY_ENTER, KEY_KP_ENTER]:
            _match(-1 if shift else 1)
            return true
        return false
    if address.has_focus():
        return false
    if entry.has_focus():
        if key in [KEY_ENTER, KEY_KP_ENTER] and not (ctrl or shift):
            _apply_entry()
            return true
        if key in [KEY_ENTER, KEY_KP_ENTER] and (ctrl or shift):
            entry.insert_text_at_caret("\n")
            return true
        return false
    if ctrl:
        match key:
            KEY_A:
                active.all()
                _selection()
                grid.queue_redraw()
            KEY_C, KEY_X: _copy(key == KEY_X)
            KEY_V:
                if not event.echo:
                    _paste()
            KEY_Y, KEY_Z: _history(key == KEY_Y or shift)
            KEY_HOME, KEY_END:
                grid.jump(Vector2i.ZERO if key == KEY_HOME else Vector2i(active.width - 1, active.rows.size() - 1), shift)
            KEY_LEFT, KEY_RIGHT:
                grid.jump(Vector2i(0 if key == KEY_LEFT else active.width - 1, active.cursor.y), shift)
            KEY_UP, KEY_DOWN:
                grid.jump(Vector2i(active.cursor.x, 0 if key == KEY_UP else active.rows.size() - 1), shift)
            _: return false
        return true
    match key:
        KEY_F2: _edit()
        KEY_LEFT: _move(Vector2i.LEFT, shift)
        KEY_RIGHT: _move(Vector2i.RIGHT, shift)
        KEY_DOWN: _move(Vector2i.DOWN, shift)
        KEY_UP: _move(Vector2i.UP, shift)
        KEY_ENTER, KEY_KP_ENTER: _move(Vector2i.UP if shift else Vector2i.DOWN, false)
        KEY_HOME: grid.jump(Vector2i(0, active.cursor.y), shift)
        KEY_END: grid.jump(Vector2i(active.width - 1, active.cursor.y), shift)
        KEY_PAGEUP: _move(Vector2i.UP * grid.page, shift)
        KEY_PAGEDOWN: _move(Vector2i.DOWN * grid.page, shift)
        KEY_BACKSPACE, KEY_DELETE:
            active.clear_cells()
            _changed()
        _:
            if event.unicode >= 32 and not event.alt_pressed:
                _edit(String.chr(event.unicode))
            else:
                return false
    return true
