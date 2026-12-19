extends "res://qa/ui_test.gd"

const ITEM := "debug_console"
const SaveIndex := preload("res://core/state.gd")


func exercise() -> void:
    var profiles := profile_root().path_join("debug-console-%d-%d" % [Time.get_ticks_usec(), randi()])
    _check_pocket_delivery(profiles.path_join("spare"))
    var main_path := profiles.path_join("main")
    var existing := _legacy_save(main_path, true)
    await boot(main_path)
    var console_id := _console_id(db)
    if not console_id:
        check(false, "An existing island receives a console")
        await done()
        return
    check(db.objects[console_id].holder == db.LOCKER and db.objects[console_id].slot == 1,
        "A full Pockets sends the console to a free Locker slot")
    var main_index := main_path.path_join("island.json")
    var upgraded: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(main_index))
    var unchanged: Dictionary = upgraded.objects
    unchanged.erase(console_id)
    check(JSON.stringify(unchanged) == JSON.stringify(existing), "Delivery preserves every existing item and its location")
    var revision: int = db.revision
    var saved := FileAccess.get_sha256(main_index)

    game.open("bag", {"locker": true})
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
    await create_timer(.48).timeout
    var messages := log_view.get_parsed_text()
    check("Console QA info message" in messages and "Console QA warning message" in messages,
        "Live engine output reaches the island HUD")
    check("Rain" in messages and "Use  ·  Debug Console" in messages and "View  ·  Island" in messages,
        "Settings, item use and navigation produce live events")
    check("Puffin Bay" in messages and "Route started" in messages and "Route cancelled" in messages
        and "Route blocked" in messages, "Movement events include route and area context")
    check("Firefox #1" in messages and "Closed" in messages and "Reading a file" in messages
        and "qa-confidential" not in messages, "App and worker changes omit native titles and file or chat contents")
    var scroll := log_view.get_v_scroll_bar()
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
    await click(filter)
    await click(hud.find_child("DebugClearLog", true, false))
    check(log_view.get_parsed_text().is_empty(), "Clear log empties the monitor")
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
    check(db.root == main_path and db.objects[console_id].holder == db.LOCKER, "Returning reopens the original save")
    check(FileAccess.file_exists(test_path.path_join("island.json")), "The test save stays on disk")
    check(not game.ui.screen.find_child("DebugMonitor", true, false), "The main save kept its own preference")
    check(not db.change({"remove": [console_id]}), "Despawn the only remaining console")
    game.open("bag")
    if not await tap("ReplaceDebugConsole"): await done(); return
    console_id = _console_id(db)
    check(console_id != "" and db.objects[console_id].holder == db.LOCKER, "Replacement uses Locker when Pockets are full")
    revision = db.revision
    check(not db.replace_debug_console() and revision == db.revision, "Repeated replacement is a no-op")
    if not await tap("UseDebugConsole"): await done(); return
    check(game.mode == "debug_console", "A replacement can be used immediately")
    await done()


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
        profile.at_slot(profile.create("usb", "locker_drive"), profile.LOCKER)]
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
    _legacy_save(path, false)
    var profile := SaveIndex.new()
    var issue := profile.setup(path)
    check(issue.is_empty(), "Open an old island with a free pocket")
    if issue: return
    var id := _console_id(profile)
    check(id != "" and profile.objects[id].holder == "bag" and profile.pocket_bar()[4] == id,
        "Delivery uses the first free pocket without moving any starter items")
    if not id: return
    check(profile.change({"pocket_slots": profile.pocket_slots, "remove": [id]}).is_empty(), "Remove the delivered console")
    profile = null
    profile = SaveIndex.new()
    check(profile.setup(path).is_empty() and not _console_id(profile), "A removed console does not come back on the next launch")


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
