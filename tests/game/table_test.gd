extends SceneTree
## Isolated in-engine QA. Files are generated under target/tables. Replace
## only the clipboard boundary so these tests never read or replace yours.
const App = preload("res://runtime/island.gd")
const Sheet = preload("res://features/table/sheet.gd")
var OUT := ProjectSettings.globalize_path("res://../target/tables").simplify_path()+"/"
var game
var table
var path := OUT.path_join("case-%s-%s" % [Time.get_ticks_usec(), randi()])
var checked := 0
var bad := 0
var clip := ""

func _initialize() -> void:
    call_deferred("run")

func check(condition: bool, message: String) -> void:
    checked += 1
    if condition:
        print("PASS ", message)
    else:
        bad += 1
        printerr("FAIL ", message)

func run() -> void:
    DirAccess.make_dir_recursive_absolute(path)
    game = App.new()
    game.qa_path = path
    root.add_child(game)
    await game.started
    for i in 150:
        if not game.service.first_install:
            break
        await create_timer(0.04).timeout
    await create_timer(0.63).timeout
    # Welcome media can occupy every starter pocket. Leave room for the
    # two imported sheets and copies used below, just as the UI suites do.
    check(not game.db.change(game.db.pocket_resize(10)), "Reserve pockets for the table fixtures")
    table = game.modules.table
    table.write_clipboard = func(text: String): clip = text
    table.read_clipboard = func(): return clip
    logic()
    await scenarios()
    if "--stress-table" in OS.get_cmdline_user_args():
        await stress()
    print("TABLE QA: ", checked, " checks, ", bad, " failures")
    game.quittable = true
    await game.shutdown()
    quit(1 if bad else 0)

func sample() -> String:
    var plants := [
        ["Lavender", "Violet", "Prune", "Cut back after flowering"],
        ["Dahlia", "Apricot", "Tie stems", "Add a second support"],
        ["Sweet pea", "Peach", "Collect seeds", "Save pods for next season"],
        ["Rosemary", "Blue", "Harvest", "For the kitchen garden"],
        ["Poppy", "Coral", "Thin", "Leave the largest blooms"],
        ["Anemone", "Indigo", "Water", "Shade at midday"],
        ["Sunflower", "Gold", "Transplant", "Space each plant 30 cm apart"],
        ["Hydrangea", "Sky blue", "Feed", "Check soil acidity"],
        ["Cosmos", "Blush", "Collect seeds", "Use paper envelopes"],
        ["Foxglove", "Lilac", "Plant out", "Partial shade"],
        ["Borage", "Blue", "Thin", "Attracts pollinators"],
        ["Nasturtium", "Orange", "Harvest", "Share with the cafe"]
    ]
    var text := "\ufeff\"Plot\",Plant,Colour,On hand,Target,Next task,Notes,Week,Delivery,Marker\r\n"
    for i in 48:
        var p: Array = plants[i % plants.size()]
        text += "%s%02d,%s,%s,%d,%d,%s,%s,%s,%s,%s\r\n" % [
            String.chr(65 + i / 6), i % 6 + 1, p[0], p[1], (i * 23 + 5) % 31, 15 + i % 9,
            p[2], p[3], 8 + i / 6, "Wednesday" if i % 2 else "Friday", "Plan-%02d" % i]
    return text

func deliver(filename: String, text: String) -> String:
    var file := FileAccess.open(path.path_join(filename), FileAccess.WRITE)
    file.store_string(text)
    file.close()
    game.service.queue_import(PackedStringArray([path.path_join(filename)]))
    for i in 180:
        for item in game.db.inside("bag"):
            if item.get("filename", "") == filename:
                check(item.kind == "sheet", "Real spreadsheet prop for " + filename)
                return item.id
        await create_timer(0.035).timeout
    check(false, "Timed out importing " + filename)
    return ""

func loaded(id: String) -> bool:
    for i in 170:
        if table.active and table.active.id == id:
            break
        await create_timer(0.03).timeout
    var okay: bool = game.mode == "table" and table.active and table.active.id == id and is_instance_valid(table.grid)
    check(okay, "Table loaded · " + game.db.title(id))
    if not okay:
        await capture("error")
    else:
        await settle()
    return okay

func settle() -> void:
    await create_timer(0.22).timeout
    await RenderingServer.frame_post_draw

func capture(tag: String) -> void:
    await settle()
    root.get_texture().get_image().save_png(OUT + tag + ".png")
    var overflow := []
    bounds(game.ui.overlay, root.get_visible_rect(), overflow)
    check(overflow.is_empty(), "Controls fit · " + tag)
    if overflow:
        print(overflow.slice(0, 6))

func bounds(c: Control, area: Rect2, overflow: Array) -> void:
    if not c.is_visible_in_tree():
        return
    if not area.grow(1.0).encloses(c.get_global_rect()):
        overflow.append([c.get_class(), c.get_global_rect()])
    if c is ScrollContainer or c is TextEdit:
        return
    for child in c.get_children():
        if child is Control:
            bounds(child, area, overflow)

func button(key: String) -> Button:
    for btn in game.ui.overlay.find_children("*", "Button", true, false):
        if btn.is_visible_in_tree() and (btn.text == key or btn.tooltip_text == key):
            return btn
    return null

func click(key: String) -> void:
    await process_frame
    var target := button(key)
    check(target != null, "Find " + key)
    if target:
        await hit(target.get_global_rect().get_center())

func press(p: Vector2, down: bool, twice := false) -> void:
    var event := InputEventMouseButton.new()
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = down
    event.position = p
    event.global_position = p
    event.double_click = twice
    root.push_input(event, true)

func hit(p: Vector2, double := false) -> void:
    motion(p)
    await process_frame
    press(p, true, double)
    await process_frame
    press(p, false)
    await process_frame

func motion(p: Vector2, delta := Vector2.ZERO, mask := 0) -> void:
    var event := InputEventMouseMotion.new()
    event.position = p
    event.global_position = p
    event.relative = delta
    event.button_mask = mask
    root.push_input(event, true)

func center(x: int, y: int) -> Vector2:
    return table.grid.global_position + table.grid.rect_of(Vector2i(x, y)).get_center()

func drag(start: Vector2, end: Vector2) -> void:
    motion(start)
    await process_frame
    press(start, true)
    await process_frame
    motion(end, end - start, MOUSE_BUTTON_MASK_LEFT)
    await process_frame
    press(end, false)
    await process_frame

func key(code: Key, ctrl := false, shift := false, text := "") -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.pressed = down
        event.ctrl_pressed = ctrl
        event.shift_pressed = shift
        if text:
            event.unicode = text.unicode_at(0)
        root.push_input(event, true)
        await process_frame

func idle() -> void:
    for i in 150:
        if table.active and table.active.pending == "":
            break
        await create_timer(0.03).timeout
    await process_frame

func open_table_named(filename: String) -> void:
    await settle()
    for btn in table.modal.find_children("*", "Button", true, false):
        if btn.text != "Open":
            continue
        for label in btn.get_parent().find_children("*", "Label", true, false):
            if label.text == filename:
                check(true, "Open the row for " + filename)
                await hit(btn.get_global_rect().get_center())
                return
    check(false, "Missing row for " + filename)

func scenarios() -> void:
    var gift: Dictionary = game.db.objects.get("gift_table", {})
    check(gift.get("holder") == "bookcase" and gift.get("filename") == "Garden plan.csv",
        "Welcome table is on the bookcase")
    if gift:
        game.open("item", {"id": gift.id})
        await click("Edit table")
        if not await loaded(gift.id):
            return
        check(table.active.value(1, 1) == "Lupine" and table.active.width == 6,
            "Bundled garden plan has its actual data")
        await capture("garden")
        game.close_all()
    var first := await deliver("Greenhouse planting plan.csv", sample())
    var other := await deliver("Costs.tsv", "Item\tGrams\tDescription\nSeeds\t001\t\"Moss\tand water\"\n")
    if not first or not other:
        return
    game.use(first)
    if not await loaded(first):
        return
    await capture("table")
    await drag(center(3, 2), center(4, 6))
    check(table.active.address() == "D3:E7", "Drag selects a rectangle")
    await capture("selection")
    await key(KEY_C, true)
    check(clip.count("\t") == 5 and clip.count("\r\n") == 4, "Ctrl+C produces tabular clipboard data")
    await key(KEY_F, true)
    check(game.mode == "table" and table.search.has_focus(), "Ctrl+F goes to table search")
    table.search.text = "Lavender"
    table.search.text_changed.emit(table.search.text)
    await capture("found")
    check(table.active.matches.size() == 4 and table.active.active() == "Lavender", "Case-insensitive search locates a real value")
    var old_match: Vector2i = table.active.cursor
    await key(KEY_F3)
    check(table.active.cursor.y > old_match.y, "Find next match")
    await key(KEY_F3, false, true)
    check(table.active.cursor == old_match, "Reverse search")
    await key(KEY_F3)
    await key(KEY_F3)
    var header_y: float = table.grid.rect_of(Vector2i.ZERO).position.y
    check(table.grid.v.value > 0 and is_equal_approx(header_y, table.grid.TOP), "Header stays pinned when searching far down")
    await capture("scrolled")
    await key(KEY_ESCAPE)
    await click("Tables")
    await capture("switcher")
    await key(KEY_ESCAPE)
    await navigation()
    await editing(first, other)

func logic() -> void:
    var sheet := Sheet.new()
    sheet.load_data({"id": "test", "asset": "copy"}, {"rows": [["Name", "N"], ["A", "10"], ["B", "2"], ["C", "2"], ["D"]],
        "hash": "test", "style": {}, "name": "Plan.csv"})
    check(Sheet.letter(0) == "A" and Sheet.letter(25) == "Z" and Sheet.letter(26) == "AA" and Sheet.letter(511) == "SR",
        "Column letters cover all supported columns")
    check(sheet.locate("b2") and sheet.active() == "10" and not sheet.locate("A0"), "Address navigation is bounded")
    sheet.sort_records(true)
    check(sheet.rows == [["Name", "N"], ["B", "2"], ["C", "2"], ["A", "10"], ["D"]], "Stable numeric sort with blanks last")
    check(sheet.save_args(false).origins == [0, 2, 3, 1, 4], "Sorted records keep their lexical origin")
    sheet.history(false)
    check(sheet.active() == "10" and not sheet.dirty(), "Undo restores the exact saved revision")
    sheet.append_row()
    sheet.append_column()
    check(sheet.rows.size() == 6 and sheet.width == 3, "Row and column appended")
    sheet.history(false)
    sheet.history(false)
    check(sheet.rows.size() == 5 and sheet.origins.size() == 5 and sheet.width == 2 and sheet.rows[-1].size() == 1,
        "Undo keeps ragged rows and stable origin IDs")
    sheet.history(true)
    sheet.history(true)
    check(sheet.rows.size() == 6 and sheet.origins.size() == 6 and sheet.width == 3, "Redo restores structural changes")
    check(sheet.put(Vector2i(Sheet.MAX_COLS, 0), [["no"]]) == Sheet.LIMIT, "Reject out-of-bounds paste")
    check(sheet.put(Vector2i.ZERO, [["x".repeat(Sheet.MAX_FIELD + 1)]]) == Sheet.FIELD_LIMIT, "Reject oversized cell")
    sheet.put(Vector2i(1, 1), [["Yellow\tgreen", "two\nlines"], ["007", '"b"']])
    check(sheet.clipboard_text() == "\"Yellow\tgreen\"\t\"two\nlines\"\r\n007\t\"\"\"b\"\"\"",
        "Multiline clipboard escaping is reversible")
    sheet.clear_cells()
    check(sheet.value(1, 1) == "" and sheet.value(2, 2) == "", "Range clear")
    sheet.history(false)
    check(sheet.value(1, 1) == "Yellow\tgreen", "Undo range clear")

func navigation() -> void:
    await key(KEY_HOME, true)
    check(table.active.address() == "A1", "Ctrl+Home returns to the first cell")
    await key(KEY_END, true)
    check(table.active.address() == "J49" and table.grid.h.value > 0, "Ctrl+End reveals the last data cell")
    await key(KEY_HOME, true)
    await key(KEY_G, true)
    check(table.address.has_focus(), "Ctrl+G focuses the address box")
    table.address.text = "C3"
    await key(KEY_ENTER)
    check(table.active.address() == "C3", "Address box jumps to a cell")
    await key(KEY_RIGHT, false, true)
    check(table.active.address() == "C3:D3", "Shift+arrow extends the selection")
    await key(KEY_TAB, false, true)
    check(table.active.address() == "C3", "Shift+Tab moves left without opening the phone")
    await key(KEY_PAGEUP)
    check(table.active.cursor.y == 0, "Page Up clamps to first row")
    await key(KEY_PAGEDOWN)
    check(table.active.cursor.y > 10, "Page Down moves a viewport")
    await key(KEY_HOME, true)
    var width: float = table.active.sizes[0]
    var at: Vector2 = table.grid.global_position + Vector2(table.grid.NUM + width, 17)
    await drag(at, at + Vector2(42, 0))
    check(absf(table.active.sizes[0] - width - 42.0) < 2.0, "Column boundary drag resizes")
    await click("Header")
    check(not table.active.header, "Unpin the first row")
    await click("Header")
    check(table.active.header, "Restore the heading record")
    await hit(center(3, 1))
    await click("Sort")
    check(table.active.value(3, 1) == "0" and table.active.value(3, 0) == "On hand", "Toolbar sorts whole records under the heading")
    await key(KEY_Z, true)
    check(table.active.value(3, 1) == "5", "Keyboard undo sort")

func native_file(id: String) -> String:
    var item: Dictionary = game.db.objects[id]
    return path.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)

func raw(id: String) -> String:
    return FileAccess.get_file_as_bytes(native_file(id)).get_string_from_utf8()

func editing(first: String, other: String) -> void:
    await hit(center(1, 2), true)
    check(table.entry.has_focus(), "Double-click enters cell editing")
    table.entry.text = "Mallow"
    await process_frame
    await key(KEY_ENTER)
    check(table.active.value(1, 2) == "Mallow" and table.active.address() == "B4", "Enter commits and moves down")
    await key(KEY_X, false, false, "x")
    await key(KEY_Y, false, false, "y")
    await key(KEY_ESCAPE)
    check(table.active.value(1, 3) == "Sweet pea" and game.mode == "table", "Escape cancels only the current edit")
    await key(KEY_Y, false, false, "y")
    await key(KEY_E, false, false, "e")
    await key(KEY_TAB)
    check(table.active.value(1, 3) == "ye" and table.active.address() == "C4", "Typing directly replaces a cell")
    await key(KEY_Z, true)
    check(table.active.value(1, 3) == "Sweet pea", "Ctrl+Z restores prior text")
    await key(KEY_Y, true)
    check(table.active.value(1, 3) == "ye", "Ctrl+Y restores edit")
    await key(KEY_Z, true)
    await hit(center(3, 2))
    clip = "12\t0010\r\n\"two\nlines\"\t=2+2\r\n"
    await key(KEY_V, true)
    await idle()
    check(table.active.address() == "D3:E4" and table.active.value(3, 3) == "two\nlines" and table.active.value(4, 3) == "=2+2",
        "Spreadsheet paste preserves multiline and formula-looking literal text")
    await key(KEY_C, true)
    check(clip == "12\t0010\r\n\"two\nlines\"\t=2+2", "Clipboard round trip preserves leading zeros")
    await key(KEY_DELETE)
    check(table.active.value(4, 3) == "", "Delete clears a range")
    await key(KEY_Z, true)
    check(table.active.value(4, 3) == "=2+2", "Undo restores literal cell text")
    await click("Row")
    check(table.active.rows.size() == 50 and table.active.address() == "A50", "Add row via toolbar")
    await click("Column")
    check(table.active.width == 11 and table.active.address() == "K1", "Add column via toolbar")
    await key(KEY_Z, true)
    await key(KEY_Z, true)
    await key(KEY_HOME, true)
    await capture("editing")
    check(table.dirty() and game.modules.options.has_pending_work(), "Unsaved tables participate in the quit warning")
    await key(KEY_S, true)
    await idle()
    var saved := raw(first)
    check(not table.dirty() and saved.contains("Mallow") and saved.contains("0010") and saved.contains('"two\nlines"') and saved.contains("=2+2"),
        "Ctrl+S saves literal values on the island")
    check(saved.contains("\"Plot\",Plant") and saved.ends_with("\r\n"), "Original quoting and CRLF survive a save")
    check(FileAccess.get_file_as_bytes(path.path_join("Greenhouse planting plan.csv")) == sample().to_utf8_buffer(),
        "The imported original is byte-for-byte unchanged")
    check(game.db.objects[first].bytes == FileAccess.get_file_as_bytes(native_file(first)).size(), "Pocket size metadata follows the saved file")
    await hit(center(1, 1), true)
    check(table.active.address() == "B2" and table.entry.has_focus(), "Home also resets the vertical scroll below a pinned header")
    table.entry.text = "Draft marigold"
    await process_frame
    game.use(other)
    if not await loaded(other):
        return
    check(table.active.value(2, 1) == "Moss\tand water" and table.active.value(1, 1) == "001", "TSV quoted tabs and numeric text")
    await hit(center(2, 1), true)
    check(table.active.address() == "C2" and table.entry.has_focus(), "Second sheet enters edit mode at C2")
    table.entry.text = "Second draft"
    await process_frame
    await click("Island")
    check(game.mode == "" and table.dirty(), "Closing retains the uncommitted edit")
    await key(KEY_SPACE, true)
    if not await loaded(other):
        return
    check(table.active.active() == "Second draft", "Ctrl+Space resumes the latest draft")
    await click("Tables")
    await open_table_named("Greenhouse planting plan.csv")
    if not await loaded(first):
        return
    check(table.active.value(1, 1) == "Draft marigold", "Switching tables restores independent drafts")
    await conflict(first, other)

func conflict(first: String, other: String) -> void:
    var file := FileAccess.open(native_file(first), FileAccess.WRITE)
    file.store_string("Plant,Week\nExternal change,15\n")
    file.close()
    await click("Save")
    await idle()
    check(table.active.conflict and table.controls.save.disabled and table.active.value(1, 1) == "Draft marigold",
        "Changed on disk blocks overwrite and retains the draft")
    check(raw(first).contains("External change"), "External version remains intact")
    await capture("conflict")
    await click("Reload")
    await capture("reload")
    await click("Cancel")
    check(table.active.value(1, 1) == "Draft marigold", "Cancel reload keeps edits")
    await click("Save a copy")
    for i in 170:
        if table.active and table.active.id != first:
            break
        await create_timer(0.03).timeout
    check(table.active != null and table.active.id != first and table.active.id != other and table.active.value(1, 1) == "Draft marigold",
        "Save a copy creates and opens a new managed prop")
    check(raw(first) == "Plant,Week\nExternal change,15\n", "Save a copy cannot overwrite the conflicting source")
    game.use(first)
    if not await loaded(first):
        return
    check(table.active.value(0, 1) == "External change", "Reopening original reads the external version")
    game.use(other)
    if not await loaded(other):
        return
    check(table.active.value(2, 1) == "Second draft", "Second draft survives separate Save As")
    await click("Reload")
    await click("Reload table")
    if not await loaded(other):
        return
    check(not table.dirty() and table.active.value(2, 1) == "Moss\tand water", "Explicit reload drops just the confirmed draft")
    await capture("tabbed")

func stress() -> void:
    var rows := PackedStringArray(["Plant,Code,Bed,Count,Notes"])
    for i in 49999:
        rows.append("Plant %05d,Plot-%06d,%d,%d,Record %d" % [i, i, i % 83, 50000 - i, i])
    var id := await deliver("Nursery archive.csv", "\n".join(rows))
    if id.is_empty():
        return
    var stamp := Time.get_ticks_msec()
    game.use(id)
    if not await loaded(id):
        return
    print("LARGE TABLE OPEN: ", Time.get_ticks_msec() - stamp, " ms including UI settle")
    check(table.active.rows.size() == 50000 and table.active.width == 5, "Largest supported 250,000-cell grid")
    await key(KEY_END, true)
    check(table.active.address() == "E50000" and table.active.active() == "Record 49998",
        "Last record visible immediately in the virtual grid")
    await capture("large")
    await click("Row")
    check(table.active.rows.size() == 50000 and table.notice.visible, "Appending past the limit leaves the last row intact")
    await click("Dismiss")
    await key(KEY_F, true)
    table.search.text = "Plot-042123"
    table.search.text_changed.emit(table.search.text)
    await create_timer(0.48).timeout
    check(table.active.address() == "B42125" and table.active.matches.size() == 1, "Search across 250,000 cells")
    await key(KEY_ESCAPE)
    await key(KEY_HOME, true)
    await hit(center(3, 1))
    stamp = Time.get_ticks_msec()
    var start_frame := Engine.get_process_frames()
    await click("Sort")
    await idle()
    print("LARGE TABLE SORT: ", Time.get_ticks_msec() - stamp, " ms over ", Engine.get_process_frames() - start_frame, " frames")
    check(table.active.value(3, 1) == "2" and table.active.value(3, 49999) == "50000",
        "Sort all 49,999 data records while preserving the heading")
    stamp = Time.get_ticks_msec()
    await key(KEY_S, true)
    await idle()
    print("LARGE TABLE SAVE: ", Time.get_ticks_msec() - stamp, " ms")
    check(not table.dirty() and raw(id).begins_with("Plant,Code,Bed,Count,Notes\nPlant 49998,Plot-049998"),
        "Large rectangular table saved successfully")
    game.close_all()
