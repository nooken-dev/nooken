extends "res://qa/ui_test.gd"

const ITEM := "debug_console"
const SaveIndex := preload("res://runtime/state.gd")
const Logs := preload("res://ui/debug_console/logs.gd")
var _copied := ""


func exercise() -> void:
    _check_log_ring()
    var profiles := profile_root().path_join("debug-console-%d-%d" % [Time.get_ticks_usec(), randi()])
    _check_pocket_delivery(profiles.path_join("spare"))
    _check_terminal_output(profiles.path_join("terminal-qa.log"))
    var main_path := profiles.path_join("main")
    var existing := _legacy_save(main_path, true)
    await boot(main_path)
    var console_id := _console_id(db)
    if not console_id:
        check(false, "An existing island receives a console")
        await done()
        return
    check(db.objects[console_id].holder == db.UNNUMBERED_POCKETS
        and db.objects[console_id].slot == _first_free(existing, db.UNNUMBERED_POCKETS),
        "The console appears in Pockets when all numbered slots are occupied")
    var main_index := main_path.path_join("island.json")
    var upgraded: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(main_index))
    var unchanged: Dictionary = upgraded.objects
    unchanged.erase(console_id)
    check(JSON.stringify(unchanged) == JSON.stringify(existing), "Delivery preserves every existing item and its location")
    var revision: int = db.revision
    var saved := FileAccess.get_sha256(main_index)

    game.open("bag", {"query": db.title(console_id)})
    await create_timer(.26).timeout
    await click(game.modules.pockets.item_buttons[console_id])
    if not await tap("UseDebugConsole"): await done(); return
    check(game.mode == "debug_console" and not game.ui.overlay.find_child("DebugCommand", true, false),
        "The item opens a control panel")
    if not await tap("DebugOn"): await done(); return
    var hud: Control = game.ui.screen.find_child("DebugMonitor", true, false)
    check(hud != null and not hud.visible, "The monitor stays behind modal screens")
    game.close_all()
    await create_timer(.35).timeout
    check(hud.visible and db.prefs("settings").debug_console_on, "Diagnostics turn on for this save")
    var log_view: RichTextLabel = hud.find_child("DebugLog", true, false)
    db.settings.weather = "Rain"
    game.apply_settings()
    game.use(console_id)
    game.close_all()
    game.stage.footpath.go(Vector2(.16, 8.8))
    game.stage.footpath.cancel()
    game.stage.footpath.go(Vector2.INF)
    _sample_activity()
    print("Console QA info message")
    push_warning("Console QA warning message")
    printerr("Console QA error message")
    var logs := Logs.start() as Logs
    var original_terminal := logs._terminal.path
    var terminal_path := profiles.path_join("window-output.log")
    var transcript := FileAccess.open(terminal_path, FileAccess.WRITE)
    transcript.store_line("00:11:09.193 [ERROR] [xwayland/xwm.c:2001] xcb error: op 19:0, code 3")
    transcript.close()
    if not original_terminal:
        logs._terminal.path = terminal_path
    await create_timer(.48).timeout
    var messages := log_view.get_parsed_text()
    check("Console QA info message" in messages and "Console QA warning message" in messages,
        "Live engine output reaches the island HUD")
    if not original_terminal:
        check("[terminal] 00:11:09.193 [ERROR] [xwayland/xwm.c:2001] xcb error" in messages,
            "Binary Xwayland errors reach the island HUD")
        logs._terminal.path = original_terminal
    check("Rain" in messages and "Use  ·  Debug Console" in messages and "View  ·  Island" in messages,
        "Settings, item use and navigation produce live events")
    check("Puffin Bay" in messages and "Route started" in messages and "Route cancelled" in messages
        and "Route blocked" in messages, "Movement events include route and area context")
    check("Firefox #1" in messages and "Closed" in messages and "Reading a file" in messages
        and "qa-confidential" not in messages, "App and worker changes omit native titles and file or chat contents")
    var scroll := log_view.get_v_scroll_bar()
    await hit(log_view.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_UP)
    scroll.value = 0
    print("Message while scrolling")
    await create_timer(.35).timeout
    check(scroll.value == 0 and "Message while scrolling" not in log_view.get_parsed_text(),
        "Scrolling back freezes the reading position")
    await click(hud.find_child("DebugPause", true, false))
    check("Message while scrolling" in log_view.get_parsed_text(), "Resume catches up")
    var filter: Button = hud.find_child("DebugLogFilter", true, false)
    await click(filter)
    await click(filter)
    messages = log_view.get_parsed_text()
    check("Console QA error message" in messages and "Console QA warning message" not in messages,
        "The error filter hides warnings")
    if not original_terminal:
        check("xcb error: op 19:0, code 3" in messages, "Terminal errors appear in the Errors filter")
    await click(filter)
    await click(hud.find_child("DebugClearLog", true, false))
    check(log_view.get_parsed_text().is_empty(), "Clear log empties the monitor")
    await _manage_history(hud, log_view, profiles)
    game.open("build")
    game.build_ui._pick_category("Studio")
    await create_timer(.3).timeout
    check(hud.visible and ITEM in game.build_ui.visible_choices, "Builder offers the console in Studio with diagnostics visible")
    game.build_ui.start_search()
    await create_timer(.3).timeout
    game.build_ui._query("debug console")
    check(ITEM in game.build_ui.visible_choices, "Builder search finds the console")
    game.close_all()
    game.use(console_id)
    if not await tap("DebugReset"): await done(); return
    if not await tap("CancelQuit"): await done(); return
    check(game.mode == "debug_console" and db.revision == revision, "Reset can be cancelled")
    if not await tap("DebugReset") or not await _reopen(): await done(); return
    check(db.root == main_path and db.revision == revision and _console_id(db) == console_id,
        "Reset reloads the same profile without delivering a second console")

    check(game.ui.screen.find_child("DebugMonitor", true, false).visible, "Reset restores diagnostics")
    game.use(console_id)
    if not await tap("DebugOff"): await done(); return
    game.close_all()
    check(not game.ui.screen.find_child("DebugMonitor", true, false).visible, "Turning off hides diagnostics")
    game.use(console_id)
    if not await tap("DebugFresh") or not await _reopen(): await done(); return
    var test_path: String = db.root
    for i in 100:
        if not game.service.first_install: break
        await create_timer(.05).timeout
    await create_timer(.62).timeout
    check(test_path != main_path and db.objects[ITEM].on == "deck", "Start fresh opens a separate starter save")
    check(game.stage.nodes.has(ITEM) and game._world_action(ITEM) == game.WorldAction.APPROACH,
        "A new island's placed console has a visible prop and normal approach action")
    check(FileAccess.get_sha256(main_index) == saved, "Start fresh leaves the main island index intact")
    game.use(ITEM)
    if not await tap("DebugOn") or not await tap("DebugClearArea"): await done(); return
    var count: int = db.objects.size()
    if not await tap("CancelClear"): await done(); return
    check(db.objects.size() == count, "Cancel leaves the entire area intact")
    if not await tap("DebugClearArea"): await done(); return
    game.stage.settle("shore_seat")
    if not await tap("ApproveClear"): await done(); return
    check(game.mode == "debug_clear" and db.objects.size() == count, "New occupancy requires a fresh confirmation")
    if not await tap("ApproveClear"): await done(); return
    await create_timer(.4).timeout
    check(game.mode == "" and db.objects.size() < count and not db.objects.has("harbour"), "Clear removes scenery")
    check(db.objects.has(ITEM) and db.objects.has("deck") and db.objects.has("atlas") and db.objects.has("picnic")
        and db.objects.has("cottage") and db.objects.has("pocket_usb"), "Clear keeps consoles, links, supports, rooms and pockets")
    check(db.objects.has("shore_seat") and db.objects.has("trunk") and db.objects.has("gift_tape"),
        "Clear keeps occupied furniture and stored files")
    game.stage.stand()
    log_view = game.ui.screen.find_child("DebugLog", true, false)
    check(("Save revision %d" % db.revision) in log_view.get_parsed_text(), "The log tracks the saved revision")
    await keyboard(KEY_Z, true)
    check(db.objects.size() == count and db.objects.has("harbour"), "Ctrl + Z restores the whole edit")
    game.use(ITEM)
    if not await tap("DebugMain") or not await _reopen(): await done(); return
    check(db.root == main_path and db.objects[console_id].holder == db.UNNUMBERED_POCKETS, "Returning reopens the original save")
    check(FileAccess.file_exists(test_path.path_join("island.json")), "The test save stays on disk")
    check(not game.ui.screen.find_child("DebugMonitor", true, false), "The main save kept its own preference")
    check(not db.change({"remove": [console_id]}), "Despawn the only remaining console")
    game.open("bag")
    if not await tap("ReplaceDebugConsole"): await done(); return
    console_id = _console_id(db)
    check(console_id != "" and db.objects[console_id].holder == db.UNNUMBERED_POCKETS,
        "The replacement appears in Pockets without using a numbered slot")
    revision = db.revision
    check(not db.replace_debug_console() and revision == db.revision, "Repeated replacement is a no-op")
    if not await tap("UseDebugConsole"): await done(); return
    check(game.mode == "debug_console", "A replacement can be used immediately")
    await done()


func _check_log_ring() -> void:
    var logs := Logs.new()
    logs._log_message("First error", true)
    for i in Logs.LIMIT + 1: logs.event("Log entry %d" % i)
    var snapshot := logs.snapshot(-1)
    check(snapshot.entries.size() == Logs.LIMIT and snapshot.entries[0].message == "Log entry 1"
        and snapshot.entries[-1].message == "Log entry %d" % Logs.LIMIT and snapshot.errors == 0,
        "Full history keeps the newest entries in order and evicts old error counts")
    logs.clear()
    check(logs.snapshot(snapshot.version).entries.is_empty(), "Clear advances the history cursor")


func _check_terminal_output(path: String) -> void:
    var logs := Logs.new()
    logs._terminal.path = path
    var file := FileAccess.open(path, FileAccess.WRITE_READ)
    var hello := "Native process ready · 波".to_utf8_buffer()
    file.store_buffer(hello.slice(0, hello.size() - 1))
    file.flush()
    logs.collect_terminal()
    check(logs.snapshot(-1).entries.is_empty(), "Keep partial terminal output until the line is complete")
    file.store_buffer(hello.slice(hello.size() - 1))
    file.store_8(10)
    logs._log_message("Engine echo", false)
    file.store_line("Engine echo")
    file.store_line("\u001b[33m[WARN]\u001b[0m Renderer fallback")
    file.flush()
    logs.collect_terminal()
    var entries: Array[Dictionary] = logs.snapshot(-1).entries
    check(entries.size() == 3 and entries[1].message == "Native process ready · 波"
        and entries[1].source == "terminal" and entries[1].level == Logs.Level.INFO
        and entries[2].message == "[WARN] Renderer fallback" and entries[2].level == Logs.Level.WARNING,
        "Terminal lines keep their text and severity without echoing Godot messages")
    file.store_string("A partial line before clear")
    file.flush()
    logs.clear()
    file.store_line(" that finishes later")
    file.store_line("A new terminal message")
    file.close()
    logs.collect_terminal()
    entries = logs.snapshot(-1).entries
    check(entries.size() == 1 and entries[0].message == "A new terminal message",
        "Clear skips terminal output already in the transcript")


func _manage_history(hud, log_view: RichTextLabel, profiles: String) -> void:
    var logs := Logs.start() as Logs
    logs.event("Early resize marker")
    for i in 5200: logs.event("Synthetic window event %04d" % i)
    await create_timer(.35).timeout
    var messages := log_view.get_parsed_text()
    check("5199" in messages and "Early resize marker" not in messages,
        "Follow shows the newest page of a long history")
    await click(hud.find_child("DebugOlder", true, false))
    check("4999" in log_view.get_parsed_text() and "5199" not in log_view.get_parsed_text(),
        "Earlier pages stay accessible while following is paused")
    var search: LineEdit = hud.find_child("DebugLogSearch", true, false)
    search.text = "RESIZE MARKER"
    search.text_changed.emit(search.text)
    check("Early resize marker" in log_view.get_parsed_text() and "Synthetic window event" not in log_view.get_parsed_text(),
        "Search finds a match beyond the page being rendered")
    var export := profiles.path_join("search.log")
    hud._export(export, hud._matching_text())
    check("Early resize marker" in FileAccess.get_file_as_string(export), "Export writes the matching messages")
    search.text = "Synthetic window event"
    search.text_changed.emit(search.text)
    hud.write_clipboard = func(contents: String): _copied = contents
    log_view.select_all()
    var selected := log_view.get_selected_text()
    var copy: Button = hud.find_child("DebugCopy", true, false)
    await click(copy)
    check(not selected.is_empty() and _copied == selected, "Copy preserves selected text when the button takes focus")
    log_view.deselect()
    await click(copy)
    check("0000" in _copied and "5199" in _copied and _copied.count("Synthetic window event") == 5200,
        "Copy without a selection includes every match across pages")
    search.text = ""
    search.text_changed.emit(search.text)
    await click(hud.find_child("DebugClearLog", true, false))
    await click(hud.find_child("DebugPause", true, false))

    var start_size: Vector2 = hud.size
    await click(hud.find_child("DebugExpand", true, false))
    check(hud.size.x > start_size.x and hud.size.y > start_size.y, "Expand makes space to read the log")
    await keyboard(KEY_ESCAPE)
    check(hud.size == start_size and game.mode == "", "Escape returns to the floating log")
    var font := log_view.get_theme_font_size("normal_font_size")
    await click(hud.find_child("DebugSmaller", true, false))
    check(log_view.get_theme_font_size("normal_font_size") == font - 1, "Log font size is adjustable")
    var title: Control = hud.find_child("DebugLogTitle", true, false)
    var before: Vector2 = hud.position
    await _drag_log(title.get_global_rect().get_center(), Vector2(160, 80))
    await create_timer(.35).timeout
    check(hud.position.distance_to(before + Vector2(160, 80)) < 2, "The open log stays where its title was dragged")
    await click(hud.find_child("DebugFold", true, false))
    var badge: Button = hud.find_child("DebugBadge", true, false)
    check(badge.is_visible_in_tree() and not log_view.is_visible_in_tree() and hud.size.x < 70 and hud.size.y < 70,
        "Minimize leaves one rounded icon")
    before = hud.position
    await _drag_log(badge.get_global_rect().get_center(), Vector2(160, 80))
    check(badge.is_visible_in_tree() and hud.position.distance_to(before + Vector2(160, 80)) < 2,
        "Dragging the minimized icon moves it without opening the panel")
    await click(badge)
    check(not badge.is_visible_in_tree() and log_view.is_visible_in_tree()
        and db.prefs("settings").get("debug_log", {}).has("dock"),
        "Clicking the icon restores the log and its placement is saved")


func _drag_log(point: Vector2, offset: Vector2) -> void:
    var press := InputEventMouseButton.new()
    press.position = point
    press.global_position = point
    press.button_index = MOUSE_BUTTON_LEFT
    press.pressed = true
    root.push_input(press, true)
    await process_frame
    var motion := InputEventMouseMotion.new()
    motion.position = point + offset
    motion.global_position = motion.position
    motion.relative = offset
    motion.button_mask = MOUSE_BUTTON_MASK_LEFT
    root.push_input(motion, true)
    await process_frame
    var release := InputEventMouseButton.new()
    release.position = motion.position
    release.global_position = release.position
    release.button_index = MOUSE_BUTTON_LEFT
    root.push_input(release, true)
    await process_frame


# Inject structured snapshots for one sample only, before the next engine tick.
func _sample_activity() -> void:
    var trace = game.modules.debug_console._trace
    var worker := preload("res://world/worker_walk.gd").new()
    worker.name = "courier1"
    worker.live = "read"
    worker.chat_title = "qa-confidential"
    worker.filename = "qa-confidential"
    game.modules.crew.workers["test"] = worker
    game.feeds.clients[0] = {"kind":"firefox", "state":"live", "title":"qa-confidential"}
    trace.sample()
    game.feeds.clients.erase(0)
    game.modules.crew.workers.erase("test")
    trace.sample()


func _console_id(profile) -> String:
    for item: Dictionary in profile.objects.values():
        if item.kind == ITEM: return item.id
    return ""


func _legacy_save(path: String, full: bool) -> Dictionary:
    var profile := SaveIndex.new()
    var issue := profile.setup(path)
    check(issue.is_empty(), "Create a disposable island")
    if issue: return {}
    var placed := [profile.create("chair", "landing_chair", profile.player),
        profile.at_slot(profile.create("usb", "unnumbered_drive"), profile.UNNUMBERED_POCKETS)]
    if full:
        var bar := profile.pocket_bar()
        for i in bar.size():
            if not bar[i]: placed.append(profile.at_slot(profile.create("usb"), "bag", i))
    issue = profile.change({"pocket_slots": profile.pocket_slots, "remove": [ITEM], "put": placed})
    check(issue.is_empty(), "Save an older island with no console and a furnished starting point")
    profile.settings.erase("debug_console_delivered")
    profile.settings.souvenirs = true
    profile.settings.where = ["bay", .16, 8.3, .02]
    profile.persist("settings", profile.settings)
    var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path.path_join("island.json")))
    return index.objects


func _check_pocket_delivery(path: String) -> void:
    var existing := _legacy_save(path, false)
    var profile := SaveIndex.new()
    var issue := profile.setup(path)
    check(issue.is_empty(), "Open an old island with a free pocket")
    if issue: return
    var id := _console_id(profile)
    check(id != "" and profile.objects[id].holder == "bag" and profile.objects[id].slot == _first_free(existing, "bag"),
        "Delivery uses the first free pocket without moving any starter items")
    if not id: return
    check(profile.change({"pocket_slots": profile.pocket_slots, "remove": [id]}).is_empty(), "Remove the delivered console")
    profile = null
    profile = SaveIndex.new()
    check(profile.setup(path).is_empty() and not _console_id(profile), "A removed console does not come back on the next launch")


func _first_free(items: Dictionary, holder: String) -> int:
    var occupied := {}
    for item: Dictionary in items.values():
        if item.holder == holder: occupied[int(item.slot)] = true
    var slot := 0
    while occupied.has(slot): slot += 1
    return slot


func tap(id: String) -> bool:
    await create_timer(.26).timeout
    var button := game.ui.overlay.find_child(id, true, false) as Button
    check(button != null and not button.disabled, "Control is available: " + id)
    if not button or button.disabled: return false
    await click(button)
    return true


func _reopen() -> bool:
    var previous: int = game.get_instance_id()
    db = null
    if not await tap("ApproveQuit"): return false
    var deadline := Time.get_ticks_msec() + 60000
    while Time.get_ticks_msec() < deadline:
        await process_frame
        if is_instance_valid(current_scene) and current_scene.get_instance_id() != previous \
                and current_scene.get("initialized"):
            game = current_scene
            db = game.db
            return true
    check(false, "The island finished reloading")
    quit(1)
    return false
