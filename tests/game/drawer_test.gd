extends SceneTree
## Isolated worker and UI checks. All fixtures are created inside this run's
## temporary island, including its own Seaside Studio project directory.
const App = preload("res://runtime/island.gd")
var OUT := ProjectSettings.globalize_path("res://../target/drawer").simplify_path()+"/"
var game
var drawer
var path := OUT.path_join("run-%s-%s" % [Time.get_ticks_usec(), randi()])
var folder := ""
var checked := 0
var bad := 0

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
    await create_timer(0.64).timeout
    drawer = game.modules.drawer
    folder = game.db.project().path
    if folder.replace("\\", "/").begins_with(path):
        check(not game.db.change(game.db.pocket_resize(10)), "Reserve pockets for the project transfers")
        fixtures()
        await scenarios()
    else:
        check(false, "QA must use the disposable project")
    print("DRAWER QA: ", checked, " checks, ", bad, " failures")
    game.quittable = true
    await game.shutdown()
    quit(1 if bad else 0)

func file(name: String, data: Variant) -> void:
    var target := folder.path_join(name)
    DirAccess.make_dir_recursive_absolute(target.get_base_dir())
    var output := FileAccess.open(target, FileAccess.WRITE)
    if data is PackedByteArray:
        output.store_buffer(data)
    else:
        output.store_string(data)
    output.close()

func fixtures() -> void:
    file("Postcards/Bay view.jpg", FileAccess.get_file_as_bytes("res://assets/art/samples/Spring.bin"))
    file("Photos/Jetty.jpg", FileAccess.get_file_as_bytes("res://assets/art/samples/Pier.bin"))
    file("Footage/Arriving at the island.mp4", FileAccess.get_file_as_bytes("res://assets/art/samples/Tour.bin"))
    file("Recordings/Birds.ogg", FileAccess.get_file_as_bytes("res://assets/art/samples/Tidepool.bin"))
    file("Print studio/Cabin.obj", "v 1 0 0\nv 0 1 0\nv 0 0 1\nf 1 2 3\n")
    file("Reports/Boat schedule.pdf", "%PDF-1.4\n%EOF")
    file("Projects/Dock layout.csv", "Pier,Year\r\nEast,1981\r\n")
    file("Field notes/Fern list.md", "Ferns at the south pier\n")
    file("src/App.rs", "fn main() {}\n")
    file("src/docks.ts", "const bays = 18;\n")
    file("Inbox/Harbour.eml", "Subject: Tide notes\n\nLow tide at midday.")
    file("Backups/Installer.zip", PackedByteArray([0,1,0,6,10,0,201]))
    file("Weather/Measurements.csv", "Hour,Rain\n17,14\n")
    file("Print studio/Weather station.obj", "v 0 0 0\n")
    file("Stationery/Work log.txt", "Ready")
    file("Weather/Work log.txt", "Different file")
    for name in [".git/HEAD", ".env", "private_key.pem", "Secrets/Notes.md", "dist/art.jpg", "node_modules/a/index.js", "service-account.json", "cache.txt"]:
        file(name, "fixture")
    file(".gitignore", "cache.txt\n")

func settle() -> void:
    await create_timer(0.22).timeout
    if DisplayServer.get_name() == "headless":
        await process_frame
    else:
        await RenderingServer.frame_post_draw

func capture(tag: String) -> void:
    await settle()
    if DisplayServer.get_name() != "headless":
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


func idle() -> bool:
    for i in 340:
        if game.mode == "drawer" and not drawer.loading and not drawer.busy() and not drawer.preview_job and drawer.timer.is_stopped():
            await process_frame
            return true
        await create_timer(0.03).timeout
    check(false, "Drawer completed the pending operation")
    return false

func choose(name: String) -> void:
    var tile: Button = drawer.cards.get(name)
    check(tile != null, "Select " + name)
    if tile:
        await hit(tile.get_global_rect().get_center())

func find_text(term: String) -> void:
    drawer.controls.search.text = term
    drawer.controls.search.text_changed.emit(term)
    await idle()

func destination(value: String) -> void:
    drawer.controls.folder.text = value
    drawer.controls.folder.text_changed.emit(value)
    await process_frame

func in_holder(holder: String, filename: String) -> String:
    for item in game.db.inside(holder):
        if item.get("filename") == filename:
            return item.id
    return ""

func content(id: String) -> String:
    var item: Dictionary = game.db.objects[id]
    return path.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)

func identical(first: String, second: String) -> bool:
    return FileAccess.file_exists(first) and FileAccess.file_exists(second) and FileAccess.get_sha256(first) == FileAccess.get_sha256(second)

func label_words() -> String:
    var all := ""
    if is_instance_valid(drawer.modal):
        for label in drawer.modal.find_children("*", "Label", true, false):
            all += label.text + " "
    return all

func scenarios() -> void:
    game.open("computer", {"id": "shore"})
    await settle()
    await click("Project files")
    if not await idle():
        return
    check(drawer.records.size() == 16 and drawer.matches.size() == 16,
        "Project tray excludes hidden files, secrets, generated output and ignored paths")
    check(is_instance_valid(game.ui._window_panel) and game.ui._window_panel.is_ancestor_of(drawer.controls.well),
        "Drawer artwork and controls animate as one game window")
    check(drawer.controls.pin.tooltip_text.contains("live project file") and drawer.controls.pin.tooltip_text.contains("copy"),
        "Source pins explain the difference between a live file and a copy")
    await capture("project")
    check(drawer.holder == "bag" and drawer.importing, "Default destination is Pockets")
    await click("Next page")
    check(drawer.page == 1 and drawer.cards.size() == 4, "Next page is a flat final tray")
    await click("Select page")
    check(drawer._picked().size() == 4, "Select every file in the visible tray")
    await click("Deselect page")
    check(drawer._picked().is_empty(), "Deselect just this tray")
    await click("Previous page")
    await click("Name")
    check(drawer.large_first and drawer.matches[0].bytes >= drawer.matches[1].bytes, "Largest files first")
    await click("Size")
    await click("3D")
    check(drawer.matches.size() == 2 and drawer.matches[0].kind == "model", "Find 3D models in project")
    await click("Documents")
    check(drawer.matches.size() == 7 and drawer.matches[0].kind == "pdf", "Documents include sheets and reports")
    await click("Code")
    check(drawer.matches.size() == 2 and drawer.matches[0].kind == "code", "Source files")
    await click("Video & audio")
    check(drawer.matches.size() == 2, "Tapes and records")
    await click("All")
    await key(KEY_F, true)
    check(drawer.controls.search.has_focus(), "Ctrl+F focuses file search")
    await find_text("WEATHER\\   WORK")
    check(drawer.matches.size() == 1 and drawer.matches[0].relative == "Weather/Work log.txt",
        "Multi-word search resolves identical filenames by relative path")
    await key(KEY_DOWN)
    await key(KEY_SPACE)
    check(drawer._picked().size() == 1 and drawer._picked().has("Weather/Work log.txt"), "Keyboard selection")
    # A disconnected folder must be read again. Resetting filters only
    # reuses the failed result and discards the player's query.
    drawer.project = folder.path_join("disconnected")
    await key(KEY_F5)
    await idle()
    check(not drawer.fetch_error.is_empty() and button("Retry") != null and button("Clear filters") == null,
        "An unavailable project offers Retry instead of clearing filters")
    check(drawer.controls.go.disabled and drawer.controls.pin.disabled, "Block transfers until the folder is available")
    drawer.project = folder
    await click("Retry")
    await idle()
    check(drawer.fetch_error.is_empty() and drawer.matches.size() == 1 and drawer.records.size() == 16
        and drawer.controls.search.text == "WEATHER\\   WORK" and drawer._picked().has("Weather/Work log.txt")
        and not drawer.controls.go.disabled, "Retry reads the project again and keeps the query and unchanged selection")
    check(drawer.controls.search.has_focus(), "Retry leaves keyboard focus inside the drawer")
    await click("Clear")
    await find_text("unmatched")
    check(drawer.matches.is_empty(), "Search with no matches")
    await click("Clear filters")
    await settle()
    check(drawer.controls.search.has_focus() and drawer.matches.size() == 16, "Clear filters restores the tray and search focus")
    var before: int = game.db.objects.size()
    await click("Preview photos")
    await idle()
    check(drawer.previews.size() == 2 and game.db.objects.size() == before, "Preview reads only this tray without copying files")
    await choose("Postcards/Bay view.jpg")
    await choose("Reports/Boat schedule.pdf")
    await choose("src/App.rs")
    check(drawer._picked().size() == 3, "Three files selected")
    await capture("picked")
    await click("Hide previews")
    check(drawer.previews.is_empty(), "Hiding previews drops project image data")
    await click("Copy to Pockets")
    check(drawer.busy() and drawer.modal_kind == "sending", "Background queue starts on explicit copy")
    var transfer_layer: Control = drawer.modal
    check(str(game.modules.options._warnings()).contains("Project files"), "Active transfer triggers quit warning")
    if not await idle():
        return
    check(drawer.modal_kind == "result" and label_words().contains("3 of 3 copied to Pockets"), "Completed three copies")
    check(is_instance_valid(transfer_layer) and drawer.modal == transfer_layer and button("Done") != null and
        button("Done").has_focus(), "One transfer dialog updates in place and focuses Done")
    await capture("receipt")
    var photo := in_holder("bag", "Bay view.jpg")
    var report := in_holder("bag", "Boat schedule.pdf")
    var source := in_holder("bag", "App.rs")
    if not photo or not source or not report:
        check(false, "Missing copy")
        return
    check(game.db.objects[photo].kind == "photo" and game.db.objects[report].kind == "pdf" and game.db.objects[source].kind == "code",
        "Project files become the correct physical island props")
    check(identical(folder.path_join("Postcards/Bay view.jpg"), content(photo)), "Photo copied byte-for-byte")
    check(FileAccess.file_exists(game.db.image_path(game.db.objects[photo])), "The photo has a real preview")
    check(identical(folder.path_join("src/App.rs"), content(source)), "Source file intact")
    await click("Done")
    check(drawer.controls.search.has_focus(), "Finishing returns to search when the transfer control was rebuilt")
    await click("Island files")
    await idle()
    await capture("island")
    await choose(photo)
    await choose(source)
    await destination("../outside")
    await click("Review export")
    check(drawer.modal_kind.is_empty() and not DirAccess.dir_exists_absolute(path.path_join("outside")),
        "Traversal rejected before export")
    await destination("Deliveries/This week")
    await click("Review export")
    check(drawer.modal_kind == "review" and not DirAccess.dir_exists_absolute(folder.path_join("Deliveries")),
        "Review never writes until confirmed")
    check(button("Cancel").has_focus(), "Export starts on Cancel")
    var hints: Array = drawer.modal.find_children("*", "Label", true, false).filter(func(label): return label.tooltip_text != "")
    check(hints.size() >= 3 and hints.all(func(label): return label.get_mouse_filter_with_override() == Control.MOUSE_FILTER_PASS),
        "The destination and each export file expose their full path or name on hover")
    await key(KEY_TAB, false, true)
    check(button("Copy to project").has_focus(), "Review keeps reverse tab navigation inside its actions")
    await key(KEY_TAB)
    check(button("Cancel").has_focus(), "Tab wraps back to Cancel")
    await key(KEY_F, true)
    check(game.mode == "drawer" and drawer.modal_kind == "review" and button("Cancel").has_focus(),
        "Search shortcuts cannot open another page over a confirmation")
    if game.mode != "drawer": return
    await hit(drawer.controls.inward.get_global_rect().get_center())
    check(not drawer.importing and drawer.modal_kind == "review", "Review blocks clicks on the tray behind it")
    await capture("review")
    await click("Cancel")
    check(drawer.controls.go.has_focus(), "Cancel returns to Review export")
    check(drawer._picked().size() == 2 and not DirAccess.dir_exists_absolute(folder.path_join("Deliveries")),
        "Cancel preserves selections without project writes")
    await click("Review export")
    await click("Copy to project")
    await idle()
    check(identical(folder.path_join("Deliveries/This week/Bay view.jpg"), content(photo)), "Binary export to nested project folder")
    check(identical(folder.path_join("Deliveries/This week/App.rs"), content(source)), "Code export to nested project folder")
    await click("Done")
    await choose(source)
    file("Deliveries/This week/App.rs", "new project changes")
    await click("Review export")
    await click("Copy to project")
    await idle()
    check(identical(folder.path_join("Deliveries/This week/App (2).rs"), content(source)), "Collision receives a numbered name")
    check(FileAccess.get_file_as_string(folder.path_join("Deliveries/This week/App.rs")) == "new project changes",
        "Existing bytes remain untouched")
    check(label_words().contains("New name"), "Receipt highlights renamed output")
    await capture("renamed")
    await click("Done")
    await click("Project files")
    await idle()
    await find_text("Dock layout")
    await choose("Projects/Dock layout.csv")
    file("Projects/Dock layout.csv", "newer,content\n255,different\n")
    await click("Copy to Pockets")
    await idle()
    check(label_words().contains("project file changed") and in_holder("bag", "Dock layout.csv").is_empty(),
        "Changed project file requires reselection")
    await capture("changed")
    await click("Done")
    await usb_scenarios()
    await cancellation()

func usb_scenarios() -> void:
    game.close_all()
    game.open("computer", {"id": "shore"})
    await settle()
    await click("Project files")
    await idle()
    check(drawer.holder == "bag" and drawer._drives().is_empty(), "Project files at a desk copies to Pockets")
    game.close_all()
    game.open("storage", {"id": "pocket_usb"})
    await settle()
    await click("Project files")
    await idle()
    check(drawer.holder == "pocket_usb", "Project files opened from the drive targets that drive")
    await click("Change destination")
    check(button("Here").has_focus(), "The destination list starts on the current destination")
    await capture("drives")
    await click("Choose")
    check(drawer.holder == "bag", "Can switch back to Pockets")
    check(button("Change destination").has_focus(), "Changing the destination restores its rebuilt button")
    await click("Change destination")
    await click("Choose")
    check(drawer.holder == "pocket_usb", "Can switch back to the opened drive")
    await click("3D")
    await choose("Print studio/Cabin.obj")
    await click("Video & audio")
    await choose("Footage/Arriving at the island.mp4")
    await choose("Recordings/Birds.ogg")
    check(drawer._picked().size() == 3, "Selections survive filters")
    await capture("usb")
    await click("Copy to USB")
    await idle()
    var film := in_holder("pocket_usb", "Arriving at the island.mp4")
    var record := in_holder("pocket_usb", "Birds.ogg")
    var mesh := in_holder("pocket_usb", "Cabin.obj")
    if not film or not record or not mesh:
        check(false, "Missing drive file")
        return
    check(game.db.objects[film].kind == "tape" and game.db.objects[record].kind == "disc" and game.db.objects[mesh].kind == "model",
        "Tape, record and model live directly on the drive")
    check(identical(content(film), folder.path_join("Footage/Arriving at the island.mp4")), "Large video preserved exactly")
    await click("Open USB")
    await settle()
    check(game.mode == "storage" and game.args.id == "pocket_usb", "Receipt opens the physical USB")
    await click("Project files")
    await idle()
    check(not drawer.importing and drawer.usb_only and drawer.matches.size() == 3, "USB opens to its own exportable media")
    await choose(film)
    await click("Review export")
    await click("Copy to project")
    await idle()
    check(identical(folder.path_join("Arriving at the island.mp4"), content(film)), "USB can export video directly to project root")
    await click("Done")
    await click("On USB")
    check(drawer.matches.size() > 3, "Can choose files elsewhere on the island")
    game.close_all()

func cancellation() -> void:
    game.open("drawer", {"id":"pocket_usb","from_island":false})
    await idle()
    await click("Change destination")
    await click("Choose")
    await click("Select page")
    check(drawer._picked().size() == 12, "Select a full tray")
    # Twelve files exceed even the largest pocket bar. Use the open drive
    # for a queue large enough to exercise cancellation.
    check(drawer.controls.go.disabled, "A full tray cannot overflow Pockets")
    await click("Change destination")
    await click("Choose")
    await click("Copy to USB")
    await click("Cancel transfer")
    await idle()
    check(drawer.modal_kind == "result" and label_words().contains("Transfer stopped") and drawer._picked().size() > 0,
        "Cancel stops the queue and keeps pending selections")
    var root_dir := DirAccess.open(path.path_join("Objects"))
    var leftovers := false
    for item in root_dir.get_directories():
        if item.ends_with(".part"):
            leftovers = true
    check(not leftovers, "No unfinished island copy remains")
    await click("Done")
    await click("Clear")
    await click("Change destination")
    await click("Choose")
    check(drawer.holder == "bag", "Return to Pockets for the background copy")
    await find_text("Measurements")
    await choose("Weather/Measurements.csv")
    # Switch projects before the next frame can dispatch the worker reply.
    drawer._review()
    check(drawer.busy(), "Start a background copy in Seaside Studio")
    game.close_all()
    game.db.active = "paper"
    game.open("drawer")
    check(drawer.modal_kind.is_empty(), "Another corner never sees the transfer in progress")
    await idle()
    check(in_holder("bag", "Measurements.csv") != "", "Closing the drawer keeps an explicit transfer running")
    check(drawer.modal_kind.is_empty(), "A completed receipt stays with the original corner")
    game.close_all()
    game.db.projects["alias"] = game.db.projects.studio.duplicate(true)
    game.db.active = "alias"
    game.open("drawer")
    await idle()
    check(drawer.modal_kind.is_empty(), "Corners sharing a folder still have separate receipts")
    game.close_all()
    game.db.active = "studio"
    game.db.projects.erase("alias")
    game.open("drawer")
    await idle()
    check(drawer.modal_kind == "result" and label_words().contains("Measurements.csv"),
        "Returning shows the completed transfer receipt")
    await click("Done")
    game.close_all()

