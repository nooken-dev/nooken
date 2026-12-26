extends SceneTree
## In-engine research board checks. The suite never loads real browsing
## history or project data. Browser handoff is captured before making a request.
const App = preload("res://runtime/island.gd")
const Data = preload("res://features/board/cards.gd")
const Kit = preload("res://features/board/kit.gd")
var OUT := ProjectSettings.globalize_path("res://../target/board").simplify_path()+"/"
var game
var board
var path := OUT.path_join("case-%s-%s" % [Time.get_ticks_usec(), randi()])
var checked := 0
var bad := 0
var opened_url := ""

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
    for i in 160:
        if not game.service.first_install:
            break
        await create_timer(0.04).timeout
    await create_timer(0.64).timeout
    check(not game.db.change(game.db.pocket_resize(10)), "Make space for the exported notes and model")
    board = game.modules.board
    await scenarios()
    print("BOARD QA: ", checked, " checks, ", bad, " failures")
    game.quittable = true
    await game.shutdown()
    quit(1 if bad else 0)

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


func note(title: String, text: String, hue: String) -> String:
    await click("New note")
    if board.dialog != "edit":
        check(false, "Note editor")
        return ""
    board.form.title.text = title
    board.form.body.text = text
    await click(hue)
    await click("Pin note")
    await process_frame
    return board.selected

func center(uid: String) -> Vector2:
    var card := Data.find(board.current, uid)
    return board.canvas.global_position + Data.point(card) + Data.PAPER * 0.5


func card_id(item: String) -> String:
    for card in board.current.cards:
        if card.get("item") == item:
            return card.uid
    return ""

func edit_position(uid: String, to: Vector2) -> void:
    await drag(center(uid), board.canvas.global_position + to + Data.PAPER * 0.5)
    await process_frame

func thread(first: String, second: String) -> void:
    await hit(center(first))
    await click("Thread")
    check(board.joining == first, "Choose another card to connect")
    await hit(center(second))

func choose_from_list(query: String, action: String) -> void:
    board.form.search.text = query
    board.form.search.text_changed.emit(query)
    await process_frame
    await click(action)

func markdown_item() -> Dictionary:
    for item in game.db.inside("bag"):
        if item.get("filename", "").begins_with("Board - ") and item.filename.ends_with(".md"):
            return item
    return {}

func item_text(item: Dictionary) -> String:
    var file := path.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)
    return FileAccess.get_file_as_string(file)

func logic() -> void:
    check(Data.url_ok("https://example.org/a?q=1#fragment") and Data.url_ok("http://127.0.0.1:8000/desk"),
        "HTTP sources support ordinary pages and local work")
    for value in ["javascript:alert(1)", "file:///C:/data", "data:text/html,test", "https://bad@site.test", 
            "https://example.org\n#Injected", "http:///what", "https://example.org:99011"]:
        check(not Data.url_ok(value), "Reject unsafe or malformed website address")
    var data := Data.empty()
    for i in 42:
        var card := Data.new_card(game.db, "note")
        card.title = "Idea %d" % (i + 1)
        Data.place(data, card, Data.next_page(data))
    check(Data.pages(data) == 3 and Data.visible(data, 0).size() == 20 and Data.visible(data, 2).size() == 2,
        "Additional sheets appear without displacing existing cards")
    Data.move_to(data, data.cards[-1].uid, Vector2(9999, -22))
    var p := Data.point(data.cards[-1])
    check(p.y >= Data.MARGIN.y and p.x + Data.PAPER.x <= Data.SIZE.x - Data.MARGIN.x, "Dragging stays inside the cork")
    Data.remove(data, data.cards[-1].uid)
    Data.remove(data, data.cards[-1].uid)
    check(Data.pages(data) == 2 and data.page == 1, "Deleting the last card removes an empty sheet")
    for i in 160:
        var card := Data.new_card(game.db, "note")
        Data.place(data, card, Data.next_page(data))
    check(Data.next_page(data) == -1, "Bounded full board declines another card")

func scenarios() -> void:
    logic()
    check(game.db.objects.has("wall_notes"), "The cottage has a research board")
    await game.enter_room("cottage")
    await settle()
    game.stage.arrive("cottage", Vector2(0.0, -0.88), PI)
    game.stage.snap_view()
    await settle()
    game.use("wall_notes")
    await capture("empty")
    if game.mode != "board":
        check(false, "Open the board from its real-world prop")
        return
    check(board.canvas.paper_styles.all(func(style): return style.shadow_size == 0),
        "Every card color uses a flat surface")
    board.canvas.grab_focus()
    check(board.canvas.has_focus(true) and board.canvas.accessibility_name == "Research board" and
        board.canvas.accessibility_description == "Sheet 1 / 1",
        "A keyboard user reaches a named canvas with the current sheet")
    var opener := button("New note")
    opener.grab_focus()
    await key(KEY_ENTER)
    check(board.dialog == "edit" and board.form.title.has_focus(), "Open a note with keyboard focus in its title")
    check(opener.get_focus_mode_with_override() == Control.FOCUS_NONE and
        opener.get_mouse_filter_with_override() == Control.MOUSE_FILTER_IGNORE, "A note keeps the cork and toolbar inactive")
    await key(KEY_TAB, false, true)
    await key(KEY_TAB, false, true)
    check(button("Pin note").has_focus(), "Shift+Tab wraps inside the note")
    await key(KEY_TAB)
    check(button("Close dialog").has_focus(), "Tab returns to the first dialog control")
    await key(KEY_ESCAPE)
    check(board.dialog == "" and opener.has_focus(), "Escape closes only the note and restores its opener")
    var desired := Vector2(315, 398)
    await hit(board.canvas.global_position + desired + Data.PAPER * 0.5, true)
    check(board.dialog == "edit", "Double-click blank cork to start a note at this spot")
    if board.dialog == "edit":
        board.form.title.text = "Draft card"
        board.form.body.text = "Review the agenda together"
        check(board.dirty(), "An unfinished dialog counts as pending work")
        game.close_all()
        game.use("wall_notes")
        await settle()
        check(board.dialog == "edit" and board.form.body.text == "Review the agenda together",
            "A trip to the island keeps the unfinished dialog")
        await key(KEY_S, true)
        check(not board.dirty() and Data.point(Data.find(board.current, board.selected)).distance_to(desired) < 1.6,
            "Pin at the original clicked position")
        await key(KEY_Z, true)
    var first := await note("At first light", "Meet Pip by the jetty. Bring the camera and a warm coat.", "Butter")
    check(first != "" and board.current.cards.size() == 1, "Create a sticky note")
    check(board.pin_item("gift_picture"), "Pin the framed photograph")
    var photo := card_id("gift_picture")
    var url := "https://example.org/puffin-bay"
    var quote := "Look for sea thrift along the cliffs."
    check(board.pin_page(url, "Coastal field notes", quote) and board.current.cards.size() == 3 and board.current.cards[-1].get("quote") == quote,
        "Pin a web reference with a quote and source")
    var web: String = board.selected
    check(board.pin_page(url, "Repeat", quote) and board.selected == web and board.current.cards.size() == 3,
        "Pinning the same passage again points to its card")
    check(not board.pin_page("file:///invalid") and not board.pin_item("wall_notes"), "Reject local navigation and unrelated furniture")
    await click("Pin file")
    await capture("files")
    await choose_from_list("garden plan", "Pin")
    var sheet := card_id("gift_table")
    check(not sheet.is_empty() and game.db.parent("gift_table") == "bookcase", "Pin the actual table without moving it")
    game.open("item", {"id": "gift_snap"})
    await settle()
    var pin := button("Pin to research board")
    if pin:
        var parent: Node = pin.get_parent()
        while parent and not parent is ScrollContainer:
            parent = parent.get_parent()
        if parent:
            parent.ensure_control_visible(pin)
            await settle()
    await click("Pin to research board")
    check(game.mode == "item", "Pinning from an item keeps that source visible")
    game.back()
    await settle()
    var second_photo := card_id("gift_snap")
    check(second_photo != "", "Item view pins to the current project")
    var second := await note("Where to look", "Mark the rock pools and draw the headland at low tide.", "Mint")
    board.pin_item("gift_record")
    board.pin_item("gift_code")
    var weather := await note("Weather", "Clear skies until noon. Check again at the pier.", "Apricot")
    check(board.current.cards.size() == 9, "Nine different project cards")
    await thread(first, photo)
    await thread(web, first)
    await thread(second_photo, sheet)
    check(board.current.threads.size() == 3, "Connect notes, photos and sources with thread")
    await hit(center(web))
    await capture("board")
    var before := Data.point(Data.find(board.current, weather))
    await edit_position(weather, Vector2(225, 506))
    var after := Data.point(Data.find(board.current, weather))
    check(after.distance_to(Vector2(225, 506)) < 2.0, "Pointer drag commits a physical card position")
    await key(KEY_Z, true)
    check(Data.point(Data.find(board.current, weather)) == before, "Undo a drag")
    await key(KEY_Y, true)
    check(Data.point(Data.find(board.current, weather)) == after, "Redo a drag")
    await click("Tidy")
    check(Data.point(Data.find(board.current, weather)) != after, "Tidy arranges the current sheet")
    await key(KEY_Z, true)
    await hit(center(first))
    await click("Edit note")
    await capture("edit")
    board.form.title.text = "First light"
    board.form.body.text = "Meet Pip on the jetty.\nBring a warm coat."
    await click("Lilac")
    await key(KEY_S, true)
    check(Data.find(board.current, first).title == "First light" and Data.find(board.current, first).hue == 4,
        "Edit note and change its paper")
    await click("Unpin")
    check(button("Cancel").has_focus(), "Unpin focuses the safe action")
    await click("Cancel")
    check(Data.find(board.current, first).size() > 0, "Cancelling keeps the card")
    check(button("Unpin").has_focus(), "Cancel returns focus to Unpin")
    await click("Unpin")
    await click("Remove card")
    check(not Data.find(board.current, first) and board.current.threads.size() == 1,
        "Remove a card and only its own threads")
    await key(KEY_Z, true)
    check(board.current.threads.size() == 3 and board.current.cards.size() == 9, "Undo restores notes and connections")
    await click("Web link")
    board.form.address.text = "javascript:alert(1)"
    await click("Pin link")
    check(board.dialog == "edit" and board.form.problem.visible, "Address validation in web reference form")
    check(board.form.address.has_focus(), "Invalid web links return focus to the address")
    board.form.address.text = "https://example.org/places"
    board.form.title.text = "Walking routes"
    board.form.quote.text = "Follow the footbridge to North Point."
    board.form.body.text = "Bring a tripod."
    await click("Pin link")
    check(board.current.cards.size() == 10, "Create a manual web reference")
    await key(KEY_F, true)
    await choose_from_list("sea thrift", "Show")
    check(board.selected == web, "Find a card by a cited passage")
    await click("Annotate")
    board.form.body.text = "Compare with the bloom dates in the garden plan."
    await click("Save changes")
    check(Data.find(board.current, web).quote == quote, "Private annotations do not replace the source quote")
    await capture("connected")
    var browser: Callable = game.shell_open_browser
    game.shell_open_browser = func(address: String) -> int:
        opened_url = address
        return OK
    var nested: bool = game.feeds.nested
    game.feeds.nested = false
    button("Open page").pressed.emit()
    game.feeds.nested = nested
    check(game.mode == "board" and opened_url == url, "The desktop browser gets the explicit HTTP URL")
    game.shell_open_browser = browser
    await settle()
    await hit(center(photo), true)
    check(game.mode == "photo" and game.args.id == "gift_picture", "Double-click opens the actual photo")
    game.back()
    await settle()
    await hit(center(sheet))
    var system_file: Callable = game.shell_open_file
    var opened: Array[String] = []
    game.shell_open_file = func(path: String) -> int:
        opened.append(path.replace("\\", "/").get_file())
        return OK
    await click("Open file")
    var until := Time.get_ticks_msec() + 3500
    while opened.is_empty() and Time.get_ticks_msec() < until:await process_frame
    check(game.mode == "board" and opened == [game.db.objects.gift_table.filename], "Open the actual CSV ledger in the system app from the board")
    game.shell_open_file = system_file
    await settle()
    board._open_card(card_id("gift_code"))
    check(game.mode == "item" and game.args.id == "gift_code","Code card opens its managed file details")
    var open_file: Button = game.ui.overlay.find_child("OpenFile",true,false)
    check(open_file != null,"Managed text can still be opened from item details")
    game.back()
    await settle()
    board._open_card(card_id("gift_record"))
    check(game.mode == "item" and game.args.id == "gift_record", "A loose record opens its physical media controls")
    game.back()
    await settle()
    await click("Export Markdown")
    for i in 160:
        if not board.exporting:
            break
        await create_timer(.03).timeout
    var exported := markdown_item()
    check(not exported.is_empty() and board.dialog == "saved", "Real Markdown file saved to Pockets")
    check(button("Done") != null and button("Done").has_focus(), "The Markdown receipt focuses Done")
    if exported:
        var text := item_text(exported)
        check(text.contains("First light") and text.contains("Garden plan.csv") and text.contains("North Point.jpg"),
            "Export includes actual notes and island references")
        check(text.contains("> " + quote) and text.contains(url) and text.contains("## Connections"),
            "Markdown includes citations and thread connections")
        await capture("export")
        await click("Done")
    var saved: Dictionary = game.db.prefs("projects")
    check(saved.studio.board.cards.size() == 10 and saved.studio.board.threads.size() == 3,
        "Cards persisted in the real work corner preferences")
    check(Data.point(Data.find(saved.studio.board, weather)) == after, "Exact position survives the saved representation")
    game.close_all()
    check(board.pin_page("https://example.org/library", "Library", "Separate desk", "paper"), "Pin directly into another work corner")
    check(Data.read(game.db, "paper").cards.size() == 1 and Data.read(game.db, "studio").cards.size() == 10,
        "Projects have independent board data")
    game.db.active = "paper"
    game.open("board")
    await settle()
    check(board.project == "paper" and board.current.cards.size() == 1, "Generic board follows the active project")
    game.close_all()
    game.use("wall_notes")
    await settle()
    check(board.project == "studio" and board.current.cards.size() == 10, "A placed board can stay bound to its own project")
    game.db.active = "studio"
    game.close_all()
    if game.db.parent("gift_letter") != "bag":
        check(not game.db.transfer("gift_letter", "bag"), "Assign the letter to a numbered slot before pinning")
    game.equip("gift_letter")
    game.use("wall_notes")
    await settle()
    check(game.db.hand == "gift_letter" and Data.read(game.db, "studio").cards.size() == 11,
        "Use the board with a held letter to pin a reference and keep the original")
    game.equip("")
    game.use("wall_notes")
    await settle()
    await key(KEY_Z, true)
    await model()
    game.close_all()
    await settle()
    var prop: Node3D = game.stage.nodes.wall_notes
    var paper: MeshInstance3D = prop.get_node("BoardFace")
    var pins: MultiMeshInstance3D = prop.get_node("Pushpins")
    check(paper.visible and paper.material_override.albedo_texture != null, "Closed 3D prop shows real card artwork")
    check(pins.multimesh.instance_count == 10, "Three-dimensional pushpins follow the page")
    var sample := Kit.make("board")
    var center := Vector2(0.5, 0.5)
    var stack := PackedVector2Array([center, center, center + Vector2(.027, 0.) / Kit.FACE,
        center + Vector2(0., .031) / Kit.FACE])
    Kit.display(sample, paper.material_override.albedo_texture, stack)
    var hardware: MultiMesh = sample.get_node("Pushpins").multimesh
    check(hardware.instance_count == 2 and stack.size() == 4,
        "Stacked cards keep their own anchors and share overlapping pin caps")
    check(is_equal_approx(hardware.get_instance_transform(1).origin.x, .027),
        "The top card supplies the shared pin position")
    sample.free()
    check(board.surfaces.studio.view.render_target_update_mode == SubViewport.UPDATE_DISABLED,
        "The still board does not keep rendering each frame")
    await capture("world")
    game.set_process(false)
    game.set_physics_process(false)
    game.stage.set_process(false)
    game.stage.set_physics_process(false)
    game.stage.camera.position = Vector3(0.28, 1.93, 0.78)
    game.stage.camera.look_at(Vector3(0.62, 1.01, -2.39))
    game.stage.player.hide()
    game.ui.visible = false
    await capture("close")

func model() -> void:
    if not game.plugins.plugin("puffin.snapmaker"):
        check(game.plugins.set_enabled("puffin.snapmaker",true).is_empty(),"Enable the Snapmaker fixture")
    var sample := path.path_join("Coast marker.obj")
    var file := FileAccess.open(sample, FileAccess.WRITE)
    file.store_string("v 0 0 0\nv 20 0 0\nv 0 20 0\nv 0 0 20\nf 1 3 2\nf 1 2 4\nf 1 4 3\nf 2 3 4\n")
    file.close()
    game.service.queue_import(PackedStringArray([sample]))
    var id := ""
    for i in 120:
        for item in game.db.inside("bag"):
            if item.get("filename") == "Coast marker.obj":
                id = item.id
        if id:
            break
        await create_timer(0.03).timeout
    check(id != "" and board.pin_item(id), "Import and pin an actual 3D model")
    if not id:
        return
    await settle()
    board._open_card(card_id(id))
    check(game.mode == "item" and game.args.id == id and game.ui.overlay.find_child("OpenFile", true, false) != null,
        "Board opens File details for the managed mesh")
    game.back()
    await settle()
    await key(KEY_Z, true)

